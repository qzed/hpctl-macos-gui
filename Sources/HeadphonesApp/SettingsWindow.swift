import AppKit
import SwiftUI

/// State of the settings window.
@MainActor
final class SettingsWindow: ObservableObject {
    enum Tab: Hashable {
        case general
        /// With the ID of the headphones.
        case device(String)
    }

    /// Has to be stored, as another tab may be selected otherwise when adding one.
    @Published var tab = Tab.general

    /// Whether the window can be seen, also if it is behind other ones. It is kept
    /// after closing it, but tabs added until it is opened again would not have a
    /// name and icon.
    @Published var isVisible = true
}

/// Tells about the window it is in.
struct WindowObserver: NSViewRepresentable {
    let visibilityChanged: (Bool) -> Void
    let becameKey: () -> Void

    func makeNSView(context: Context) -> ObserverView { ObserverView(self) }
    func updateNSView(_ view: ObserverView, context: Context) { view.observer = self }

    final class ObserverView: NSView {
        var observer: WindowObserver
        private var visibility: NSKeyValueObservation?
        private var isWindowVisible: Bool?

        init(_ observer: WindowObserver) {
            self.observer = observer
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { fatalError() }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()

            NotificationCenter.default.removeObserver(self)
            // There is no notification for this: windows do not become the key one
            // if the app stays in the background.
            visibility = window?.observe(\.isVisible) { [weak self] _, _ in
                // Once it is done with opening or closing.
                Task { @MainActor in self?.checkVisibility() }
            }
            if let window {
                NotificationCenter.default.addObserver(
                    self, selector: #selector(becameKey), name: NSWindow.didBecomeKeyNotification, object: window)
            }
        }

        private func checkVisibility() {
            guard let window, window.isVisible != isWindowVisible else { return }
            isWindowVisible = window.isVisible
            observer.visibilityChanged(window.isVisible)
        }

        @objc private func becameKey() {
            observer.becameKey()
        }
    }
}
