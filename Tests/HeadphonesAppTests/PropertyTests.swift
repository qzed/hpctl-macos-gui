import AppKit
import HeadphonesCore
import SwiftUI
import Testing

@testable import HeadphonesApp

struct PropertyTests {
    private func shown(_ mode: String) -> [String] {
        buds(.ready, properties: noiseControl(mode)).shownProperties(in: KnownGroup.noiseControl).map(\.id)
    }

    /// Only what is of any use in the current mode.
    @Test func shownProperties() {
        #expect(shown("off") == ["anc-mode"])
        #expect(shown("transparency") == ["anc-mode", "transparency-level"])
        #expect(shown("anc") == ["anc-mode", "anc-level", "wind-noise-reduction", "adaptive-anc-level"])
        #expect(buds(.ready, properties: noiseControl("off")).shownProperties(in: "other").isEmpty)

        // Not known.
        var status = buds(.ready, properties: noiseControl("off"))
        status.properties[0].value = nil
        #expect(status.shownProperties(in: KnownGroup.noiseControl).isEmpty)
    }

    @Test func options() {
        let properties = noiseControl("anc")
        // Without the one that cannot be selected.
        #expect(properties[0].options.map(\.label) == ["Noise cancelling", "Off", "Transparency"])
        #expect(properties[1].options.map(\.label) == ["Auto", "0", "1", "2", "3", "4", "5"])
        #expect(properties[2].options.map(\.value) == (0...5).map { .int(value: $0) })
        #expect(properties[3].options.isEmpty && properties[4].options.isEmpty)
    }

    @Test func valueLabel() {
        var properties = noiseControl("inactive")
        #expect(properties.map(\.valueLabel) == ["Inactive", "Auto", "3", "On", "3"])

        properties[0].value = .choice(number: 50)
        #expect(properties[0].valueLabel == "Unknown")
    }
}

@MainActor
struct SegmentedControlTests {
    /// Shows the actual value, and not one that has been refused.
    @Test func select() {
        var value: PropertyValue? = .int(value: 3)
        var isRefused = true
        let binding = Binding(get: { value }, set: { if !isRefused { value = $0 } })

        let options = noiseControl("transparency")[2].options
        let coordinator = SegmentedControl(label: "Level", options: options, value: binding).makeCoordinator()
        let control = NSSegmentedControl(labels: options.map(\.label), trackingMode: .selectOne, target: nil, action: nil)

        control.selectedSegment = 5
        coordinator.select(control)
        #expect(value == .int(value: 3) && control.selectedSegment == 3)

        isRefused = false
        control.selectedSegment = 5
        coordinator.select(control)
        #expect(value == .int(value: 5))
    }
}
