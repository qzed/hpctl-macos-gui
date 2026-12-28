import HeadphonesCore
import SwiftUI

/// Selects a preset, or changes the custom curve.
struct EqualizerView: View {
    let device: DeviceModel
    let equalizer: Equalizer

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("Equalizer")
                Spacer()
                if let curve = equalizer.curve, equalizer.isCurveUsed, !curve.isFlat {
                    Button("Reset") { reset(curve) }
                }
                if let preset = equalizer.preset {
                    Picker("Equalizer preset", selection: selection(of: preset)) {
                        ForEach(equalizer.presets) { Text($0.label).tag(Optional($0.value)) }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
            }

            if let curve = equalizer.curve {
                CurveEditor(curve: curve, isUsed: equalizer.isCurveUsed) { device.adjust(curve.property, to: $0) }
                    commit: { device.finishAdjusting(curve.property, to: $0) }
            }

            if let reason = equalizer.blocked {
                Text(reason).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .disabled(equalizer.blocked != nil || device.status.state != .ready)
    }

    private func selection(of preset: Property) -> Binding<PropertyValue?> {
        Binding(
            get: { equalizer.selected },
            set: { if let value = $0, value != equalizer.selected { device.set(preset, to: value) } }
        )
    }

    private func reset(_ curve: EqualizerCurve) {
        device.set(curve.property, to: .gains(gains: curve.gains.map { _ in 0 }))
    }
}

/// Curve with a point for each band, which can be dragged.
struct CurveEditor: View {
    let curve: EqualizerCurve

    /// Whether the curve can be heard. Changing it selects it.
    let isUsed: Bool

    /// Called for each step while dragging.
    let adjust: (PropertyValue) -> Void

    /// Called once done.
    let commit: (PropertyValue) -> Void

    @StateObject private var drag = CurveDrag()
    @Environment(\.isEnabled) private var isEnabled

    private var gains: [Float] { drag.gains ?? curve.gains }
    private var isActive: Bool { isUsed || drag.gains != nil }

    var body: some View {
        VStack(spacing: 4) {
            GeometryReader { geometry in
                let layout = CurveLayout(range: curve.range, count: curve.bands.count, size: geometry.size)

                ZStack {
                    grid(layout)
                    line(layout, isClosed: true).fill(.tint.opacity(0.15))
                    line(layout, isClosed: false).stroke(.tint, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    ForEach(curve.bands.indices, id: \.self) { band in
                        point(isHighlighted: isEnabled && drag.band == band)
                            .position(x: layout.x(band), y: layout.y(gains[band]))
                    }
                }
                .contentShape(.rect)
                .gesture(gesture(layout))
                .onContinuousHover { phase in
                    guard drag.gains == nil else { return }
                    let band: Int? = if case .active(let location) = phase { layout.band(at: location.x) } else { nil }
                    if drag.band != band { drag.band = band }
                }
            }
            .frame(height: 110)

            HStack(spacing: 0) {
                ForEach(curve.bands.indices, id: \.self) { band in
                    VStack(spacing: 0) {
                        Text(EqualizerCurve.label(gains[band])).fontWeight(.semibold).monospacedDigit()
                        Text(curve.bands[band]).foregroundStyle(.secondary)
                    }
                    .font(.caption)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity)
                }
            }
        }
        // As a whole, so that the line is not visible through the points.
        .compositingGroup()
        .opacity(isActive && isEnabled ? 1 : 0.45)
        .accessibilityRepresentation {
            VStack {
                ForEach(curve.bands.indices, id: \.self) { band in
                    Slider(value: gain(of: band), in: curve.range, step: curve.step) { Text(curve.bands[band]) }
                        .accessibilityValue("\(EqualizerCurve.label(gains[band])) decibels")
                }
            }
        }
        .onDisappear { finish() }
    }

    private func grid(_ layout: CurveLayout) -> some View {
        ForEach([curve.range.upperBound, 0, curve.range.lowerBound], id: \.self) { gain in
            Path { path in
                path.move(to: CGPoint(x: 0, y: layout.y(gain)))
                path.addLine(to: CGPoint(x: layout.size.width, y: layout.y(gain)))
            }
            .stroke(.primary.opacity(gain == 0 ? 0.25 : 0.1))
        }
    }

    /// The curve itself, or the area between it and zero.
    private func line(_ layout: CurveLayout, isClosed: Bool) -> Path {
        let (start, segments) = layout.curve(gains)

        return Path { path in
            path.move(to: start)
            for (first, second, end) in segments {
                path.addCurve(to: end, control1: first, control2: second)
            }
            if isClosed {
                path.addLine(to: CGPoint(x: layout.size.width, y: layout.y(0)))
                path.addLine(to: CGPoint(x: 0, y: layout.y(0)))
                path.closeSubpath()
            }
        }
    }

    private func point(isHighlighted: Bool) -> some View {
        Circle()
            .fill(.white)
            .stroke(.tint, lineWidth: 3)
            .frame(width: 13, height: 13)
            .scaleEffect(isHighlighted ? 1.25 : 1)
            .shadow(color: .black.opacity(0.2), radius: 1, y: 0.5)
    }

    private func gesture(_ layout: CurveLayout) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { event in
                if drag.gains == nil {
                    let band = layout.band(at: event.startLocation.x)
                    drag.band = band
                    // Points stay below the mouse as they are grabbed, but move
                    // to it when clicking elsewhere.
                    let distance = layout.y(curve.gains[band]) - event.startLocation.y
                    let isGrabbed = abs(distance) <= 10
                    drag.offset = isGrabbed ? distance : 0
                    if isGrabbed, event.translation.height == 0 { return }
                }

                guard let band = drag.band else { return }
                let gain = layout.gain(at: event.location.y + drag.offset)
                let changed = curve.gains(gains, setting: band, to: gain)

                if changed != gains {
                    drag.gains = changed
                    adjust(.gains(gains: changed))
                }
            }
            .onEnded { _ in
                finish()
                // Set again when the mouse moves, if it is still here.
                drag.band = nil
            }
    }

    private func finish() {
        guard let gains = drag.gains else { return }
        commit(.gains(gains: gains))
        drag.gains = nil
    }

    private func gain(of band: Int) -> Binding<Float> {
        Binding(get: { gains[band] }, set: { commit(.gains(gains: curve.gains(gains, setting: band, to: $0))) })
    }
}

/// `State` would require Xcode, see the README.
private final class CurveDrag: ObservableObject {
    /// The band being dragged, or the one under the mouse.
    @Published var band: Int?

    /// The gains while dragging, once these have changed.
    @Published var gains: [Float]?

    /// From the mouse to the point being dragged.
    var offset: CGFloat = 0
}
