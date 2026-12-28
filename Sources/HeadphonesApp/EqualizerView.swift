import HeadphonesCore
import SwiftUI

/// Selects a preset or profile, and changes its curve.
struct EqualizerView: View {
    let device: DeviceModel
    let equalizer: Equalizer

    private var model: EqualizerModel { device.equalizer }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                switch model.mode {
                case .normal: selectionRow
                case .naming: ProfileNameField(model: model)
                case .asking: question
                }
            }
            // Same height for all of them.
            .frame(minHeight: 24)

            if let curve = equalizer.curve {
                CurveEditor(curve: curve, gains: model.gains, isKnown: model.areGainsKnown) { model.adjust($0) }
                    commit: { model.finishAdjusting($0) }
            }

            if let reason = equalizer.blocked {
                Text(reason).font(.subheadline).foregroundStyle(.secondary)
            }
            if let failure = model.failure {
                MessageView(message: failure)
            }
        }
        .disabled(equalizer.blocked != nil || device.status.state != .ready)
    }

    @ViewBuilder private var selectionRow: some View {
        if let name = model.deletedName {
            Text("“\(name)” deleted").lineLimit(1)
            Spacer(minLength: 0)
            Button("Restore") { model.restore() }
        } else {
            Text("Equalizer")
            Spacer(minLength: 0)
            if model.isChanged {
                Button("Save") { model.save() }.buttonStyle(.borderedProminent)
            }
        }

        selectionMenu
        if model.current != .preset {
            profileMenu
        }
    }

    @ViewBuilder private var question: some View {
        Text("Save “\(model.name)”?").lineLimit(1)
        Spacer(minLength: 0)
        Button("Don’t Save") { model.answer(save: false) }
        Button("Save") { model.answer(save: true) }.buttonStyle(.borderedProminent)
    }

    private var selectionMenu: some View {
        Menu {
            Section("Presets") {
                ForEach(equalizer.presets) { option(.preset($0.value), label: $0.label) }
            }
            if !model.available.isEmpty {
                Section("My Profiles") {
                    ForEach(model.available) { option(.profile($0.id), label: $0.name) }
                }
            }
            if equalizer.curve != nil {
                Divider()
                Button("New Profile") { model.choose(.new) }
            }
        } label: {
            Text(model.name).lineLimit(1).truncationMode(.tail)
        }
        .menuStyle(.button)
        .fixedSize(horizontal: model.name.count <= 14, vertical: true)
        .frame(maxWidth: model.name.count <= 14 ? nil : 130)
        .accessibilityLabel("Equalizer preset")
        .accessibilityValue(model.name)
    }

    private func option(_ target: EqualizerModel.Target, label: String) -> some View {
        Toggle(label, isOn: Binding(get: { model.isSelected(target) }, set: { _ in model.choose(target) }))
    }

    private var profileMenu: some View {
        Menu {
            if model.isChanged, model.canRestore {
                Button("Restore Saved Curve") { model.restore() }
                Divider()
            }
            if model.current != .unsaved {
                Button("Rename") { model.rename() }
                Button("Duplicate") { model.duplicate() }
            }
            Button("Reset to Flat") { model.resetToFlat() }.disabled(equalizer.curve?.isFlat ?? true)
            Divider()
            Button("Delete", role: .destructive) { model.delete() }
        } label: {
            // As high as text, so that all buttons have the same height.
            Image(systemName: "ellipsis").frame(height: 16)
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("Profile")
        .help("Rename, copy or delete this profile")
    }
}

/// Enters a name for the current profile.
private struct ProfileNameField: View {
    @Bindable var model: EqualizerModel

    @FocusState private var isFocused: Bool

    var body: some View {
        Text("Equalizer")
        TextField("Name", text: $model.draft)
            .textFieldStyle(.roundedBorder)
            .focused($isFocused)
            .onSubmit { model.finishNaming() }
            .onExitCommand { model.cancelNaming() }
            .task {
                // Has no effect while the list this has been selected from is still
                // closing.
                try? await Task.sleep(for: .milliseconds(100))
                isFocused = true
            }
        Button("Done") { model.finishNaming() }
    }
}

/// Curve with a point for each band, which can be dragged.
struct CurveEditor: View {
    let curve: EqualizerCurve

    /// The gains to show while these are not being changed.
    let gains: [Float]

    /// Whether these are the gains in use, unlike for presets whose gains are
    /// not known. Changing the curve starts a new one then.
    let isKnown: Bool

    /// Called for each step while dragging.
    let adjust: ([Float]) -> Void

    /// Called once done.
    let commit: ([Float]) -> Void

    @StateObject private var drag = CurveDrag()
    @Environment(\.isEnabled) private var isEnabled

    private var shown: [Float] { drag.gains ?? gains }
    private var isActive: Bool { isKnown || drag.gains != nil }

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
                            .position(x: layout.x(band), y: layout.y(shown[band]))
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
                        Text(isActive ? EqualizerCurve.label(shown[band]) : "–").fontWeight(.semibold).monospacedDigit()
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
        .overlay(alignment: .top) {
            if !isActive, isEnabled {
                Text("Drag to make your own")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.top, 68)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityRepresentation {
            VStack {
                ForEach(curve.bands.indices, id: \.self) { band in
                    Slider(value: gain(of: band), in: curve.range, step: curve.step) { Text(curve.bands[band]) }
                        .accessibilityValue("\(EqualizerCurve.label(shown[band])) decibels")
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
        let (start, segments) = layout.curve(shown)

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
                    let distance = layout.y(shown[band]) - event.startLocation.y
                    let isGrabbed = abs(distance) <= 10
                    drag.offset = isGrabbed ? distance : 0
                    if isGrabbed, event.translation.height == 0 { return }
                }

                guard let band = drag.band else { return }
                let gain = layout.gain(at: event.location.y + drag.offset)
                let changed = curve.gains(shown, setting: band, to: gain)

                if changed != shown {
                    drag.gains = changed
                    adjust(changed)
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
        commit(gains)
        drag.gains = nil
    }

    private func gain(of band: Int) -> Binding<Float> {
        Binding(get: { shown[band] }, set: { commit(curve.gains(shown, setting: band, to: $0)) })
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
