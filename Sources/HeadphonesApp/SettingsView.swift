import AppKit
import HeadphonesCore
import SwiftUI

/// Content of the settings window, with a tab for the app itself, and one for each
/// pair of headphones.
struct SettingsView: View {
    let model: AppModel
    let loginItem: LoginItem

    @StateObject private var window = SettingsWindow()

    var body: some View {
        TabView(selection: $window.tab) {
            GeneralSettingsView(loginItem: loginItem, hasHeadphones: !model.configurable.isEmpty)
                .tabItem { Label("General", systemImage: "gearshape") }
                .tag(SettingsWindow.Tab.general)
            ForEach(window.isVisible ? model.configurable : []) { device in
                DeviceSettingsView(device: device)
                    .tabItem { Label(device.status.title, systemImage: device.status.symbol) }
                    .tag(SettingsWindow.Tab.device(device.id))
            }
        }
        .frame(width: 540)
        .frame(minHeight: 620, maxHeight: .infinity)
        .background(WindowObserver(visibilityChanged: { window.isVisible = $0 }, becameKey: model.refresh))
    }
}

/// All settings of headphones that are not in the menu.
struct DeviceSettingsView: View {
    let device: DeviceModel

    private var isReady: Bool { device.status.state == .ready }

    var body: some View {
        Form {
            Section {
                DeviceHeader(device: device)
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
            }

            Group {
                ForEach(device.status.settings) { SettingsSectionView(device: device, section: $0) }

                if !device.details.isEmpty {
                    Section {
                        FoldingRows(title: "About", symbol: "info", color: .gray) {
                            ForEach(device.details, id: \.id) { detail in
                                LabeledContent(detail.label) { Text(detail.value).textSelection(.enabled) }
                            }
                        }
                    }
                }
            }
            .disabled(!isReady)
        }
        .formStyle(.grouped)
        .task(id: isReady) { if isReady { await device.loadDetails() } }
        // Do not keep playing the sound of a test.
        .onDisappear { device.tests.reset() }
    }
}

/// Name and state of the headphones.
private struct DeviceHeader: View {
    let device: DeviceModel

    private var status: DeviceStatus { device.status }
    private var isReady: Bool { status.state == .ready }

