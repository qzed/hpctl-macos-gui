import AppKit
import HeadphonesCore
import SwiftUI

/// Content of the menu.
struct MenuView: View {
    let model: AppModel

    /// Scrolls if it would be higher than this.
    var maxHeight = NSScreen.main?.visibleFrame.height ?? .infinity

    @Environment(\.openSettings) private var openSettings
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ViewThatFits(in: .vertical) {
            content
            ScrollView { content }
        }
        .frame(width: MenuMetrics.width)
        .frame(maxHeight: maxHeight, alignment: .top)
        // The window of the menu proposes less, which would only leave a strip of
        // the scroll view.
        .fixedSize(horizontal: false, vertical: true)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            // The menu has been opened.
            model.refresh()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in
            model.menuClosed()
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let message = model.bluetooth.message {
                VStack(alignment: .leading, spacing: 10) {
                    MessageView(message: message)
                    if model.bluetooth == .notPermitted {
                        Button("Open System Settings…") { openBluetoothSettings() }
                    }
                }
                .padding(MenuMetrics.inset)
            } else if model.connected.isEmpty {
                MessageView(message: Message(title: "No headphones connected"))
                    .padding(MenuMetrics.inset)
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(model.connected) { device in
                        DeviceView(
                            device: device,
                            isCollapsed: model.isCollapsed(device),
                            toggle: model.isCollapsible ? { model.toggleCollapsed(device) } : nil
                        )
                    }
                }
                .padding(.vertical, MenuMetrics.margin)
            }

            if model.bluetooth == .on, !model.notConnected.isEmpty {
                MenuDivider()
                Text("Not Connected")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, MenuMetrics.inset)
                    .padding(.vertical, 4)
                ForEach(model.notConnected) { device in
                    HStack(spacing: 10) {
                        DeviceIcon(status: device.status)
                        Text(device.status.title)
                    }
                    .padding(.horizontal, MenuMetrics.inset)
                    .padding(.vertical, 4)
                }
            }

            MenuDivider()
            if !model.configurable.isEmpty {
                Button("Settings…") {
                    // The app is usually in the background, and so would be the
                    // window.
                    NSApplication.shared.activate()
                    openSettings()
                    dismiss()
                }
                .buttonStyle(MenuItemStyle())
                .keyboardShortcut(",")
            }
            // Has to be called right from here: disconnecting needs the main
            // queue, which is blocked if this is called from a task.
            Button("Quit Headphones") { NSApplication.shared.terminate(nil) }
                .buttonStyle(MenuItemStyle())
        }
        .padding(.bottom, MenuMetrics.margin)
    }

    private func openBluetoothSettings() {
        let url = "x-apple.systempreferences:com.apple.preference.security?Privacy_Bluetooth"
        NSWorkspace.shared.open(URL(string: url)!)
    }
}

/// Battery levels and main settings of connected headphones, or why these are not
/// available.
struct DeviceView: View {
    let device: DeviceModel

    /// Whether to only show a summary.
    let isCollapsed: Bool

    /// Collapse or expand this. Nothing if that is not possible.
    let toggle: (() -> Void)?

    private var status: DeviceStatus { device.status }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let toggle {
                Button(action: toggle) { header }
                    .buttonStyle(MenuItemStyle())
                    .accessibilityValue(isCollapsed ? "Collapsed" : "Expanded")
            } else {
                header.menuItemPadding()
            }

            if !isCollapsed {
                content
                    .padding(.horizontal, MenuMetrics.inset)
                    .padding(.bottom, 10)
            }
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            DeviceIcon(status: status)
            VStack(alignment: .leading, spacing: 1) {
                Text(status.title).fontWeight(.semibold)
                if let details = isCollapsed ? status.summary : status.details, !details.isEmpty {
                    Text(details).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            if toggle != nil {
                Spacer()
                Image(systemName: isCollapsed ? "chevron.right" : "chevron.down")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 12)
                    .accessibilityHidden(true)
            }
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let error = status.state.error {
                MessageView(message: error.message)
                if case .failed = status.state {
                    Button("Try Again") { device.retry() }
                }
            } else {
                // Only the last known values until connected.
                Group {
                    if !status.battery.isEmpty {
                        BatteryView(levels: status.battery)
                    }
                    PropertyGroupView(device: device, group: KnownGroup.noiseControl)
                    if let equalizer = Equalizer(status) {
                        EqualizerView(device: device, equalizer: equalizer)
                    }
                }
                .opacity(status.state == .ready ? 1 : 0.5)
            }

            if let failure = device.failure {
                MessageView(message: failure)
            }
        }
    }
}

struct BatteryView: View {
    let levels: [BatteryLevel]

    var body: some View {
        HStack(spacing: 14) {
            ForEach(levels, id: \.part) { level in
                VStack(spacing: 4) {
                    HStack(spacing: 3) {
                        Text(level.label).foregroundStyle(.secondary)
                        Spacer(minLength: 0)
                        if level.isCharging {
                            Image(systemName: "bolt.fill").foregroundStyle(.green).imageScale(.small)
                        }
                        Text(level.percent.map { "\($0)%" } ?? "–").fontWeight(.semibold).monospacedDigit()
                    }
                    .font(.subheadline)

                    Gauge(value: Double(level.percent ?? 0), in: 0...100) {}
                        .gaugeStyle(.accessoryLinearCapacity)
                        .labelsHidden()
                        .tint(level.percent == nil ? .clear : level.isLow ? .red : .green)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(level.label)
                .accessibilityValue(accessibilityValue(level))
            }
        }
    }

    private func accessibilityValue(_ level: BatteryLevel) -> String {
        guard let percent = level.percent else { return "Not known" }
        return level.isCharging ? "\(percent)%, charging" : "\(percent)%"
    }
}

/// Symbol of the headphones, highlighted if these can be used.
struct DeviceIcon: View {
    let status: DeviceStatus

    private var isReady: Bool { status.state == .ready }

    var body: some View {
        Image(systemName: status.symbol)
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(isReady ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
            .frame(width: 28, height: 28)
            .background(isReady ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary), in: .circle)
            .accessibilityHidden(true)
    }
}

struct MessageView: View {
    let message: Message

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(message.title)
            if let details = message.details {
                Text(details)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
