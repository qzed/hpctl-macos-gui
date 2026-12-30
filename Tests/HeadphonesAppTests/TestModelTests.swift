import AppKit
import HeadphonesCore
import SwiftUI
import Testing

@testable import HeadphonesApp

@MainActor
struct TestModelTests {
    private let device = FakeDevice("1", buds(.ready))

    private func wait(for model: TestModel, _ condition: (TestModel) -> Bool) async throws {
        for _ in 0..<1000 where !condition(model) { try await Task.sleep(for: .milliseconds(1)) }
        #expect(condition(model))
    }

    private func isRunning(_ state: TestModel.State?) -> Bool {
        if case .running = state { true } else { false }
    }

    @Test func run() async throws {
        let model = TestModel(device) { true }
        #expect(model.state(of: eartipTest) == nil)

        // Only one at a time.
        model.start(eartipTest)
        model.start(eartipTest)
        #expect(device.tests.count == 1 && isRunning(model.state(of: eartipTest)))

        let results = makeResults(left: "good", right: "needs-adjustment")
        device.tests[0].source.send(.completed(results: results))
        try await wait(for: model) { !$0.isRunning }
        #expect(model.state(of: eartipTest) == .completed(results))
        #expect(results[0].summary == "Fit score 141 · Noise score 7")
        #expect(results.explanation == "A fit score between 80 and 200 is good. A noise score of up to 40 is good.")

        // The previous result is gone.
        model.start(eartipTest)
        #expect(isRunning(model.state(of: eartipTest)))
        device.tests[1].source.send(.failed(error: ErrorInfo(kind: .noResponse, message: "")))
        try await wait(for: model) { !$0.isRunning }
        guard case .failed(let message) = model.state(of: eartipTest) else { return #expect(Bool(false)) }
        #expect(message.details == "The headphones are not responding.")

        model.reset()
        #expect(model.state(of: eartipTest) == nil)
    }

    @Test func stop() async throws {
        let model = TestModel(device) { true }
        model.start(eartipTest)

        // It takes a moment until the headphones are back to normal.
        model.reset()
        #expect(model.isRunning)
        try await wait(for: model) { !$0.isRunning }
        #expect(model.state(of: eartipTest) == nil)
    }

    /// Does not play the sound for others to hear.
    @Test func otherOutput() {
        let model = TestModel(device) { false }
        model.start(eartipTest)
        #expect(device.tests.isEmpty && !model.isRunning)
        guard case .failed(let message) = model.state(of: eartipTest) else { return #expect(Bool(false)) }
        #expect(message.title == "Sound is played on another device")
    }

    @Test func output() {
        #expect(AudioOutput.matches("01-23-45-67-89-AB:output", address: "01:23:45:67:89:AB"))
        #expect(AudioOutput.matches("01-23-45-67-89-ab:output", address: "01:23:45:67:89:AB"))
        #expect(!AudioOutput.matches("01-23-45-67-89-AC:output", address: "01:23:45:67:89:AB"))
        #expect(!AudioOutput.matches("BuiltInSpeakerDevice", address: "01:23:45:67:89:AB"))
    }

    /// In the section it belongs to, also if there is nothing else.
    @Test func layout() {
        var status = buds(.ready, properties: settings())
        status.tests = [eartipTest]
        #expect(status.settings.first { $0.id == "wearing" }?.rows.map(\.id) == ["play-pause", "eartip-fit-test"])

        status.properties = []
        #expect(status.settings.map(\.id) == ["wearing"] && status.settings[0].blocked.isEmpty)
    }

    /// Set SNAPSHOTS to a folder to save images, see `MenuViewTests`.
    @Test func view() async throws {
        let models = (0..<5).map { index in TestModel(device) { index != 4 } }
        for model in models.dropFirst() { model.start(eartipTest) }
        device.tests[1].source.send(.completed(results: makeResults(left: "good", right: "good")))
        device.tests[2].source.send(.completed(results: makeResults(left: "good", right: "needs-adjustment")))
        for model in models[2...3] { try await wait(for: model) { !$0.isRunning } }

        let form = Form { ForEach(0..<5) { index in Section { TestView(test: eartipTest, model: models[index]) } } }
        let view = NSHostingView(rootView: form.formStyle(.grouped).frame(width: 540, height: 760))
        view.appearance = NSAppearance(named: .aqua)
        view.frame.size = view.fittingSize
        view.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(50))
        #expect(view.frame.width == 540)

        if let folder = ProcessInfo.processInfo.environment["SNAPSHOTS"], !folder.isEmpty {
            let image = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: image)
            let data = try #require(image.representation(using: .png, properties: [:]))
            try data.write(to: URL(filePath: folder).appending(path: "tests.png"))
        }
        models[1].stop()
    }
}
