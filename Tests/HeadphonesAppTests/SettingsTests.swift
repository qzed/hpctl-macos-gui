import AppKit
import HeadphonesCore
import SwiftUI
import Testing

@testable import HeadphonesApp

@MainActor
struct SettingsTests {
    private func sections(_ properties: [Property]) -> [SettingsSection] {
        buds(.ready, properties: properties).settings
    }

    @Test func layout() {
        let sections = sections(noiseControl("anc") + equalizer("bass") + settings())

        // Nothing that is in the menu already, and no empty sections.
        #expect(sections.map(\.id) == [
            "sound", "touch-controls", "wearing", "calls", "hearing", "voice-prompts", "device",
        ])
        #expect(sections[0].rows.map(\.id) == ["low-latency", "ldac", "balance"])

        // Both sides next to each other, as a single row.
        #expect(sections[1].rows.map(\.id) == ["sides-Tap", "voice-assistant", "loop"])
        guard case .sides(let sides) = sections[1].rows[0] else { return #expect(Bool(false)) }
        #expect(sides.map(\.label) == ["Tap", "Double tap"])
        #expect(sides.map { [$0.left?.id, $0.right?.id] } == [["tap-left", "tap-right"], ["double-left", "double-right"]])

        // Same for states.
        guard case .sides(let exposure) = sections[4].rows.first else { return #expect(Bool(false)) }
        #expect(sections[4].rows.count == 1 && exposure.map(\.label) == ["Last 24 hours", "Last 7 days"])
        #expect(exposure.map { [$0.left?.valueLabel, $0.right?.valueLabel] } == [["34%", "36%"], ["12%", "13%"]])

        // Folded away, but without states that cannot be changed.
        #expect(sections[5].table?.map(\.heading) == ["Power", "Noise control", "Volume"])
        #expect(sections[5].table?.map(\.switches.count) == [3, 2, 2])
        #expect(sections[6].rows.map(\.id) == ["auto-off"] && sections[6].details.isEmpty && sections[6].table == nil)

        // At the top.
        #expect(buds(.ready, properties: settings()).nameProperty?.value == .text(text: "AMIRON 300"))
    }

    /// Only once for settings that are blocked for the same reason.
    @Test func blocked() {
        let sections = sections(settings(blocked: "Needs both earbuds."))
        #expect(sections.map(\.blocked.count) == [0, 1, 0, 0, 0, 0, 0])
    }

    /// Also shows the current value if it cannot be selected.
    @Test func options() {
        let mode = noiseControl("inactive")[0]
        #expect(mode.shownOptions.map(\.label) == ["Noise cancelling", "Off", "Transparency", "Inactive"])

        var language = settings().first { $0.id == "language" }!
        #expect(language.shownOptions.map(\.label) == ["English", "German"])
        language.value = .choice(number: 9)
        language.valueLabel = "Unknown (9)"
        #expect(language.shownOptions.map(\.label) == ["English", "German", "Unknown (9)"])
    }

    private func connect(_ properties: [Property], model: String? = nil) -> (DeviceModel, FakeDevice) {
        let fake = FakeDevice("1", buds(.ready, model: model, properties: properties))
        return (DeviceModel(fake, profiles: ProfileStore(url: nil), defaults: .temporary()), fake)
    }

    /// Asks before the headphones restart.
    @Test func confirm() async {
        let (device, fake) = connect(settings())
        let property = { (id: String) in device.status.properties.first { $0.id == id }! }

        device.change(property("ldac"), to: .switch(isOn: false))
        #expect(fake.changes == [.switch(isOn: false)] && device.unconfirmed == nil)

        device.change(property("language"), to: .choice(number: 1))
        #expect(fake.changes.count == 1 && device.unconfirmed != nil)
        device.confirm(false)
        #expect(fake.changes.count == 1 && device.unconfirmed == nil)

        device.change(property("language"), to: .choice(number: 1))
        device.confirm(true)
        #expect(fake.changes.last == .choice(number: 1) && device.unconfirmed == nil)

        await device.loadDetails()
        #expect(device.details.map(\.value) == ["1.2.3", "Black"])
        device.close()
    }

    /// Tabs can only be added while the window is visible, so this has to notice each
    /// time, also if the window does not become the key one.
    @Test func windowVisibility() async throws {
        let state = SettingsWindow()
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1, height: 1), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.alphaValue = 0
        window.contentView = NSHostingView(
            rootView: Color.clear.background(WindowObserver(visibilityChanged: { state.isVisible = $0 }, becameKey: {})))
        window.orderFrontRegardless()
        window.contentView?.layoutSubtreeIfNeeded()

        for isVisible in [false, true, false] {
            if isVisible { window.orderFrontRegardless() } else { window.close() }
            for _ in 0..<1000 where state.isVisible != isVisible {
                try await Task.sleep(for: .milliseconds(1))
            }
            #expect(state.isVisible == isVisible)
        }
    }

    /// Set SNAPSHOTS to a folder to save images, see `MenuViewTests`.
    @Test func view() async throws {
        Drawings.useSources()
        let (device, _) = connect(settings(), model: "AMIRON 300")
        let (blocked, _) = connect(settings(blocked: "Needs both earbuds."))
        blocked.change(blocked.status.properties.first { $0.id == "language" }!, to: .choice(number: 1))

        for (name, device) in [("settings", device), ("settings-blocked", blocked)] {
            await device.loadDetails()
            let view = NSHostingView(rootView: DeviceSettingsView(device: device).frame(width: 540, height: 1500))
            view.appearance = NSAppearance(named: .aqua)
            view.frame.size = view.fittingSize
            view.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(50))
            #expect(view.frame.width == 540)

            if let folder = ProcessInfo.processInfo.environment["SNAPSHOTS"], !folder.isEmpty {
                let image = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
                view.cacheDisplay(in: view.bounds, to: image)
                let data = try #require(image.representation(using: .png, properties: [:]))
                try data.write(to: URL(filePath: folder).appending(path: "\(name).png"))
            }
            device.close()
        }
    }
}
