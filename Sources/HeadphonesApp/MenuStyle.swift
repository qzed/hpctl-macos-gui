import SwiftUI

/// Dimensions of the menus of macOS.
enum MenuMetrics {
    static let width: CGFloat = 340
    /// Between the border of the menu and highlighted items, the same on all
    /// sides.
    static let margin: CGFloat = 5
    /// Between the border of the menu and its content.
    static let inset: CGFloat = 16
}

/// An item that is highlighted while the mouse is over it, like the ones in the
/// menus of macOS.
struct MenuItemStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        MenuItem(label: configuration.label, isPressed: configuration.isPressed)
    }
}

private struct MenuItem<Label: View>: View {
    let label: Label
    let isPressed: Bool

    @StateObject private var hover = Hover()

    var body: some View {
        label
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, MenuMetrics.inset - MenuMetrics.margin)
            .padding(.vertical, 6)
            .background(.primary.opacity(isPressed ? 0.26 : hover.isActive ? 0.17 : 0), in: shape)
            .contentShape(.rect)
            .onHover { hover.isActive = $0 }
            .padding(.horizontal, MenuMetrics.margin)
    }

    /// Follows the corners of the menu.
    private var shape: AnyShape {
        if #available(macOS 26, *) {
            AnyShape(.rect(corners: .concentric(minimum: 6), isUniform: true))
        } else {
            AnyShape(.rect(cornerRadius: 6, style: .continuous))
        }
    }

    /// `State` would require Xcode, see the README.
    private final class Hover: ObservableObject {
        @Published var isActive = false
    }
}

struct MenuDivider: View {
    var body: some View {
        Divider()
            .padding(.horizontal, MenuMetrics.inset)
            .padding(.vertical, 5)
    }
}
