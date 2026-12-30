import HeadphonesCore

/// IDs with the same meaning for all headphones, defined by the headphones crate.
enum KnownProperty {
    static let ancMode = "anc-mode"
    static let eqPreset = "eq-preset"
    static let customEq = "custom-eq"
    static let name = "name"
}

enum KnownGroup {
    static let noiseControl = "noise-control"
    static let equalizer = "equalizer"
    static let voicePrompts = "voice-prompts"
    static let sound = "sound"
    static let touchControls = "touch-controls"
    static let wearing = "wearing"
    static let calls = "calls"
    static let hearing = "hearing"
    static let `case` = "case"
}

enum KnownDetail {
    static let color = "color"
}

enum KnownTest {
    static let eartipFit = "eartip-fit-test"
}

enum KnownChoice {
    static let custom = "custom"
    static let good = "good"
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
        case .switch, .float, .flags, .text, .gains:
            return []
        case .choice(let choices):
            return choices.filter { !$0.isReadOnly }.map(PropertyOption.init)
        case .int(let min, let max):
            guard let min, let max, min <= max else { return [] }
            return (min...max).map { PropertyOption(value: .int(value: $0), label: "\($0)") }
        }
    }
}

extension DeviceStatus {
    /// What to show in the menu for a group.
    func shownProperties(in group: String) -> [Property] {
        properties.filter { $0.group == group && $0.prominence == .main && $0.isRelevant && $0.value != nil }
    }
}
