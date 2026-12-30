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

    @Test(arguments: ["Charcoal", "Fog", "Lemongrass", "Porcelain"], [false, true])
    func color(_ color: String, isDark: Bool) throws {
        let image = try #require(Drawings.image(of: "Pixel Buds Pro", color: color, isDark: isDark))
        #expect(image.isValid && image !== Drawings.image(of: "Pixel Buds Pro", isDark: isDark))
    }

    @Test func missing() {
        // The default one, which is coral.
        let image = Drawings.image(of: "Pixel Buds Pro", isDark: false)
        #expect(image != nil && Drawings.image(of: "Pixel Buds Pro", color: "Coral", isDark: false) === image)
        #expect(Drawings.fileName(of: "Pixel Buds Pro", color: "Fog", isDark: false) == "pixel-buds-pro-fog-light.svg")

        #expect(Drawings.fileName(of: "Pixel Buds Pro 2", isDark: true) == "pixel-buds-pro-2-dark.svg")
        #expect(Drawings.image(of: "Pixel Buds", isDark: false) == nil)
    }
}
