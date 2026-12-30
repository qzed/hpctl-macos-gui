import Foundation
import HeadphonesCore
import Observation

/// Runs the tests of headphones, one at a time.
@MainActor
@Observable
final class TestModel {
    enum State: Equatable {
        case running(since: Date)
        case completed([TestResult])
        case failed(Message)
    }

    /// The test that has been started last, until it is reset.
    private(set) var current: (id: String, state: State)?

    private let device: HeadphonesDevice
    private let isOutput: () -> Bool
    private var running: RunningTest?

    /// The function tells whether sound is played on the headphones.
    init(_ device: HeadphonesDevice, isOutput: @escaping () -> Bool) {
        self.device = device
        self.isOutput = isOutput
    }

    var isRunning: Bool { running != nil }

    func state(of test: Test) -> State? { current?.id == test.id ? current?.state : nil }

    func start(_ test: Test) {
        guard running == nil else { return }

        // The headphones would not hear anything, and somebody else might.
        guard isOutput() else {
            current = (test.id, .failed(Message(
                title: "Sound is played on another device",
                details: "Select these headphones as sound output of this Mac, then try again.")))
            return
        }

        let run = device.runTest(id: test.id)
        running = run
        current = (test.id, .running(since: .now))

        Task {
            let outcome = await run.outcome()
            running = nil

            switch outcome {
            case .completed(let results): current = (test.id, .completed(results))
            case .failed(let error) where error.kind != .cancelled: current = (test.id, .failed(error.testMessage))
            case .failed, nil: current = nil
            }
        }
    }

    /// Stop the test that is running. It has ended once the headphones are back to
    /// normal.
    func stop() { running?.stop() }

    /// Stop the test, and forget about the results of the last one.
    func reset() {
        stop()
        if !isRunning { current = nil }
    }
}
