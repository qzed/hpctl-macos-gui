import AppKit
import ServiceManagement
import SwiftUI

/// Settings of the app itself.
struct GeneralSettingsView: View {
    let loginItem: LoginItem

    /// Whether there are tabs for headphones as well.
    let hasHeadphones: Bool

    var body: some View {
        Form {
            if !hasHeadphones {
                Section {
                    MessageView(message: Message(
                        title: "No headphones connected", details: "Connect them to this Mac to change their settings."
                    ))
                }
            }

            Section {
                Toggle("Start at login", isOn: Binding(get: { loginItem.isOn }, set: { loginItem.set($0) }))
                if let message = loginItem.message {
                    HStack {
                        MessageView(message: message)
                        Spacer()
                        if loginItem.status == .requiresApproval {
                            Button("Open System Settings…") { SMAppService.openSystemSettingsLoginItems() }
                        }
                    }
                }
            } header: {
                SettingsHeading(title: "General", symbol: "gearshape.fill", color: .gray)
            }

            Section {
                LabeledContent("Version", value: version)
                LabeledContent("Source code") {
                    Link("hpctl-macos-gui on GitHub", destination: URL(string: "https://github.com/qzed/hpctl-macos-gui")!)
                }
                if let licenses = Bundle.main.url(forResource: "Licenses", withExtension: "txt") {
                    LabeledContent("Licenses") {
                        Button("Show") { NSWorkspace.shared.open(licenses) }
                    }
                }
            } header: {
                SettingsHeading(title: "About", symbol: "info", color: .blue)
            }
        }
        .formStyle(.grouped)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            loginItem.refresh()
        }
    }

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "Unknown"
    }
}
