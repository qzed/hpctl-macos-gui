import Foundation
import HeadphonesCore
import Testing

@testable import HeadphonesApp

func buds(
    _ state: ConnectionState, model: String? = nil, left: UInt8? = 80, properties: [Property] = []
) -> DeviceStatus {
    DeviceStatus(name: model ?? "Buds", model: model, state: state, battery: [
        BatteryLevel(part: .left, percent: left, charging: nil, remaining: 6 * 3600 + 30 * 60),
        BatteryLevel(part: .right, percent: 75, charging: .notCharging, remaining: 7 * 3600),
        BatteryLevel(part: .case, percent: 40, charging: .charging, remaining: nil),
    ], properties: properties, tests: [], groups: settingGroups)
}

@MainActor
struct AppModelTests {
    /// Wait until the condition is met, but not forever.
    func wait(until condition: () -> Bool) async throws {
        for _ in 0..<1000 where !condition() {
            try await Task.sleep(for: .milliseconds(2))
        }
        try #require(condition())
    }

    @Test func updates() async throws {
        let manager = FakeManager()
        let model = AppModel(manager: manager, profiles: ProfileStore(url: nil), defaults: .temporary())
        model.start()

        let (first, second) = (FakeDevice("1", buds(.ready)), FakeDevice("2", buds(.disconnected)))
        manager.devices.source.send([first, second])
        try await wait { model.devices.count == 2 && model.bluetooth == .on }

        first.updates.source.send(buds(.ready, left: 60))
        try await wait { model.devices[0].status.battery[0].percent == 60 }

        // Only the ones that are connected are read again.
        model.refresh()
        try await wait { first.refreshed == 1 }
        #expect(second.refreshed == 0)

        // Known ones keep their state, and ones that are gone are not watched
        // any more.
        let known = model.devices[1]
        manager.devices.source.send([FakeDevice("2", buds(.disconnected))])
        try await wait { model.devices.count == 1 }
        #expect(model.devices[0] === known)
        try await wait { first.updates.isClosed }
        #expect(!second.updates.isClosed)

        await model.stop()
        #expect(manager.stopped == 1)
        try await wait { second.updates.isClosed }
    }

    @Test func changeSetting() async throws {
        let fake = FakeDevice("1", buds(.ready, properties: noiseControl("off")))
        let device = DeviceModel(fake, profiles: ProfileStore(url: nil), defaults: .temporary())
        let mode = { device.status.properties[0] }

        // Shown right away, and after the update.
        device.set(mode(), to: .choice(number: 1))
        #expect(mode().value == .choice(number: 1))

        // Shows the previous value if it fails.
        fake.error = ErrorInfo(kind: .rejected, message: "")
        device.set(mode(), to: .choice(number: 2))
        #expect(mode().value == .choice(number: 1))
        try await wait { device.failure != nil }
        #expect(device.failure?.title == "Could not change “Noise control”")

        // There is a newer change, which removes the message.
        fake.error = ErrorInfo(kind: .cancelled, message: "")
        device.set(mode(), to: .choice(number: 2))
        #expect(device.failure == nil)
        try await Task.sleep(for: .milliseconds(20))
        #expect(device.failure == nil)

        device.close()
    }

    /// Stay in the settings window if they disconnect, e.g. when changing LDAC.
    @Test func configurable() async throws {
        let manager = FakeManager()
        let model = AppModel(manager: manager, profiles: ProfileStore(url: nil), defaults: .temporary())
        model.start()

        let known = FakeDevice("1", buds(.ready, properties: settings()))
        manager.devices.source.send([known, FakeDevice("2", buds(.disconnected))])
        try await wait { model.devices.count == 2 }
        #expect(model.configurable.map(\.id) == ["1"])

        known.updates.source.send(buds(.disconnected, properties: settings()))
        try await wait { model.connected.isEmpty }
        #expect(model.configurable.map(\.id) == ["1"])
        await model.stop()
    }

    /// Previews if possible, and otherwise changes the setting for each step.
    @Test func adjust() {
        let values = [1, 2].map { PropertyValue.gains(gains: [$0, 0, 0, 0, 0]) }

        func drag(_ properties: [Property]) -> FakeDevice {
            let fake = FakeDevice("1", buds(.ready, properties: properties))
            let device = DeviceModel(fake, profiles: ProfileStore(url: nil), defaults: .temporary())
            let curve = device.status.properties[1]
            values.forEach { device.adjust(curve, to: $0) }
            device.finishAdjusting(curve, to: values[1])
            device.close()
            return fake
        }

        let preview = drag(equalizer("custom", hasPreview: true))
        #expect(preview.previews == values && preview.changes == [values[1]])

        // Not selected yet.
        let other = drag(equalizer("bass", hasPreview: true))
        #expect(other.previews.isEmpty && other.changes == [values[1]])

        // The last one has been set already.
        let direct = drag(equalizer("bass"))
        #expect(direct.previews.isEmpty && direct.changes == values)
    }

