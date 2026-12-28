import HeadphonesCore

/// IDs with the same meaning for all headphones, defined by the headphones crate.
enum KnownProperty {
    static let ancMode = "anc-mode"
    static let eqPreset = "eq-preset"
    static let customEq = "custom-eq"
}

enum KnownGroup {
    static let noiseControl = "noise-control"
    static let equalizer = "equalizer"
}

enum KnownChoice {
    static let custom = "custom"
}

/// One of the values that can be selected for a property.
struct PropertyOption: Identifiable, Equatable {
    let value: PropertyValue
    let label: String
    var description: String?

    /// Stable name, e.g. to select an icon.
    var name: String?

    var id: PropertyValue { value }

    /// Icon for the modes of noise control.
    var symbol: String {
        switch name {
        case "anc": "waveform.slash"
        case "transparency": "ear.and.waveform"
        case "adaptive": "sparkles"
        case "off": "circle.slash"
        default: "waveform"
        }
    }
}

extension PropertyOption {
    init(_ choice: Choice) {
        self.init(
            value: .choice(number: choice.number), label: choice.label, description: choice.description, name: choice.name)
    }
}

extension Property {
    /// The choices of the headphones, including those that cannot be selected.
    var choices: [Choice] {
        if case .choice(let choices) = kind { choices } else { [] }
    }

    /// The values that can be selected. Empty if these are no list, or for states.
    var options: [PropertyOption] {
        guard isSetting else { return [] }

        switch kind {
        case .switch, .gains:
            return []
        case .choice(let choices):
            return choices.filter { !$0.isReadOnly }.map(PropertyOption.init)
        case .int(let min, let max):
            guard let min, let max, min <= max else { return [] }
            return (min...max).map { PropertyOption(value: .int(value: $0), label: "\($0)") }
        }
    }

    /// The current value as text.
    var valueLabel: String {
        switch value {
        case .switch(let isOn): isOn ? "On" : "Off"
        case .int(let value): "\(value)"
        case .choice(let number): choices.first { $0.number == number }?.label ?? "Unknown"
        case .gains(let gains): gains.map(EqualizerCurve.label).joined(separator: ", ")
        case nil: "–"
        }
    }
}

extension DeviceStatus {
    /// What to show in the menu for a group.
    func shownProperties(in group: String) -> [Property] {
        properties.filter { $0.group == group && $0.isMain && $0.isRelevant && $0.value != nil }
    }
}
