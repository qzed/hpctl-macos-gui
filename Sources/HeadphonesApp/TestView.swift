import HeadphonesCore
import SwiftUI

/// A test in the settings, with its progress and result.
struct TestView: View {
    let test: Test
    let model: TestModel

    private var state: TestModel.State? { model.state(of: test) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(test.label)
                    if let instructions {
                        Text(instructions)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
                button
            }

            switch state {
            case .running(let start): progress(since: start)
            case .completed(let results):
                ForEach(results, id: \.id) { TestResultView(result: $0) }
                if results.isEmpty { Text("There is no result. Try again.").foregroundStyle(.secondary) }
                if let explanation = results.explanation {
                    Text(explanation).font(.subheadline).foregroundStyle(.secondary)
                }
            case .failed(let message):
                TestNote(symbol: "exclamationmark.triangle.fill", color: .orange, title: message.title, details: message.details)
            case nil: EmptyView()
            }
        }
    }

    @ViewBuilder private var button: some View {
        switch state {
        case .running: Button("Stop") { model.stop() }
        case .completed: startButton("Test Again")
        case .failed: startButton("Try Again")
        case nil: startButton("Start")
        }
    }

    private func startButton(_ title: String) -> some View {
        Button(title) { model.start(test) }.disabled(model.isRunning)
    }

    private var instructions: String? {
        // Shorter than the one of the headphones, which does not know the app.
        test.id == KnownTest.eartipFit
            ? "Wear both earbuds, set the volume to about half, pause other audio, and stay still. This plays a sound for up to \(Int(test.duration ?? 40)) seconds."
            : test.description
    }

    @ViewBuilder private func progress(since start: Date) -> some View {
        if let duration = test.duration, duration > 0 {
            TimelineView(.periodic(from: start, by: 0.25)) { context in
                // It may complete earlier, or take a bit longer.
                ProgressView(value: min(max(context.date.timeIntervalSince(start) / duration, 0), 1))
            }
            .accessibilityLabel("Test is running")
        } else {
            ProgressView().controlSize(.small)
        }
    }
}

private struct TestResultView: View {
    let result: TestResult

    private var isGood: Bool { result.verdict.name == KnownChoice.good }

    var body: some View {
        TestNote(
            symbol: isGood ? "checkmark.circle.fill" : "exclamationmark.triangle.fill",
            color: isGood ? .green : .orange,
            title: "\(result.label): \(result.verdict.label)",
            details: [isGood ? nil : result.verdict.description, result.summary].compactMap { $0 }.joined(separator: "\n"))
    }
}

extension TestResult {
    /// All scores, e.g. `Fit score 120 · Noise score 5`.
    var summary: String? {
        scores.isEmpty ? nil : scores.map { "\($0.label) \($0.value)" }.joined(separator: " · ")
    }
}

extension [TestResult] {
    /// Which scores are good, once for all parts.
    var explanation: String? {
        let descriptions = flatMap(\.scores).compactMap(\.description).reduce(into: [String]()) {
            if !$0.contains($1) { $0.append($1) }
        }
        return descriptions.isEmpty ? nil : descriptions.joined(separator: " ")
    }
}

private struct TestNote: View {
    let symbol: String
    let color: Color
    let title: String
    let details: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: symbol).foregroundStyle(color).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let details, !details.isEmpty {
                    Text(details).font(.subheadline).foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}
