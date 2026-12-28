import CoreGraphics
import Foundation
import HeadphonesCore

/// Presets and custom curve of the EQ, as far as the headphones have these.
struct Equalizer: Equatable {
    let preset: Property?
    let curve: EqualizerCurve?

    /// Whether the headphones use the curve. Some keep it while another preset is
    /// selected, others replace it by the one of the preset.
    let isCurveUsed: Bool

    /// The presets that can be selected, without the one for the custom curve.
    let presets: [PropertyOption]

    /// The selected preset. That of the custom curve while it is being changed,
    /// which is selected by that.
    let selected: PropertyValue?

    /// The preset for the custom curve, if it can be selected.
    let custom: PropertyValue?

    /// The gains of the selected preset, if known.
    let presetGains: [Float]?

    /// Whether one of the presets is selected.
    var isPresetSelected: Bool { presets.contains { $0.value == selected } }

    /// Name of the selected preset, e.g. also if it is not offered.
    var presetLabel: String? { preset?.choices.first { .choice(number: $0.number) == selected }?.label }

    init?(_ status: DeviceStatus) {
        let properties = status.shownProperties(in: KnownGroup.equalizer)
        let preset = properties.first { $0.id == KnownProperty.eqPreset }
        curve = properties.first { $0.id == KnownProperty.customEq }.flatMap(EqualizerCurve.init)
        guard preset != nil || curve != nil else { return nil }

        let custom = preset?.choices.first { $0.name == KnownChoice.custom }

        // Changing the curve selects it, but this is only known afterwards.
        let selected = if let custom, curve?.property.isPending == true {
            PropertyValue.choice(number: custom.number)
        } else {
            preset?.value
        }

        self.preset = preset
        self.selected = selected
        self.custom = custom.flatMap { $0.isReadOnly ? nil : .choice(number: $0.number) }
        isCurveUsed = custom.map { $0.isReadOnly || selected == .choice(number: $0.number) } ?? true
        presets = preset?.options.filter { $0.name != KnownChoice.custom } ?? []
        presetGains = preset?.choices.first { .choice(number: $0.number) == selected }.flatMap { [curve] in
            curve?.presets[$0.name]
        }
    }

    /// Why it cannot be changed right now, if so.
    var blocked: String? { preset?.blocked ?? curve?.property.blocked }
}

/// Custom curve of the EQ, given by the gains of its bands.
struct EqualizerCurve: Equatable {
    let property: Property
    let bands: [String]
    let gains: [Float]
    let range: ClosedRange<Float>
    let step: Float

    /// The gains of presets by their name, as far as known.
    let presets: [String: [Float]]

    init?(_ property: Property) {
        guard case .gains(let bands, let min, let max, let step, let presets) = property.kind,
            case .gains(let gains) = property.value,
            !gains.isEmpty, gains.count == bands.count, min < max
        else { return nil }

        self.property = property
        self.bands = bands
        self.gains = gains
        range = min...max
        self.step = step ?? 0.1
        self.presets = Dictionary(
            presets.filter { $0.gains.count == bands.count }.map { ($0.preset, $0.gains) },
            uniquingKeysWith: { first, _ in first })
    }

    var isFlat: Bool { gains.allSatisfy { $0 == 0 } }

    /// The gains with a different one for a band, rounded to what is offered.
    func gains(_ gains: [Float], setting band: Int, to gain: Float) -> [Float] {
        let steps = ((gain - range.lowerBound) / step).rounded()
        var gains = gains
        gains[band] = Swift.min(Swift.max(range.lowerBound + steps * step, range.lowerBound), range.upperBound)
        return gains
    }

    /// Text for a gain, e.g. `+1.5`.
    static func label(_ gain: Float) -> String { label(gain, locale: .current) }

    static func label(_ gain: Float, locale: Locale) -> String {
        let gain = (gain * 10).rounded() / 10
        let text = abs(gain).formatted(.number.precision(.fractionLength(0...1)).locale(locale))
        return gain > 0 ? "+\(text)" : gain < 0 ? "−\(text)" : "0"
    }
}

/// Places the curve in the given size.
struct CurveLayout {
    let range: ClosedRange<Float>
    let count: Int
    let size: CGSize

    /// Space for the points at the top and bottom.
    var margin: CGFloat = 9

    func x(_ band: Int) -> CGFloat {
        (CGFloat(band) + 0.5) * size.width / CGFloat(count)
    }

    func y(_ gain: Float) -> CGFloat {
        let position = CGFloat((range.upperBound - gain) / (range.upperBound - range.lowerBound))
        return margin + position * (size.height - 2 * margin)
    }

    func gain(at y: CGFloat) -> Float {
        let position = Float((y - margin) / (size.height - 2 * margin))
        return range.upperBound - position * (range.upperBound - range.lowerBound)
    }

    func band(at x: CGFloat) -> Int {
        min(max(Int(x / size.width * CGFloat(count)), 0), count - 1)
    }

    /// Smooth curve through the gains, which does not exceed them in between.
    /// Consists of the start and Bézier segments.
    func curve(_ gains: [Float]) -> (start: CGPoint, segments: [(CGPoint, CGPoint, CGPoint)]) {
        var points = gains.enumerated().map { CGPoint(x: x($0), y: y($1)) }
        points.insert(CGPoint(x: 0, y: points[0].y), at: 0)
        points.append(CGPoint(x: size.width, y: points.last!.y))

        let slopes = zip(points, points.dropFirst()).map { ($1.y - $0.y) / ($1.x - $0.x) }

        // Horizontal at extremes and both ends.
        let tangents = points.indices.map { index -> CGFloat in
            guard index > 0, index < points.count - 1 else { return 0 }
            let (before, after) = (slopes[index - 1], slopes[index])
            return before * after <= 0 ? 0 : 2 * before * after / (before + after)
        }

        let segments = points.indices.dropLast().map { index in
            let (from, to) = (points[index], points[index + 1])
            let third = (to.x - from.x) / 3
            return (
                CGPoint(x: from.x + third, y: from.y + tangents[index] * third),
                CGPoint(x: to.x - third, y: to.y - tangents[index + 1] * third),
                to
            )
        }
        return (points[0], segments)
    }
}
