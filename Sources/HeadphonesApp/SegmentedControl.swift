import AppKit
import HeadphonesCore
import SwiftUI

/// Selects one of a few options that are all visible.
///
/// Unlike a segmented `Picker`, this uses all of the width, and is always drawn
/// at the right place.
struct SegmentedControl: NSViewRepresentable {
    let label: String
    let options: [PropertyOption]
    @Binding var value: PropertyValue?

    func makeNSView(context: Context) -> NSSegmentedControl {
        let control = NSSegmentedControl()
        control.trackingMode = .selectOne
        control.segmentDistribution = .fillEqually
        // Otherwise, it sometimes draws into a larger area, and too far up.
        control.clipsToBounds = true
        control.target = context.coordinator
        control.action = #selector(Coordinator.select)
        return control
    }

    func updateNSView(_ control: NSSegmentedControl, context: Context) {
        context.coordinator.parent = self

        control.segmentCount = options.count
        for (index, option) in options.enumerated() {
            control.setLabel(option.label, forSegment: index)
            control.setToolTip(option.description, forSegment: index)
        }
        control.isEnabled = context.environment.isEnabled
        control.setAccessibilityLabel(label)
        showSelection(in: control)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSSegmentedControl, context: Context) -> CGSize? {
        let size = nsView.intrinsicContentSize
        return CGSize(width: proposal.replacingUnspecifiedDimensions(by: size).width, height: size.height)
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    private func showSelection(in control: NSSegmentedControl) {
        control.selectedSegment = options.firstIndex { $0.value == value } ?? -1
    }

    @MainActor
    final class Coordinator: NSObject {
        var parent: SegmentedControl

        init(_ parent: SegmentedControl) { self.parent = parent }

        @objc func select(_ control: NSSegmentedControl) {
            let selected = parent.options[control.selectedSegment].value

            // Only show it as selected once the value has changed, which might be
            // refused.
            parent.showSelection(in: control)
            parent.value = selected
        }
    }
}
