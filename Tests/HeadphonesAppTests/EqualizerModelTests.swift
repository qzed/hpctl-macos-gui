import Foundation
import HeadphonesCore
import Testing

@testable import HeadphonesApp

private let bands = ["150 Hz", "250 Hz", "1 kHz", "4 kHz", "8 kHz"]
private let warm: [Float] = [3, 2, 0, -1, 0.5]
private let night: [Float] = [-3, -1.5, 0, 0.5, -1]
private let other: [Float] = [6, 0, 0, 0, 0]
private let flat: [Float] = [0, 0, 0, 0, 0]

@MainActor
struct EqualizerModelTests {
    let store = ProfileStore(url: nil)
    let defaults = UserDefaults.temporary()

    /// Headphones with the profiles "Warm" and "Night".
    private func connect(_ properties: [Property]) -> (EqualizerModel, FakeDevice, DeviceModel) {
        if store.profiles.isEmpty {
            _ = store.add("Warm", for: "1", bands: bands, gains: warm)
            _ = store.add("Night", for: "1", bands: bands, gains: night)
        }
        let fake = FakeDevice("1", buds(.ready, properties: properties))
        let device = DeviceModel(fake, profiles: store, defaults: defaults)
        return (device.equalizer, fake, device)
    }

    private func id(_ name: String) -> UUID { store.profiles.first { $0.name == name }!.id }
    private func gains(_ name: String) -> [Float]? { store.profiles.first { $0.name == name }?.gains }
    private var names: [String] { store.profiles.map(\.name) }

    private func wait(until condition: () -> Bool) async throws {
        for _ in 0..<1000 where !condition() {
            try await Task.sleep(for: .milliseconds(2))
        }
        try #require(condition())
    }

    @Test func change() {
        let (model, fake, device) = connect(equalizer("bass", gains: warm))
        #expect(model.current == .preset && model.name == "Bass" && model.gains == flat && !model.isChanged)

        // Already on the headphones, so only select it.
        model.choose(.profile(id("Warm")))
        #expect(fake.changes == [.choice(number: 3)] && model.name == "Warm" && !model.isChanged)

        model.finishAdjusting(other)
        #expect(model.name == "Warm" && model.isChanged && model.canRestore && gains("Warm") == warm)

        model.restore()
        #expect(fake.changes.last == .gains(gains: warm) && !model.isChanged && !model.canRestore)

        model.finishAdjusting(other)
        model.save()
        #expect(gains("Warm") == other && !model.isChanged && model.mode == .normal)

        model.resetToFlat()
        #expect(model.gains == flat && model.isChanged && model.name == "Warm")
        device.close()
    }

    /// Changes to a preset start from its curve, and make a new one.
    @Test func knownPreset() {
        let bass: [Float] = [4.5, 2, 0, 1.5, 0]
        let (model, fake, device) = connect(equalizer("bass", gains: warm, curves: ["bass": bass]))
        #expect(model.current == .preset && model.gains == bass && model.areGainsKnown && !model.isChanged)

        let changed = device.equalizer.gains.enumerated().map { $0 == 2 ? 1 : $1 }
        model.finishAdjusting(changed)
        #expect(fake.changes == [.gains(gains: [4.5, 2, 1, 1.5, 0])])
        #expect(model.current == .unsaved && model.gains == changed && model.isChanged && model.areGainsKnown)

        model.restore()
        #expect(model.name == "Bass" && model.gains == bass && names == ["Warm", "Night"])

        // Not known for this one.
        model.choose(.preset(.choice(number: 2)))
        #expect(model.name == "Neutral" && model.gains == flat && !model.areGainsKnown)
        device.close()
    }

    @Test func new() {
        let (model, _, device) = connect(equalizer("bass", gains: warm))
        model.finishAdjusting(other)
        #expect(model.current == .unsaved && model.name == "My EQ" && model.isChanged)

        // Back to the preset.
        model.restore()
        #expect(model.name == "Bass" && names == ["Warm", "Night"])

        model.finishAdjusting(other)
        model.save()
        #expect(model.mode == .naming && model.draft == "My EQ" && gains("My EQ") == other)
        model.draft = " night "
        model.finishNaming()
        #expect(model.name == "night 2" && model.mode == .normal && !model.isChanged)

        // Flat, and named as well.
        model.choose(.new)
        #expect(model.mode == .naming && model.gains == flat && model.name == "My EQ")
        model.draft = "  "
        model.menuClosed()
        #expect(names == ["Warm", "Night", "night 2", "My EQ"] && model.mode == .normal)
        device.close()
    }

