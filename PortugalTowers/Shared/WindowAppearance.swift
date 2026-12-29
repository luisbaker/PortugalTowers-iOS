import SwiftUI
import UIKit

/// Aplica o tema à janela desta cena para incluir as folhas já abertas e as barras do iOS.
struct WindowAppearance: UIViewRepresentable {
    let colorScheme: ColorScheme?

    func makeUIView(context: Context) -> WindowObserver {
        let view = WindowObserver()
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: WindowObserver, context: Context) {
        view.style = UIUserInterfaceStyle(colorScheme)
    }

    final class WindowObserver: UIView {
        var style: UIUserInterfaceStyle = .unspecified {
            didSet { applyStyle() }
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            applyStyle()
        }

        private func applyStyle() {
            guard let window, window.overrideUserInterfaceStyle != style else { return }
            window.overrideUserInterfaceStyle = style
        }
    }
}
