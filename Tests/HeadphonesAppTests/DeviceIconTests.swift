import AppKit
import Testing

@testable import HeadphonesApp

@MainActor
struct DeviceIconTests {
    init() { Drawings.useSources() }

    @Test(arguments: ["AMIRON 300", "AVENTHO 300", "Pixel Buds Pro", "Pixel Buds Pro 2"], [false, true])
    func drawing(model: String, isDark: Bool) throws {
        let image = try #require(Drawings.image(of: model, isDark: isDark))
        #expect(image.isValid && image.size.width > 300 && image.size.height > 200)
    }

    @Test func missing() {
        #expect(Drawings.fileName(of: "Pixel Buds Pro 2", isDark: true) == "pixel-buds-pro-2-dark.svg")
        #expect(Drawings.image(of: "Pixel Buds", isDark: false) == nil)
    }
}
