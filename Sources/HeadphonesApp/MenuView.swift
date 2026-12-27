import AppKit
import HeadphonesCore
import SwiftUI

/// Content of the menu.
struct MenuView: View {
    let model: AppModel

    private var connected: [DeviceModel] { model.devices.filter(\.status.state.isConnected) }
    private var others: [DeviceModel] { model.devices.filter { !$0.status.state.isConnected } }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Group {
                if let message = model.bluetooth.message {
                    VStack(alignment: .leading, spacing: 10) {
                        MessageView(message: message)
                        if model.bluetooth == .notPermitted {
                            Button("Open System Settings…") { openBluetoothSettings() }
                        }
                    }
                } else if connected.isEmpty {
                    MessageView(message: Message(title: "No headphones connected"))
                } else {
                    VStack(alignment: .leading, spacing: 18) {
                        ForEach(connected) { DeviceView(device: $0) }
                    }
                }
            }
            .padding(MenuMetrics.inset)

            if model.bluetooth == .on, !others.isEmpty {
                MenuDivider()
                Text("Not Connected")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, MenuMetrics.inset)
                    .padding(.vertical, 4)
                ForEach(others) { device in
                    HStack(spacing: 10) {
                        DeviceIcon(status: device.status)
                        Text(device.status.title)
                    }
                    .padding(.horizontal, MenuMetrics.inset)
                    .padding(.vertical, 4)
                }
            }

            MenuDivider()
            // Has to be called right from here: disconnecting needs the main
            // queue, which is blocked if this is called from a task.
            Button("Quit Headphones") { NSApplication.shared.terminate(nil) }
                .buttonStyle(MenuItemStyle())
        }
        .padding(.bottom, MenuMetrics.margin)
        .frame(width: MenuMetrics.width)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            // The menu has been opened.
            model.refresh()
        }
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

    private var status: DeviceStatus { device.status }

    private var details: String? {
        switch status.state {
        case .connecting: "Connecting…"
        case .ready: status.remaining
        case .disconnected, .failed: nil
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                DeviceIcon(status: status)
                VStack(alignment: .leading, spacing: 1) {
                    Text(status.title).fontWeight(.semibold)
                    if let details {
                        Text(details).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
            }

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
