import AppKit
import HeadphonesCore
import SwiftUI

/// Content of the menu.
struct MenuView: View {
    let model: AppModel

    private var connected: [DeviceModel] { model.devices.filter(\.status.state.isConnected) }
    private var others: [DeviceModel] { model.devices.filter { !$0.status.state.isConnected } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let message = model.bluetooth.message {
                MessageView(message: message)
                if model.bluetooth == .notPermitted {
                    Button("Open System Settings") { openBluetoothSettings() }
                }
            } else {
                if connected.isEmpty {
                    MessageView(message: Message(title: "No headphones connected"))
                }
                ForEach(connected) { DeviceView(device: $0) }
            }

            Divider()

            VStack(alignment: .leading, spacing: 10) {
                if model.bluetooth == .on {
                    ForEach(others) { device in
                        HStack {
                            Text(device.status.title)
                            Spacer()
                            Text("Not connected").foregroundStyle(.secondary)
                        }
                    }
                }

                // Has to be called right from here: disconnecting needs the main
                // queue, which is blocked if this is called from a task.
                Button("Quit") { NSApplication.shared.terminate(nil) }
                    .buttonStyle(.plain)
            }
        }
        .padding(16)
        .frame(width: 320)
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

/// Name and battery levels of connected headphones, or why there are none.
struct DeviceView: View {
    let device: DeviceModel

    private var status: DeviceStatus { device.status }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(status.title).font(.headline)
                Spacer()
                if case .connecting = status.state {
                    Text("Connecting…").font(.subheadline).foregroundStyle(.secondary)
                } else if status.state == .ready, let remaining = status.remaining {
                    Text(remaining).font(.subheadline).foregroundStyle(.secondary)
                }
            }

            if let error = status.state.error {
                MessageView(message: error.message)
                if case .failed = status.state {
                    Button("Try Again") { device.retry() }
                }
            } else if !status.battery.isEmpty {
                // Only the last known levels until connected.
                BatteryView(levels: status.battery).opacity(status.state == .ready ? 1 : 0.5)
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

                    LevelBar(level: Double(level.percent ?? 0) / 100)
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

struct LevelBar: View {
    /// From 0 to 1.
    let level: Double

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary)
                Capsule().fill(.green).frame(width: geometry.size.width * level)
            }
        }
        .frame(height: 5)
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
