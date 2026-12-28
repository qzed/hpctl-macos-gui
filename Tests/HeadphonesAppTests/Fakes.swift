import Foundation
import HeadphonesCore

@testable import HeadphonesApp

extension DeviceStatus {
    init(name: String?, state: ConnectionState, battery: [BatteryLevel]) {
        self.init(name: name, state: state, battery: battery, properties: [])
    }
}

/// Kept in memory only.
final class TemporaryDefaults: UserDefaults, @unchecked Sendable {
    private var values: [String: Any] = [:]

    override func object(forKey name: String) -> Any? { values[name] }
    override func set(_ value: Any?, forKey name: String) { values[name] = value }
}

extension UserDefaults {
    static func temporary() -> UserDefaults { TemporaryDefaults() }
}

/// Settings like the ones of earbuds, in the given mode.
func noiseControl(_ mode: String, blocked: String? = nil, adaptive: Bool = false) -> [Property] {
    let choice = { (number: UInt32, name: String, label: String, isReadOnly: Bool) in
        Choice(number: number, name: name, label: label, description: nil, isReadOnly: isReadOnly)
    }
    var modes = [
        choice(1, "anc", "Noise cancelling", false), choice(0, "off", "Off", false),
        choice(2, "transparency", "Transparency", false), choice(9, "inactive", "Inactive", true),
    ]
    if adaptive { modes.insert(choice(3, "adaptive", "Adaptive", false), at: 1) }

    let levels = [choice(100, "auto", "Auto", false)] + (0...5).map { choice($0, "\($0)", "\($0)", false) }
    let property = { (id: String, label: String, kind: PropertyKind, value: PropertyValue, isRelevant: Bool) in
        Property(
            id: id, label: label, description: nil, group: "noise-control", isMain: true,
            isSetting: id != "adaptive-anc-level", kind: kind, value: value,
            isPending: false, hasPreview: false, isPreviewable: false, blocked: id == "anc-mode" ? blocked : nil, isRelevant: isRelevant)
    }
    let number = modes.first { $0.name == mode }!.number
    return [
        property("anc-mode", "Noise control", .choice(choices: modes), .choice(number: number), true),
        property("anc-level", "Noise cancelling level", .choice(choices: levels), .choice(number: 100), mode == "anc"),
        property("transparency-level", "Transparency level", .int(min: 0, max: 5), .int(value: 3), mode == "transparency"),
        property("wind-noise-reduction", "Wind noise reduction", .switch, .switch(isOn: true), mode == "anc"),
        property("adaptive-anc-level", "Adaptive noise cancelling level", .int(min: 0, max: nil), .int(value: 3), mode == "anc"),
    ]
}

/// EQ with the given preset selected. Without `isStored`, headphones only have a
/// single set of gains, and custom is no preset that can be selected.
func equalizer(
    _ preset: String, gains: [Float] = [2, 1, 0, -1.5, 3], isStored: Bool = true, hasPreview: Bool = false,
    blocked: String? = nil
) -> [Property] {
    let names = isStored ? ["off", "bass", "neutral", "custom"] : ["flat", "custom"]
    let choices = names.enumerated().map { index, name in
        Choice(
            number: UInt32(index), name: name, label: name.capitalized, description: nil,
            isReadOnly: name == "custom" && !isStored)
    }
    let property = { (id: String, label: String, kind: PropertyKind, value: PropertyValue, hasPreview: Bool) in
        Property(
            id: id, label: label, description: nil, group: "equalizer", isMain: true, isSetting: true, kind: kind,
            value: value, isPending: false, hasPreview: hasPreview, isPreviewable: hasPreview && preset == "custom",
            blocked: blocked, isRelevant: true)
    }
    let bands = ["150 Hz", "250 Hz", "1 kHz", "4 kHz", "8 kHz"]
    let number = UInt32(names.firstIndex(of: preset)!)
    return [
        property("eq-preset", "EQ preset", .choice(choices: choices), .choice(number: number), false),
        property("custom-eq", "Custom EQ", .gains(bands: bands, min: -6, max: 6, step: isStored ? 0.5 : nil), .gains(gains: gains), hasPreview),
    ]
}

/// Provides values set by a test, in place of the ones from Rust.
final class Source<Value: Sendable>: @unchecked Sendable {
    private let stream: AsyncStream<Value>
    private let continuation: AsyncStream<Value>.Continuation

    init(_ value: Value) {
        (stream, continuation) = AsyncStream.makeStream()
        continuation.yield(value)
    }

