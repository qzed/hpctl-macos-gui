import Foundation
import HeadphonesCore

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

final class FakeDevice: HeadphonesDevice, @unchecked Sendable {
    let updates: FakeStatusUpdates
    private let fakeAddress: String
    private let initial: DeviceStatus
    private(set) var refreshed = 0

    init(_ address: String, _ status: DeviceStatus) {
        fakeAddress = address
        initial = status
        updates = FakeStatusUpdates(status)
        super.init(noHandle: NoHandle())
    }

    required init(unsafeFromHandle handle: UInt64) { fatalError() }

    override func address() -> String { fakeAddress }
    override func status() -> DeviceStatus { initial }
    override func statusUpdates() -> StatusUpdates { updates }
    override func refresh() async { refreshed += 1 }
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
