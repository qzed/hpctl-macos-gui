import CoreGraphics
import Foundation
import HeadphonesCore
import Testing

@testable import HeadphonesApp

struct EqualizerTests {
    private func make(_ properties: [Property]) throws -> Equalizer {
        try #require(Equalizer(buds(.ready, properties: properties)))
    }

    /// The curve is kept while another preset is selected.
    @Test func stored() throws {
        let bass = try make(equalizer("bass"))
        #expect(!bass.isCurveUsed && bass.selected == .choice(number: 1))
        #expect(bass.presets.map(\.label) == ["Off", "Bass", "Neutral"])
        #expect(try make(equalizer("custom")).isCurveUsed)

        // Selected while the curve is being changed.
        var properties = equalizer("bass")
        properties[1].isPending = true
        let pending = try make(properties)
        #expect(pending.isCurveUsed && pending.selected == .choice(number: 3))
    }

    /// Presets replace the curve.
    @Test func replaced() throws {
        let flat = try make(equalizer("flat", isStored: false))
        #expect(flat.isCurveUsed && flat.presets.map(\.label) == ["Flat"])

        // Cannot be selected.
        let custom = try make(equalizer("custom", isStored: false))
        #expect(custom.isCurveUsed && custom.presets.map(\.label) == ["Flat"] && custom.custom == nil)
    }

    /// The curves of presets are only known for some headphones.
    @Test func presetGains() throws {
        let curves: [String: [Float]] = ["bass": [4.5, 2, 0, 1.5, 0], "neutral": [1]]
        #expect(try make(equalizer("bass", curves: curves)).presetGains == [4.5, 2, 0, 1.5, 0])
        #expect(try make(equalizer("bass")).presetGains == nil)
        #expect(try make(equalizer("custom", curves: curves)).presetGains == nil)

        // Not for these bands.
        #expect(try make(equalizer("neutral", curves: curves)).presetGains == nil)
    }

    @Test func missing() throws {
        #expect(Equalizer(buds(.ready)) == nil)

        // Cannot be shown.
        #expect(try make(equalizer("bass", gains: [1])).curve == nil)
        #expect(try make(Array(equalizer("bass").dropFirst())).isCurveUsed)
    }

    @Test func gains() throws {
        let curve = try #require(try make(equalizer("custom")).curve)
        #expect(curve.gains(curve.gains, setting: 1, to: 2.7) == [2, 2.5, 0, -1.5, 3])
        #expect(curve.gains(curve.gains, setting: 0, to: -20)[0] == -6)
        #expect(curve.gains(curve.gains, setting: 0, to: 20)[0] == 6)
        #expect(!curve.isFlat)

        let labels = [1.5, -2, 0, -0.04, 1.26].map { EqualizerCurve.label($0, locale: Locale(identifier: "en_US")) }
        #expect(labels == ["+1.5", "−2", "0", "0", "+1.3"])
    }

    @Test func layout() {
        let layout = CurveLayout(range: -6...6, count: 5, size: CGSize(width: 300, height: 118))
        #expect(layout.x(0) == 30 && layout.x(4) == 270)
        #expect(layout.y(6) == 9 && layout.y(0) == 59 && layout.y(-6) == 109)
        #expect(layout.gain(at: 59) == 0)
        #expect([-5, 0, 59, 61, 400].map(layout.band) == [0, 0, 0, 1, 4])

        // Goes through all points, and stays between them.
        let gains: [Float] = [6, 6, -6, 0, 6]
        let (start, segments) = layout.curve(gains)
        #expect(start == CGPoint(x: 0, y: 9) && segments.count == 6)
        #expect(segments.prefix(5).map(\.2) == gains.enumerated().map { CGPoint(x: layout.x($0), y: layout.y($1)) })
        #expect(segments.allSatisfy { [$0.0, $0.1].allSatisfy { (9...109).contains($0.y) } })
    }
}
