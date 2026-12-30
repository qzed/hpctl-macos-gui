import AppKit
import Foundation
import HeadphonesCore
import SwiftUI
import Testing

@testable import HeadphonesApp

@MainActor
struct MenuViewTests {
    /// Shows the menu in all states. Set SNAPSHOTS to a folder to save images of
    /// these, to look at them without any headphones.
    @Test func menu() async throws {
        let error = { ErrorInfo(kind: $0, message: "") }
        let headset = DeviceStatus(name: "Headset", state: .ready, battery: [
            BatteryLevel(part: .device, percent: 80, charging: nil, remaining: 36 * 3600)
        ])

        try await show("ready", [buds(.ready), headset, buds(.disconnected)])
        try await show("anc", [buds(.ready, properties: noiseControl("anc"))])
        try await show("transparency", [buds(.ready, properties: noiseControl("transparency"))])
        try await show("adaptive", [buds(.ready, properties: noiseControl("adaptive", adaptive: true))])
        let blocked = noiseControl("anc", blocked: "Needs both earbuds.")
        try await show("blocked", [buds(.ready, left: nil, properties: blocked)])
        try await show("reconnecting", [buds(.connecting(error: nil), properties: noiseControl("anc"))])
        try await show("eq", [buds(.ready, properties: noiseControl("off") + equalizer("custom"))])
        try await show("eq-preset", [buds(.ready, properties: noiseControl("off") + equalizer("bass"))])
        let bass = equalizer("bass", curves: ["bass": [4.5, 2, 0, 1.5, 0]])
        try await show("eq-preset-known", [buds(.ready, properties: noiseControl("off") + bass)])
        let eqBlocked = equalizer("custom", blocked: "Needs both earbuds.")
        try await show("eq-blocked", [buds(.ready, left: nil, properties: eqBlocked)])
        try await show("eq-changed", [buds(.ready, properties: equalizer("custom"))]) { _ in }
        try await show("eq-profile", [buds(.ready, properties: equalizer("custom"))]) { $0.save(); $0.draft = "Warm"; $0.finishNaming() }
        try await show("eq-long", [buds(.ready, properties: equalizer("custom"))]) {
            $0.save()
            $0.draft = "A profile with a rather long name"
            $0.finishNaming()
            $0.finishAdjusting([1, 1, 1, 1, 1])
        }
        try await show("eq-naming", [buds(.ready, properties: equalizer("custom"))]) { $0.save() }
        try await show("eq-asking", [buds(.ready, properties: equalizer("custom"))]) { $0.choose(.new) }
        try await show("eq-deleted", [buds(.ready, properties: equalizer("custom"))]) { $0.delete() }
        let models = [
            buds(.ready, model: "AMIRON 300"),
            DeviceStatus(name: "AVENTHO 300", model: "AVENTHO 300", state: .ready, battery: headset.battery),
            buds(.ready, model: "Pixel Buds Pro"),
            buds(.connecting(error: nil), model: "Pixel Buds Pro 2"),
        ]
        try await show("models", models)
        try await show("models-dark", models, collapsed: ["1", "2", "3"], appearance: .darkAqua)
        try await show("models-disconnected", [models[0], buds(.disconnected, model: "Pixel Buds Pro 2"), buds(.disconnected)])
        let two = [buds(.ready, properties: noiseControl("anc")), headset]
        try await show("collapsed", two, collapsed: ["0"])
        try await show("both-collapsed", two, collapsed: ["0", "1"])
        try await show("one-bud", [buds(.ready, left: nil)])
        try await show("connecting", [buds(.connecting(error: nil))])
        try await show("in-use", [buds(.failed(error: error(.notAccepted)))])
        try await show("trying-again", [buds(.connecting(error: error(.noResponse)))])
        try await show("none", [buds(.disconnected)])
        try await show("off", [buds(.disconnected)], bluetooth: .off)
        try await show("not-permitted", [], bluetooth: .notPermitted)
    }

    /// Not higher than the screen.
    @Test func height() async throws {
        let manager = FakeManager()
        let model = AppModel(manager: manager, profiles: ProfileStore(url: nil), defaults: .temporary())
        model.start()
        let status = buds(.ready, properties: noiseControl("anc") + equalizer("custom"))
        manager.devices.source.send([FakeDevice("1", status), FakeDevice("2", status)])
        for _ in 0..<1000 where model.devices.count != 2 {
            try await Task.sleep(for: .milliseconds(2))
        }

        // The window of the menu proposes different sizes, down to zero.
        for proposed in [0, 100, 5000] {
            let height = { maxHeight in
                NSHostingController(rootView: MenuView(model: model, maxHeight: maxHeight))
                    .sizeThatFits(in: CGSize(width: 0, height: proposed)).height
            }
            let full = height(5000)
            #expect(full > 700 && full < 1200)
            #expect(height(400) == 400)
            #expect(height(.infinity) == full)
        }
        await model.stop()
    }

    private func show(
        _ name: String, _ devices: [DeviceStatus], bluetooth: BluetoothState = .on, collapsed: [String] = [],
        appearance: NSAppearance.Name = .aqua, prepare: (EqualizerModel) -> Void = { _ in }
    ) async throws {
        Drawings.useSources()
        let manager = FakeManager()
        let model = AppModel(manager: manager, profiles: ProfileStore(url: nil), defaults: .temporary())
        model.start()
        manager.bluetooth.source.send(bluetooth)
        manager.devices.source.send(devices.enumerated().map { FakeDevice("\($0)", $1) })

        for _ in 0..<1000 where model.devices.count != devices.count || model.bluetooth != bluetooth {
            try await Task.sleep(for: .milliseconds(2))
        }

        for device in model.devices where collapsed.contains(device.id) {
            model.toggleCollapsed(device)
        }

        model.devices.first.map { prepare($0.equalizer) }

        let view = NSHostingView(rootView: MenuView(model: model).background(Color(nsColor: .windowBackgroundColor)))
        view.appearance = NSAppearance(named: appearance)
        view.frame.size = view.fittingSize
        view.layoutSubtreeIfNeeded()
        #expect(view.frame.width == MenuMetrics.width && view.frame.height > 60)

        if let folder = ProcessInfo.processInfo.environment["SNAPSHOTS"], !folder.isEmpty {
            let image = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: image)
            let data = try #require(image.representation(using: .png, properties: [:]))
            try data.write(to: URL(filePath: folder).appending(path: "\(name).png"))
        }
        await model.stop()
    }
}
