import SwiftUI

/// Dimensions of the menus of macOS.
enum MenuMetrics {
    static let width: CGFloat = 340
    /// Between the border of the menu and highlighted items, so that their
    /// titles are aligned with the content.
    static let margin: CGFloat = 4
    /// Between the border of the menu and its content.
    static let inset: CGFloat = 16
}

/// An item that is highlighted while the mouse is over it.
struct MenuItem: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.accessoryBar)
        .padding(.horizontal, MenuMetrics.margin)
    }
}

struct MenuDivider: View {
    var body: some View {
        Divider()
            .padding(.horizontal, MenuMetrics.inset)
            .padding(.vertical, 5)
    }
}