    func send(_ value: Value) { continuation.yield(value) }
    func close() { continuation.finish() }

    /// Same as in Rust, this does not notice if the task is cancelled.
    func next() async -> Value? {
        await Task.detached { [stream] in
            var iterator = stream.makeAsyncIterator()
            return await iterator.next()
        }.value
    }
}

final class FakeBluetoothUpdates: BluetoothUpdates, @unchecked Sendable {
    let source = Source(BluetoothState.on)

    override func next() async -> BluetoothState? { await source.next() }
    override func close() { source.close() }
}

final class FakeDeviceUpdates: DeviceUpdates, @unchecked Sendable {
    let source = Source([HeadphonesDevice]())

    override func next() async -> [HeadphonesDevice]? { await source.next() }
    override func close() { source.close() }
}

final class FakeStatusUpdates: StatusUpdates, @unchecked Sendable {
    let source: Source<DeviceStatus>
    private(set) var isClosed = false

    init(_ status: DeviceStatus) {
        source = Source(status)
        super.init(noHandle: NoHandle())
    }

    required init(unsafeFromHandle handle: UInt64) { fatalError() }

    override func next() async -> DeviceStatus? { await source.next() }
    override func close() {
        isClosed = true
        source.close()
    }
}

final class FakeChange: SettingChange, @unchecked Sendable {
    private let source: Source<ErrorInfo?>

    init(_ error: ErrorInfo?) {
        source = Source(error)
        super.init(noHandle: NoHandle())
    }

    required init(unsafeFromHandle handle: UInt64) { fatalError() }

    override func error() async -> ErrorInfo? { await source.next() ?? nil }
}

final class FakeDevice: HeadphonesDevice, @unchecked Sendable {
    let updates: FakeStatusUpdates
    private let fakeAddress: String
    private var current: DeviceStatus
    private(set) var refreshed = 0
    private(set) var previews: [PropertyValue] = []
    private(set) var changes: [PropertyValue] = []

    /// Why changing settings fails, if so.
    var error: ErrorInfo?

    init(_ address: String, _ status: DeviceStatus) {
        fakeAddress = address
        current = status
        updates = FakeStatusUpdates(status)
        super.init(noHandle: NoHandle())
    }

    required init(unsafeFromHandle handle: UInt64) { fatalError() }

    override func address() -> String { fakeAddress }
    override func status() -> DeviceStatus { current }
    override func statusUpdates() -> StatusUpdates { updates }
    override func refresh() async { refreshed += 1 }

    override func set(id: String, value: PropertyValue) -> SettingChange {
        changes.append(value)
        let previous = current
        let index = current.properties.firstIndex { $0.id == id }!
        current.properties[index].value = value

        // Other settings apply to the new mode.
        if id == "anc-mode", let option = current.properties[index].options.first(where: { $0.value == value }) {
            let relevant = noiseControl(option.name!, adaptive: true).filter(\.isRelevant).map(\.id)
            for index in current.properties.indices where current.properties[index].group == "noise-control" {
                current.properties[index].isRelevant = relevant.contains(current.properties[index].id)
            }
        }

        // Selects it.
        if id == "custom-eq", let preset = current.properties.firstIndex(where: { $0.id == "eq-preset" }) {
            let custom = current.properties[preset].choices.first { $0.name == "custom" }!
            current.properties[preset].value = .choice(number: custom.number)
        }

        // Replaces the gains if there is only a single set of these.
        if id == "eq-preset", current.properties[index].choices.contains(where: { $0.name == "custom" && $0.isReadOnly }),
            let curve = current.properties.firstIndex(where: { $0.id == "custom-eq" })
        {
            current.properties[curve].value = .gains(gains: [0, 0, 0, 0, 0])
        }

        if error != nil {
            current = previous
        }
        updates.source.send(current)
        return FakeChange(error)
    }

    override func preview(id: String, value: PropertyValue) { previews.append(value) }
}

final class FakeManager: HeadphonesManager, @unchecked Sendable {
    let bluetooth = FakeBluetoothUpdates(noHandle: BluetoothUpdates.NoHandle())
    let devices = FakeDeviceUpdates(noHandle: DeviceUpdates.NoHandle())
    private(set) var started = 0
    private(set) var stopped = 0

    convenience init() { self.init(noHandle: NoHandle()) }

    override func start() { started += 1 }
    override func stop() async { stopped += 1 }
    override func bluetoothUpdates() -> BluetoothUpdates { bluetooth }
    override func deviceUpdates() -> DeviceUpdates { devices }
}