    var body: some View {
        VStack(spacing: 8) {
            DeviceIcon(device: device, size: .large)

            if let property = status.nameProperty, case .text(let name) = property.value {
                NameView(property: property, name: name) { device.change(property, to: .text(text: $0)) }
                    .disabled(!isReady || property.blocked != nil)
            } else {
                Text(status.title).font(.title2.bold())
            }

            if isReady {
                battery
            }
            if let message {
                VStack(spacing: 2) {
                    Text(message.title)
                    if let details = message.details {
                        Text(details).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                .multilineTextAlignment(.center)
                if case .failed = status.state {
                    Button("Try Again") { device.retry() }
                }
            }
        }
        .padding(.vertical, 4)
    }

    private var battery: some View {
        HStack(spacing: 14) {
            ForEach(status.battery, id: \.part) { level in
                HStack(spacing: 4) {
                    Text(level.label).foregroundStyle(.secondary)
                    if level.isCharging {
                        Image(systemName: "bolt.fill").foregroundStyle(.green).imageScale(.small)
                    }
                    Text(level.percent.map { "\($0)%" } ?? "–")
                        .monospacedDigit()
                        .foregroundStyle(level.isLow ? AnyShapeStyle(.red) : AnyShapeStyle(.primary))
                }
            }
            if let remaining = status.remaining {
                Text(remaining).foregroundStyle(.secondary)
            }
        }
        .font(.subheadline)
    }

    private var message: Message? {
        if let error = status.state.error { return error.message }
        return switch status.state {
        case .disconnected: Message(title: "Not connected")
        case .connecting: Message(title: "Connecting…")
        case .ready, .failed: device.failure
        }
    }
}

/// The name, which can be changed after clicking on the pencil.
private struct NameView: View {
    let property: Property
    let name: String
    let change: (String) -> Void

    @StateObject private var draft = Draft<String>()
    @FocusState private var isFocused: Bool

    private var isValid: Bool {
        guard let count = draft.value?.utf8.count, case .text(let min, let max) = property.kind else { return false }
        return count >= min && count <= max ?? .max
    }

    var body: some View {
        if let value = draft.value {
            HStack(spacing: 8) {
                TextField("Name", text: Binding(get: { value }, set: { draft.value = $0 }))
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 220)
                    .focused($isFocused)
                    .task { isFocused = true }
                    .onSubmit { commit() }
                    .onExitCommand { draft.value = nil }
                Button("Cancel") { draft.value = nil }
                Button("Done") { commit() }.disabled(!isValid).buttonStyle(.borderedProminent)
            }
            if property.interruption != nil {
                Text("The headphones reconnect when changing the name.").font(.subheadline).foregroundStyle(.secondary)
            }
        } else {
            HStack(spacing: 6) {
                Text(name).font(.title2.bold()).textSelection(.enabled)
                Button { draft.value = name } label: { Image(systemName: "pencil") }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Change name")
                    .help(property.blocked ?? "Change the name")
            }
            // The name itself is in the center.
            .padding(.leading, 20)
        }
    }

    private func commit() {
        guard isValid, let value = draft.value else { return }
        if value != name { change(value) }
        draft.value = nil
    }
}

/// Icon like the ones in System Settings.
struct SettingsIcon: View {
    let symbol: String
    let color: Color

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 22, height: 22)
            .background(color.gradient, in: .rect(cornerRadius: 6, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// Heading of a section.
struct SettingsHeading: View {
    let title: String
    let symbol: String
    let color: Color

    var body: some View {
        HStack(spacing: 8) {
            SettingsIcon(symbol: symbol, color: color)
            Text(title).font(.title3.weight(.semibold))
        }
        .padding(.bottom, 2)
    }
}

/// Rows that are only shown after clicking on their title, anywhere in the row.
struct FoldingRows<Content: View>: View {
    let title: String
    var symbol: String?
    var color: Color = .gray
    @ViewBuilder let content: Content

    @StateObject private var folding = Folding()

    var body: some View {
        Button { withAnimation(.snappy(duration: 0.2)) { folding.isExpanded.toggle() } } label: {
            HStack(spacing: 8) {
                if let symbol {
                    SettingsIcon(symbol: symbol, color: color)
                }
                Text(title)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(folding.isExpanded ? 90 : 0))
                    .accessibilityHidden(true)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        // Whether single rows can be used does not matter for looking at them.
        .environment(\.isEnabled, true)
        .accessibilityValue(folding.isExpanded ? "Expanded" : "Collapsed")

        if folding.isExpanded {
            content
        }
    }
}

private final class Folding: ObservableObject {
    @Published var isExpanded = false
}

struct SettingsSectionView: View {
    let device: DeviceModel
    let section: SettingsSection

    var body: some View {
        Section {
            ForEach(section.rows) { SettingsRowView(device: device, row: $0) }

            if !section.details.isEmpty {
                FoldingRows(title: section.id == KnownGroup.voicePrompts ? "Individual prompts" : "More") {
                    if let table = section.table {
                        SwitchTable(device: device, table: table)
                    } else {
                        ForEach(section.details) { SettingsRowView(device: device, row: $0) }
                    }
                }
            }
        } header: {
            SettingsHeading(title: section.label, symbol: icon.symbol, color: icon.color)
        } footer: {
            ForEach(section.blocked, id: \.self) { reason in
                Text(reason).font(.subheadline).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var icon: (symbol: String, color: Color) {
        switch section.id {
        case KnownGroup.sound: ("speaker.wave.2.fill", .pink)
        case KnownGroup.noiseControl: ("waveform", .indigo)
        case KnownGroup.touchControls: ("hand.tap.fill", .blue)
        case KnownGroup.wearing: ("ear.fill", .teal)
        case KnownGroup.calls: ("phone.fill", .green)
        case KnownGroup.hearing: ("ear.trianglebadge.exclamationmark", .yellow)
        case KnownGroup.voicePrompts: ("quote.bubble.fill", .orange)
        case KnownGroup.case: ("earbuds.case.fill", .cyan)
        default: (device.status.symbol, .gray)
        }
    }
}

/// Many switches, next to each other and with their headings on the left.
private struct SwitchTable: View {
    let device: DeviceModel
    let table: [(heading: String?, switches: [Property])]

    private let columns = [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)]

    var body: some View {
        ForEach(table, id: \.heading) { heading, switches in
            // Grids have the baseline of their last line.
            HStack(alignment: .top, spacing: 12) {
                if let heading {
                    Text(heading).foregroundStyle(.secondary).frame(width: 110, alignment: .leading)
                }
                LazyVGrid(columns: columns, alignment: .leading, spacing: 8) {
                    ForEach(switches, id: \.id) { property in
                        Toggle(property.label, isOn: Binding(
                            get: { property.value == .switch(isOn: true) },
                            set: { device.change(property, to: .switch(isOn: $0)) }
                        ))
                        .toggleStyle(.checkbox)
                        .disabled(property.blocked != nil)
                        .help(property.description ?? "")
                    }
                }
            }
            .padding(.vertical, 2)
        }
    }
}

private struct SettingsRowView: View {
    let device: DeviceModel
    let row: SettingsRow

    var body: some View {
        switch row {
        case .single(let property):
            SettingView(property: property) { device.change(property, to: $0) }
                .disabled(property.blocked != nil)
                .help(property.description ?? "")

            if let change = device.unconfirmed, change.property.id == property.id {
                confirmation
            }
        case .test(let test):
            TestView(test: test, model: device.tests)
        case .sides(let sides):
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
                GridRow {
                    Text("")
                    sideHeading("Left")
                    sideHeading("Right")
                }
                ForEach(sides) { side in
                    GridRow {
                        Text(side.label).frame(maxWidth: .infinity, alignment: .leading)
                        control(side.left, label: "\(side.label), left")
                        control(side.right, label: "\(side.label), right")
                    }
                }
            }
        }
    }

    private func sideHeading(_ title: String) -> some View {
        Text(title)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.secondary)
            .gridColumnAlignment(.trailing)
    }

    @ViewBuilder private func control(_ property: Property?, label: String) -> some View {
        if let property, !property.isSetting {
            Text(property.valueLabel ?? "–")
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .frame(width: 160, alignment: .trailing)
                .help(property.description ?? "")
                .accessibilityLabel(label)
                .accessibilityValue(property.valueLabel ?? "Unknown")
        } else if let property {
            Picker(label, selection: property.binding { device.change(property, to: $0) }) {
                ForEach(property.shownOptions) { Text($0.label).tag(Optional($0.value)) }
            }
            .labelsHidden()
            .frame(width: 160, alignment: .trailing)
            .disabled(property.blocked != nil)
        } else {
            Text("–").foregroundStyle(.secondary)
        }
    }

    private var confirmation: some View {
        HStack {
            Text("The headphones have to restart for this, which takes about half a minute.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Spacer()
            Button("Cancel") { device.confirm(false) }
            Button("Restart") { device.confirm(true) }.buttonStyle(.borderedProminent)
        }
    }
}

/// A single setting or state, with the control that fits its type.
struct SettingView: View {
    let property: Property
    let change: (PropertyValue) -> Void

    var body: some View {
        if !property.isSetting {
            LabeledContent(property.label, value: property.valueLabel ?? "–")
        } else {
            switch (property.kind, property.value) {
            case (.switch, .switch(let isOn)):
                SettingRow(property: property) {
                    Toggle(property.label, isOn: Binding(get: { isOn }, set: { change(.switch(isOn: $0)) }))
                        .toggleStyle(.switch)
                }
            case (.flags(let choices, let min), .flags(let numbers)):
                FlagsView(property: property, choices: choices, min: Int(min), numbers: numbers, change: change)
            case (.int(let min?, let max?), .int(let value)) where max - min > 10:
                SliderView(property: property, value: Double(value), range: Double(min)...Double(max), step: 1) {
                    change(.int(value: Int64($0)))
                }
            case (.float(let min?, let max?, let step), .float(let value)):
                SliderView(property: property, value: value, range: min...max, step: step) { change(.float(value: $0)) }
            default:
                options
            }
        }
    }

    @ViewBuilder private var options: some View {
        let options = property.shownOptions

        if options.isEmpty {
            LabeledContent(property.label, value: property.valueLabel ?? "–")
        } else if SegmentedOptions.fits(options) {
            SettingRow(property: property) {
                SegmentedOptions(label: property.label, options: options, value: property.binding(change)).fixedSize()
            }
        } else {
            SettingRow(property: property) {
                Picker(property.label, selection: property.binding(change)) {
                    ForEach(options) { Text($0.label).tag(Optional($0.value)) }
                }
                .fixedSize()
            }
        }
    }
}

/// A setting with its control, and what happens when changing it.
private struct SettingRow<Control: View>: View {
    let property: Property
    @ViewBuilder let control: Control

    var body: some View {
        // The control is centered, also if there are two lines of text.
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(property.label)
                if let note {
                    Text(note).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .accessibilityHidden(true)
            Spacer(minLength: 0)
            control.labelsHidden().accessibilityHint(note ?? "")
        }
    }

    private var note: String? {
        switch property.interruption {
        case .reconnect: "Reconnects when changed"
        case .restart: "Restarts when changed"
        case nil: nil
        }
    }
}

/// Any combination of choices.
private struct FlagsView: View {
    let property: Property
    let choices: [Choice]
    let min: Int
    let numbers: [UInt32]
    let change: (PropertyValue) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(property.label)
            HStack(spacing: 16) {
                ForEach(choices, id: \.number) { choice in
                    let isOn = numbers.contains(choice.number)
                    Toggle(choice.label, isOn: Binding(get: { isOn }, set: { set(choice, $0) }))
                        .toggleStyle(.checkbox)
                        .disabled(isOn && numbers.count <= min)
                }
            }
            if min > 0 {
                Text("Select at least \(min).").font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }

    private func set(_ choice: Choice, _ isOn: Bool) {
        change(.flags(numbers: choices.map(\.number).filter { $0 == choice.number ? isOn : numbers.contains($0) }))
    }
}

/// A number that is changed once the user has stopped moving the slider.
private struct SliderView: View {
    let property: Property
    let value: Double
    let range: ClosedRange<Double>
    let step: Double?
    let change: (Double) -> Void

    @StateObject private var draft = Draft<Double>()

    var body: some View {
        SettingRow(property: property) {
            HStack {
                Slider(value: Binding(get: { draft.value ?? value }, set: { draft.value = rounded($0) }), in: range) {
                    Text(property.label)
                } onEditingChanged: { isEditing in
                    guard !isEditing, let value = draft.value else { return }
                    if value != self.value { change(value) }
                    draft.value = nil
                }
                .labelsHidden()
                Text((draft.value ?? value).formatted(.number.precision(.fractionLength(0...1))))
                    .monospacedDigit()
                    .frame(width: 40, alignment: .trailing)
            }
            .frame(width: 260)
        }
    }

    private func rounded(_ value: Double) -> Double {
        guard let step else { return value }
        return range.lowerBound + ((value - range.lowerBound) / step).rounded() * step
    }
}

/// Value being entered. `State` would require Xcode, see the README.
private final class Draft<Value>: ObservableObject {
    @Published var value: Value?
}

extension Property {
    /// The options, including the current value if it cannot be selected.
    var shownOptions: [PropertyOption] {
        let options = options
        guard isSetting, let value, !options.contains(where: { $0.value == value }),
            case .choice(let number) = value
        else { return options }

        let label = choices.first { $0.number == number }?.label ?? valueLabel ?? "Unknown"
        return options + [PropertyOption(value: value, label: label)]
    }

    func binding(_ change: @escaping (PropertyValue) -> Void) -> Binding<PropertyValue?> {
        Binding(get: { value }, set: { if let new = $0, new != value { change(new) } })
    }
}