    /// Known before connecting, also after starting the app again.
    @Test func model() async throws {
        let defaults = UserDefaults.temporary()
        func start(_ address: String, _ status: DeviceStatus) -> (DeviceModel, FakeDevice) {
            let fake = FakeDevice(address, status)
            return (DeviceModel(fake, profiles: ProfileStore(url: nil), defaults: defaults), fake)
        }

        let (first, fake) = start("1", buds(.connecting(error: nil)))
        #expect(first.model == nil)
        fake.updates.source.send(buds(.ready, model: "AMIRON 300"))
        try await wait { first.model != nil }
        #expect(first.model == "AMIRON 300")
        first.close()

        // Connected already.
        let (second, _) = start("2", buds(.ready, model: "AVENTHO 300"))
        #expect(second.model == "AVENTHO 300")
        second.close()

        for (address, model) in [("1", "AMIRON 300"), ("2", "AVENTHO 300"), ("3", nil)] {
            let (device, _) = start(address, buds(.disconnected))
            #expect(device.model == model)
            device.close()
        }
    }

    @Test func collapse() async throws {
        let defaults = UserDefaults.temporary()
        let manager = FakeManager()
        let model = AppModel(manager: manager, profiles: ProfileStore(url: nil), defaults: defaults)
        model.start()
        let (first, second) = (FakeDevice("1", buds(.ready)), FakeDevice("2", buds(.ready)))
        manager.devices.source.send([first, second])
        try await wait { model.devices.count == 2 }

        model.toggleCollapsed(model.devices[0])
        #expect(model.devices.map(model.isCollapsed) == [true, false])

        // Always expanded if there are no others.
        second.updates.source.send(buds(.disconnected))
        try await wait { !model.isCollapsible }
        #expect(!model.isCollapsed(model.devices[0]))

        // Still known after starting again.
        second.updates.source.send(buds(.ready))
        try await wait { model.isCollapsible }
        let other = AppModel(manager: FakeManager(), profiles: ProfileStore(url: nil), defaults: defaults)
        #expect(other.collapsed == ["1"])

        model.toggleCollapsed(model.devices[0])
        #expect(model.devices.map(model.isCollapsed) == [false, false])
        await model.stop()
    }

    /// The manager stops if Bluetooth is not allowed.
    @Test func notPermitted() async throws {
        let manager = FakeManager()
        let model = AppModel(manager: manager, profiles: ProfileStore(url: nil), defaults: .temporary())
        model.start()

        try await wait { model.bluetooth == .on }
        model.refresh()
        #expect(manager.started == 1)

        manager.bluetooth.source.send(.notPermitted)
        try await wait { model.bluetooth == .notPermitted }
        model.refresh()
        #expect(manager.started == 2)
    }

    /// Uses the actual library, without accessing Bluetooth.
    @Test func library() async throws {
        let manager = HeadphonesManager()
        let updates = manager.bluetoothUpdates()
        #expect(await updates.next() == .unknown)

        // Ends if the task is cancelled while waiting.
        let task = Task { await updates.forEach { _ in } }
        try await Task.sleep(for: .milliseconds(20))
        task.cancel()
        await task.value
    }

    /// Read once connected, and stored for the next time.
    @Test func color() async throws {
        let defaults = UserDefaults.temporary()
        let connect = { (state: ConnectionState) in
            DeviceModel(FakeDevice("1", buds(state)), profiles: ProfileStore(url: nil), defaults: defaults)
        }

        var device = connect(.connecting(error: nil))
        try await Task.sleep(for: .milliseconds(20))
        #expect(device.color == nil && device.details.isEmpty)
        device.close()

        device = connect(.ready)
        for _ in 0..<1000 where device.color == nil { try await Task.sleep(for: .milliseconds(1)) }
        #expect(device.color == "Black")
        device.close()

        device = connect(.disconnected)
        #expect(device.color == "Black" && device.details.isEmpty)
        device.close()
    }
}
