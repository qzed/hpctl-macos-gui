import AppKit
import HeadphonesCore
import SwiftUI

@main
struct HeadphonesApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        MenuBarExtra("Headphones", systemImage: "headphones") {
            MenuView(model: delegate.model)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView(model: delegate.model, loginItem: delegate.loginItem)
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel(manager: HeadphonesManager(), profiles: ProfileStore(url: ProfileStore.defaultURL))
    let loginItem = LoginItem()
    private var signals: [any DispatchSourceSignal] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        startLogging()
        signals = [SIGINT, SIGTERM].map(quit(on:))
        model.start()
    }

    /// Quit properly on a signal, e.g. Ctrl-C when started from a terminal.
    private func quit(on signal: Int32) -> any DispatchSourceSignal {
        Darwin.signal(signal, SIG_IGN)

        let source = DispatchSource.makeSignalSource(signal: signal, queue: .global())
        source.setEventHandler { @Sendable in
            // Not via the main queue, see `MenuView`.
            RunLoop.main.perform(inModes: [.common]) {
                MainActor.assumeIsolated { NSApplication.shared.terminate(nil) }
            }
            CFRunLoopWakeUp(CFRunLoopGetMain())
        }
        source.activate()
        return source
    }

    /// Disconnects before the app exits. Otherwise, macOS may block the
    /// connection for all apps until the headphones disconnect.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        Task {
            await model.stop()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}
