import HeadphonesCore
import SwiftUI

/// The main settings and states of a group, as far as they are of any use right
/// now. What these are is up to the headphones.
struct PropertyGroupView: View {
    let device: DeviceModel
    let group: String

    private var properties: [Property] { device.status.shownProperties(in: group) }

    var body: some View {
        if !properties.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(properties.enumerated()), id: \.element.id) { index, property in
                    PropertyView(property: property) { device.set(property, to: $0) }
                        .disabled(property.blocked != nil)
                        .help(property.description ?? "")

                    // Only once for settings that are blocked for the same reason.
                    if let reason = property.blocked, reason != properties.dropFirst(index + 1).first?.blocked {
                        Text(reason).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
            }
            .disabled(device.status.state != .ready)
        }
    }
}

/// A single setting or state, with the control that fits its type.
struct PropertyView: View {
    let property: Property
    let set: (PropertyValue) -> Void

    private var value: Binding<PropertyValue?> {
        Binding(get: { property.value }, set: { if let value = $0, value != property.value { set(value) } })
    }

    var body: some View {
        if !property.isSetting {
            HStack {
                Text(property.label)
                Spacer()
                Text(property.valueLabel).foregroundStyle(.secondary).monospacedDigit()
            }
        } else if property.id == KnownProperty.ancMode {
            ModePicker(options: property.options, value: value)
        } else if case .switch(let isOn) = property.value {
            Toggle(isOn: Binding(get: { isOn }, set: { set(.switch(isOn: $0)) })) {
                Text(property.label).frame(maxWidth: .infinity, alignment: .leading)
            }
            .toggleStyle(.switch)
            .controlSize(.small)
        } else {
            OptionPicker(label: property.label, options: property.options, value: value)
        }
    }
}

/// Selects one of a few modes, with an icon for each.
struct ModePicker: View {
    let options: [PropertyOption]
    @Binding var value: PropertyValue?

    var body: some View {
        HStack(spacing: 6) {
            ForEach(options) { option in
                let isSelected = option.value == value

                Button { value = option.value } label: {
                    VStack(spacing: 5) {
                        Image(systemName: option.symbol)
                            .font(.system(size: 17, weight: .medium))
                            .frame(height: 20)
                        Text(option.label)
                            .font(.caption)
                            .multilineTextAlignment(.center)
                            .lineLimit(2, reservesSpace: options.count > 3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                }
                .buttonStyle(OptionStyle(isSelected: isSelected, cornerRadius: 12, isFilled: true))
                .help(option.description ?? "")
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
    }
}

/// Selects one of the given options, all of them visible if there is enough
/// space.
struct OptionPicker: View {
    let label: String
    let options: [PropertyOption]
    @Binding var value: PropertyValue?

    private var fits: Bool { options.count <= 7 && options.map(\.label.count).reduce(0, +) <= 24 }

    var body: some View {
        if fits {
            VStack(alignment: .leading, spacing: 5) {
                Text(label).accessibilityHidden(true)
                segments.accessibilityRepresentation { picker.pickerStyle(.segmented).labelsHidden() }
            }
        } else {
            picker.pickerStyle(.menu)
        }
    }

    /// Like a segmented picker, which does not use all of the width, and does not
    /// react to the mouse.
    private var segments: some View {
        HStack(spacing: 2) {
            ForEach(options) { option in
                Button { value = option.value } label: {
                    Text(option.label)
                        .monospacedDigit()
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 3)
                }
                .buttonStyle(OptionStyle(isSelected: option.value == value, cornerRadius: 6))
                .help(option.description ?? "")
            }
        }
        .padding(2)
        .background(.quaternary, in: .rect(cornerRadius: 8, style: .continuous))
    }

    private var picker: some View {
        Picker(selection: $value) {
            ForEach(options) { option in
                Text(option.label).tag(Optional(option.value))
            }
        } label: {
            Text(label).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
