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

extension View {
    /// Align this with the titles of menu items, with an optional background.
    func menuItemPadding(background: some ShapeStyle = .clear, in shape: some Shape = .rect) -> some View {
        frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, MenuMetrics.inset - MenuMetrics.margin)
            .padding(.vertical, 6)
            .background(background, in: shape)
            .contentShape(.rect)
            .padding(.horizontal, MenuMetrics.margin)
    }
}

private struct MenuItem<Label: View>: View {
    let label: Label
    let isPressed: Bool

    @StateObject private var hover = Hover()

    var body: some View {
        label
            .menuItemPadding(background: .primary.opacity(isPressed ? 0.26 : hover.isActive ? 0.17 : 0), in: shape)
            .onHover { hover.isActive = $0 }
    }

    /// Follows the corners of the menu.
    private var shape: AnyShape {
        if #available(macOS 26, *) {
            AnyShape(.rect(corners: .concentric(minimum: 6), isUniform: true))
        } else {
            AnyShape(.rect(cornerRadius: 6, style: .continuous))
        }
    }
}

/// One of several options next to each other, highlighted if it is selected or
/// the mouse is over it.
struct OptionStyle: ButtonStyle {
    let isSelected: Bool
    let cornerRadius: CGFloat

    /// Whether to show a background if it is not highlighted.
    var isFilled = false

    func makeBody(configuration: Configuration) -> some View {
        OptionLabel(style: self, label: configuration.label, isPressed: configuration.isPressed)
    }
}

private struct OptionLabel<Label: View>: View {
    let style: OptionStyle
    let label: Label
    let isPressed: Bool

    @StateObject private var hover = Hover()
    @Environment(\.isEnabled) private var isEnabled

    /// Selecting it again has no effect, so do not suggest that.
    private var highlight: Double {
        guard isEnabled, !style.isSelected else { return 0 }
        return isPressed ? 0.2 : hover.isActive ? 0.12 : 0
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: style.cornerRadius, style: .continuous)

        label
            .foregroundStyle(style.isSelected ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
            .background(.primary.opacity(highlight), in: shape)
            .background(background, in: shape)
            .contentShape(.rect)
            .opacity(isEnabled ? 1 : 0.5)
            .onHover { hover.isActive = $0 }
    }

    private var background: AnyShapeStyle {
        if style.isSelected {
            AnyShapeStyle(.tint)
        } else if style.isFilled {
            AnyShapeStyle(.quaternary)
        } else {
            AnyShapeStyle(.clear)
        }
    }
}

/// Whether the mouse is over a view. `State` would require Xcode, see the README.
private final class Hover: ObservableObject {
    @Published var isActive = false
}

struct MenuDivider: View {
    var body: some View {
        Divider()
            .padding(.horizontal, MenuMetrics.inset)
            .padding(.vertical, 5)
    }
}
