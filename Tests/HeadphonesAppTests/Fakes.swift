import Foundation
import HeadphonesCore

@testable import HeadphonesApp

extension DeviceStatus {
    init(name: String?, model: String? = nil, state: ConnectionState, battery: [BatteryLevel]) {
        self.init(name: name, model: model, state: state, battery: battery, properties: [], tests: [], groups: [])
    }
}

extension Drawings {
    /// Use the ones of the repository.
    static func useSources() {
        folder = URL(filePath: #filePath).appending(path: "../../../Resources/Drawings").standardizedFileURL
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

func makeProperty(
    _ id: String, _ label: String, _ group: String, _ kind: PropertyKind, _ value: PropertyValue?,
    heading: String? = nil, part: Part? = nil, prominence: Prominence = .normal, isSetting: Bool = true, valueLabel: String? = nil,
    hasPreview: Bool = false, isPreviewable: Bool = false, blocked: String? = nil,
    interruption: Interruption? = nil, isRelevant: Bool = true
) -> Property {
    // The bindings do this for all types.
    let valueLabel = valueLabel ?? { if case .int(let value) = value { "\(value)" } else { nil } }()

    return Property(
        id: id, label: label, description: nil, group: group, heading: heading, part: part, prominence: prominence,
        isSetting: isSetting, kind: kind, value: value, valueLabel: valueLabel, isPending: false,
        hasPreview: hasPreview, isPreviewable: isPreviewable, blocked: blocked, interruption: interruption,
        isRelevant: isRelevant)
}

func makeChoices(_ labels: [String]) -> PropertyKind {
    .choice(choices: labels.enumerated().map {
        Choice(number: UInt32($0), name: $1.lowercased(), label: $1, description: nil, isReadOnly: false)
    })
}

let settingGroups = [
    ("noise-control", "Noise control"), ("equalizer", "Equalizer"), ("sound", "Sound"),
    ("touch-controls", "Touch controls"), ("wearing", "Wear detection"), ("calls", "Calls"),
    ("hearing", "Volume exposure"), ("voice-prompts", "Voice prompts"), ("device", "Earbuds"),
].map { Group(id: $0.0, label: $0.1) }

/// Everything that is shown in the settings window, a mix of different models.
func settings(blocked: String? = nil) -> [Property] {
    let actions = makeChoices(["Nothing", "Play or pause", "Next track", "Previous track"])
    let off = PropertyValue.switch(isOn: false), on = PropertyValue.switch(isOn: true)
    let touch = { (id: String, label: String, part: Part, value: UInt32) in
        makeProperty(id, label, "touch-controls", actions, .choice(number: value), part: part, blocked: blocked)
    }
    let exposure = { (id: String, label: String, part: Part, percent: Double) in
        makeProperty(
            id, label, "hearing", .float(min: 0, max: nil, step: nil), .float(value: percent), part: part,
            isSetting: false, valueLabel: "\(Int(percent))%")
    }
    let modes = [Choice](["Noise cancelling", "Off", "Transparency"].enumerated().map {
        Choice(number: UInt32($0), name: $1, label: $1, description: nil, isReadOnly: false)
    })
    return [
        makeProperty("low-latency", "Low latency mode", "sound", .switch, off),
        makeProperty("ldac", "LDAC", "sound", .switch, on, interruption: .reconnect),
        makeProperty("balance", "Balance", "sound", .int(min: -100, max: 100), .int(value: 10)),
        touch("tap-left", "Tap", .left, 1), touch("double-left", "Double tap", .left, 3),
        touch("tap-right", "Tap", .right, 1), touch("double-right", "Double tap", .right, 2),
        makeProperty("voice-assistant", "Voice assistant", "touch-controls", .switch, on),
        makeProperty("loop", "Noise control modes to switch between", "touch-controls", .flags(choices: modes, min: 2), .flags(numbers: [0, 2])),
        makeProperty("play-pause", "Auto play/pause", "wearing", .switch, on),
        makeProperty("sidetone", "Sidetone", "calls", makeChoices(["Off", "1", "2", "3", "4", "5"]), .choice(number: 2)),
        exposure("daily-left", "Last 24 hours", .left, 34), exposure("weekly-left", "Last 7 days", .left, 12),
        exposure("daily-right", "Last 24 hours", .right, 36), exposure("weekly-right", "Last 7 days", .right, 13),
        makeProperty("voice-prompts", "Voice prompts", "voice-prompts", .switch, on),
        makeProperty("language", "Language", "voice-prompts", makeChoices(["English", "German"]), .choice(number: 0), interruption: .restart),
        makeProperty("play-status", "Playback", "device", makeChoices(["Playing"]), .choice(number: 0), prominence: .detail, isSetting: false),
        makeProperty("auto-off", "Auto power-off", "device", makeChoices(["15 minutes", "30 minutes", "1 hour", "2 hours", "Never"]), .choice(number: 1)),
        makeProperty("name", "Name", "device", .text(minBytes: 1, maxBytes: 30), .text(text: "AMIRON 300"), blocked: blocked, interruption: .reconnect),
        makeProperty("setup", "Setup mode", "device", .switch, off, prominence: .internal),
        makeProperty("irrelevant", "Irrelevant", "device", .switch, off, isRelevant: false),
        makeProperty("unknown", "Unknown", "device", .switch, nil),
    ] + [
        ("Power", ["Power off", "Power on", "Low battery"]), ("Noise control", ["Noise cancelling on", "Transparency"]),
        ("Volume", ["Maximum volume", "Minimum volume"]),
    ].flatMap { heading, labels in
        labels.map { makeProperty("prompt-\($0)", $0, "voice-prompts", .switch, on, heading: heading, prominence: .detail) }
    }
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
        makeProperty(
            id, label, "noise-control", kind, value, prominence: .main, isSetting: id != "adaptive-anc-level",
            blocked: id == "anc-mode" ? blocked : nil, isRelevant: isRelevant)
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
/// single set of gains, and custom is no preset that can be selected. The curves of
/// presets are only known if given.
func equalizer(
    _ preset: String, gains: [Float] = [2, 1, 0, -1.5, 3], isStored: Bool = true, hasPreview: Bool = false,
    blocked: String? = nil, curves: [String: [Float]] = [:]
) -> [Property] {
    let names = isStored ? ["off", "bass", "neutral", "custom"] : ["flat", "custom"]
    let choices = names.enumerated().map { index, name in
        Choice(
            number: UInt32(index), name: name, label: name.capitalized, description: nil,
            isReadOnly: name == "custom" && !isStored)
    }
    let property = { (id: String, label: String, kind: PropertyKind, value: PropertyValue, hasPreview: Bool) in
        makeProperty(
            id, label, "equalizer", kind, value, prominence: .main, hasPreview: hasPreview,
            isPreviewable: hasPreview && preset == "custom", blocked: blocked)
    }
    let bands = ["150 Hz", "250 Hz", "1 kHz", "4 kHz", "8 kHz"]
    let number = UInt32(names.firstIndex(of: preset)!)
    let kind = PropertyKind.gains(
        bands: bands, min: -6, max: 6, step: isStored ? 0.5 : nil,
        presets: curves.map { PresetCurve(preset: $0.key, gains: $0.value) })
    return [
        property("eq-preset", "EQ preset", .choice(choices: choices), .choice(number: number), false),
        property("custom-eq", "Custom EQ", kind, .gains(gains: gains), hasPreview),
    ]
}

/// Provides values set by a test, in place of the ones from Rust.
final class Source<Value: Sendable>: @unchecked Sendable {
    private let stream: AsyncStream<Value>
    private let continuation: AsyncStream<Value>.Continuation

    init() { (stream, continuation) = AsyncStream.makeStream() }

    convenience init(_ value: Value) {
        self.init()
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

/// Ends once told to, or right away when stopped.
final class FakeTest: RunningTest, @unchecked Sendable {
    let source: Source<TestOutcome>

    init() {
        source = Source()
        super.init(noHandle: NoHandle())
    }

    required init(unsafeFromHandle handle: UInt64) { fatalError() }

    override func outcome() async -> TestOutcome? { await source.next() }
    override func stop() { source.send(.failed(error: ErrorInfo(kind: .cancelled, message: ""))) }
}

let eartipTest = Test(
    id: "eartip-fit-test", label: "Eartip fit test", description: "Long description", group: "wearing", duration: 40)

func makeResults(left: String, right: String) -> [TestResult] {
    let verdict = { (name: String) in
        Choice(
            number: 0, name: name, label: name == "good" ? "Good" : "Needs adjustment",
            description: name == "good" ? "The eartip fits well." : "Try reseating the bud or a different eartip.",
            isReadOnly: false)
    }
    let scores = { (name: String) in
        [
            TestScore(id: "fit", label: "Fit score", value: name == "good" ? "141" : "52", description: "A fit score between 80 and 200 is good."),
            TestScore(id: "noise", label: "Noise score", value: "7", description: "A noise score of up to 40 is good."),
        ]
    }
    return [
        TestResult(id: "left", label: "Left bud", verdict: verdict(left), scores: scores(left)),
        TestResult(id: "right", label: "Right bud", verdict: verdict(right), scores: scores(right)),
    ]
}

final class FakeDevice: HeadphonesDevice, @unchecked Sendable {
    let updates: FakeStatusUpdates
    private let fakeAddress: String
    private var current: DeviceStatus
    private(set) var refreshed = 0
    private(set) var previews: [PropertyValue] = []
    private(set) var changes: [PropertyValue] = []
    private(set) var tests: [FakeTest] = []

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

    override func runTest(id: String) -> RunningTest {
        tests.append(FakeTest())
        return tests.last!
    }

    override func details() async -> [Detail] {
        [
            Detail(id: "firmware", label: "Firmware version", value: "1.2.3"),
            Detail(id: "color", label: "Color", value: "Black"),
        ]
    }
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