    @Test func ask() {
        let (model, _, device) = connect(equalizer("custom", gains: warm))
        #expect(model.name == "Warm" && !model.isChanged)

        model.finishAdjusting(other)
        model.choose(.profile(id("Warm")))
        #expect(model.mode == .normal)

        let target = EqualizerModel.Target.profile(id("Night"))
        model.choose(target)
        #expect(model.mode == .asking(target) && model.gains == other)

        // Does not decide anything.
        model.menuClosed()
        #expect(model.mode == .normal && model.isChanged && model.name == "Warm")

        model.choose(target)
        model.answer(save: false)
        #expect(model.name == "Night" && !model.isChanged && gains("Warm") == warm)

        model.finishAdjusting(other)
        model.choose(.preset(.choice(number: 1)))
        model.answer(save: true)
        #expect(model.name == "Bass" && gains("Night") == other)
        device.close()
    }

    @Test func delete() {
        let (model, _, device) = connect(equalizer("custom", gains: warm))
        model.finishAdjusting(other)
        model.delete()
        #expect(model.name == "Off" && model.deletedName == "Warm" && names == ["Night"])

        // At the same place, and still changed.
        model.restore()
        #expect(names == ["Warm", "Night"] && model.name == "Warm" && model.gains == other && model.isChanged)
        #expect(model.deletedName == nil)

        // No question about something that is gone.
        model.delete()
        model.choose(.profile(id("Night")))
        #expect(model.mode == .normal && model.name == "Night" && model.deletedName == nil)

        model.delete()
        model.menuClosed()
        #expect(!model.canRestore && names.isEmpty)
        device.close()
    }

    @Test func duplicate() {
        let (model, _, device) = connect(equalizer("custom", gains: warm))
        model.finishAdjusting(other)
        model.duplicate()
        #expect(names == ["Warm", "Night", "Warm 2"] && gains("Warm") == warm && gains("Warm 2") == other)
        #expect(model.name == "Warm 2" && !model.isChanged && model.mode == .naming)
        device.close()
    }

    /// Still known after starting again.
    @Test func remembered() {
        let (model, fake, device) = connect(equalizer("custom", gains: warm))
        model.finishAdjusting(night)
        // Not mistaken for the profile with the same curve.
        #expect(model.name == "Warm" && model.isChanged)
        device.close()

        let again = DeviceModel(FakeDevice("1", fake.status()), profiles: store, defaults: defaults)
        #expect(again.equalizer.name == "Warm" && again.equalizer.isChanged)
        again.close()
    }

    /// Curves set by other apps are added, but not those that were discarded.
    @Test func foreign() {
        let (model, fake, device) = connect(equalizer("bass", gains: other))
        #expect(names == ["Warm", "Night", "My EQ"] && gains("My EQ") == other && model.name == "Bass")

        model.finishAdjusting([1, 1, 1, 1, 1])
        model.choose(.preset(.choice(number: 1)))
        model.answer(save: false)
        #expect(names.count == 3 && model.name == "Bass")
        device.close()

        // Not either after starting again.
        let again = DeviceModel(FakeDevice("1", fake.status()), profiles: store, defaults: defaults)
        #expect(names.count == 3)
        again.close()
    }

    /// Presets replace the curve.
    @Test func singleSet() {
        let (model, fake, device) = connect(equalizer("flat", gains: flat, isStored: false))
        #expect(model.name == "Flat" && model.current == .preset)

        model.adjust(other)
        #expect(model.name == "My EQ" && model.isChanged)
        model.restore()
        #expect(model.name == "Flat" && fake.changes.last == .choice(number: 0))

        // A flat profile is still that profile.
        model.choose(.new)
        model.finishNaming()
        #expect(model.name == "My EQ" && !model.isChanged)
        model.choose(.preset(.choice(number: 0)))
        #expect(model.name == "Flat")
        device.close()
    }

    @Test func failure() async throws {
        let (model, fake, device) = connect(equalizer("custom", gains: warm))
        fake.error = ErrorInfo(kind: .rejected, message: "")
        model.choose(.profile(id("Night")))
        try await wait { device.failure != nil }
        #expect(model.name == "Warm" && !model.isChanged && names.count == 2)
        device.close()
    }

    /// Each pair of headphones has its own profiles.
    @Test func otherDevice() {
        let (first, _, device) = connect(equalizer("custom", gains: warm))
        let fake = FakeDevice("2", buds(.ready, properties: equalizer("custom", gains: warm)))
        let second = DeviceModel(fake, profiles: store, defaults: defaults)
        #expect(second.equalizer.available.isEmpty && second.equalizer.current == .unsaved)

        // Names only have to be unique for the same ones.
        second.equalizer.save()
        second.equalizer.draft = "Warm"
        second.equalizer.finishNaming()
        #expect(second.equalizer.name == "Warm" && second.equalizer.available.count == 1)

        second.equalizer.finishAdjusting(other)
        second.equalizer.save()
        #expect(first.name == "Warm" && first.gains == warm && !first.isChanged && first.available.count == 2)
        device.close()
        second.close()
    }

    /// Cannot be used if the bands have changed.
    @Test func otherBands() {
        _ = store.add("Other", for: "1", bands: ["1 kHz"], gains: [1])
        let (model, _, device) = connect(equalizer("custom", gains: other))
        #expect(model.available.isEmpty && model.current == .unsaved)
        device.close()
    }
}
