import AppKit
import SwiftUI

extension View {
    /// A click on this part of the island opens the main window on the run it shows.
    ///
    /// The island is a non-activating panel that is not key when the user clicks it (another app is in
    /// front). SwiftUI buttons and tap gestures ignore that first click, so the click is caught by an
    /// AppKit view that accepts the first mouse. Only use it on parts without controls inside: the
    /// overlay would cover them (the expanded island leaves its footer with Cancelar out).
    func opensWindowOnClick(_ viewModel: RunViewModel) -> some View {
        overlay(IslandClickArea { viewModel.openInWindow() })
            .accessibilityAddTraits(.isButton)
            .accessibilityHint("Abre a execução na janela do Notchestra")
            .accessibilityAction { viewModel.openInWindow() }
    }
}

/// `ImageRenderer` (island snapshots) cannot draw AppKit views; the click overlay is left out then.
@MainActor
enum IslandRendering {
    static var isSnapshot = false
}

extension View {
    /// Same first-click handling, opening the orchestra the island shows.
    func opensOrchestraOnClick(_ viewModel: RunViewModel) -> some View {
        overlay {
            if !IslandRendering.isSnapshot { IslandClickArea { viewModel.openOrchestraInWindow() } }
        }
            .accessibilityAddTraits(.isButton)
            .accessibilityHint("Abre a orquestra na janela do Notchestra")
            .accessibilityAction { viewModel.openOrchestraInWindow() }
    }
}

private struct IslandClickArea: NSViewRepresentable {
    let action: () -> Void

    func makeNSView(context: Context) -> ClickView {
        let view = ClickView()
        view.action = action
        return view
    }

    func updateNSView(_ view: ClickView, context: Context) {
        view.action = action
    }

    final class ClickView: NSView {
        var action: (() -> Void)?
        private var isPressed = false

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func mouseDown(with event: NSEvent) {
            isPressed = true
        }

        /// Fires on release inside, like a button; dragging out cancels.
        override func mouseUp(with event: NSEvent) {
            defer { isPressed = false }
            guard isPressed, bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
            action?()
        }

        override func isAccessibilityElement() -> Bool { false }
    }
}
