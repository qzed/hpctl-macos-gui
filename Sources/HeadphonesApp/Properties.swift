import HeadphonesCore

/// IDs with the same meaning for all headphones, defined by the headphones crate.
enum KnownProperty {
    static let ancMode = "anc-mode"
}

enum KnownGroup {
    static let noiseControl = "noise-control"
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

extension Property {
    /// The values that can be selected. Empty for switches and states.
    var options: [PropertyOption] {
        guard isSetting else { return [] }

        switch kind {
        case .switch:
            return []
        case .choice(let choices):
            return choices.filter { !$0.isReadOnly }.map {
                PropertyOption(value: .choice(number: $0.number), label: $0.label, description: $0.description, name: $0.name)
            }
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
        case .choice(let number):
            if case .choice(let choices) = kind, let choice = choices.first(where: { $0.number == number }) {
                choice.label
            } else {
                "Unknown"
            }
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
