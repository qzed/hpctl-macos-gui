import HeadphonesCore

/// Provides a value whenever it has changed.
protocol Updates: AnyObject, Sendable {
    associatedtype Value: Sendable

    func next() async -> Value?
    func close()
}

extension BluetoothUpdates: Updates {}
extension DeviceUpdates: Updates {}
extension StatusUpdates: Updates {}

extension Updates {
    /// Call the function with the current value and each new one, until there are
    /// no more or the task is cancelled.
    @MainActor
    func forEach(_ body: (Value) -> Void) async {
        // Cancelling a task does not stop Rust functions.
        await withTaskCancellationHandler {
            while let value = await next(), !Task.isCancelled {
                body(value)
            }
        } onCancel: {
            close()
        }
    }
}
