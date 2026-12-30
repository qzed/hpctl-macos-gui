import AppKit
import HeadphonesCore
import SwiftUI

/// Drawing of the headphones, or a symbol if there is none for the model. Grayed out
/// while these cannot be used.
struct DeviceIcon: View {
    enum Size {
        /// In the menu, next to the name.
        case small
        /// At the top of the settings.
        case large
    }

    let device: DeviceModel
    let size: Size

    @Environment(\.colorScheme) private var colorScheme

    private var isReady: Bool { device.status.state == .ready }

    var body: some View {
        Group {
            if let model = device.model, let image = Drawings.image(of: model, color: device.color, isDark: colorScheme == .dark) {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFit()
                    .saturation(isReady ? 1 : 0)
                    .opacity(isReady ? 1 : 0.45)
            } else {
                symbol
            }
        }
        // Same for both, as the model is not known before connecting for the first time.
        .frame(width: size == .small ? 36 : 120, height: size == .small ? 36 : 100)
        .accessibilityHidden(true)
    }

    private var symbol: some View {
        let diameter: CGFloat = size == .small ? 28 : 68
        return Image(systemName: device.status.symbol)
            .font(.system(size: size == .small ? 13 : 30, weight: .medium))
            .foregroundStyle(isReady ? AnyShapeStyle(.white) : AnyShapeStyle(.secondary))
            .frame(width: diameter, height: diameter)
            .background(isReady ? AnyShapeStyle(.tint) : AnyShapeStyle(.quaternary), in: .circle)
    }
}

/// The drawings in `Resources/Drawings`, with one for light and one for dark mode for
/// each model, and for some of their colors.
@MainActor
enum Drawings {
    /// Tests are not part of the app, so these have to set this.
    static var folder = Bundle.main.resourceURL?.appending(path: "Drawings")

    /// By their names, without an image for those that do not exist.
    private static var images: [String: NSImage?] = [:]

    /// The drawing in the given color, or the one for all others if there is none.
    static func image(of model: String, color: String? = nil, isDark: Bool) -> NSImage? {
        if let color, let image = image(named: fileName(of: model, color: color, isDark: isDark)) { return image }
        return image(named: fileName(of: model, isDark: isDark))
    }

    private static func image(named name: String) -> NSImage? {
        if let image = images[name] { return image }

        let image = folder.flatMap { NSImage(contentsOf: $0.appending(path: name)) }
        images[name] = .some(image)
        return image
    }

    /// E.g. `amiron-300-light.svg` for `AMIRON 300`, and `pixel-buds-pro-fog-light.svg`
    /// for a color.
    static func fileName(of model: String, color: String? = nil, isDark: Bool) -> String {
        [model, color, isDark ? "dark" : "light"].compactMap { $0 }.joined(separator: "-")
            .lowercased().replacing(" ", with: "-") + ".svg"
    }
}
