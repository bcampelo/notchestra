import AppKit
import SwiftUI

/// Hosts the terminal of a session. The terminal view belongs to `SessionTerminal`, so SwiftUI only
/// borrows it: the process and the screen survive when this view (or the window) goes away.
struct SessionTerminalView: NSViewRepresentable {
    let terminal: SessionTerminal
    /// Gives the keyboard to the terminal when it appears.
    var focusOnAppear = true

    func makeNSView(context: Context) -> NSView {
        let host = HostView()
        host.focusOnAppear = focusOnAppear
        attach(to: host)
        return host
    }

    func updateNSView(_ host: NSView, context: Context) {
        if terminal.container.superview !== host { attach(to: host) }
        terminal.setBackground(TerminalStyle.background(for: context.environment.colorScheme))
    }

    static func dismantleNSView(_ host: NSView, coordinator: ()) {
        for sub in host.subviews { sub.removeFromSuperview() }
    }

    private func attach(to host: NSView) {
        for sub in host.subviews where sub !== terminal.container { sub.removeFromSuperview() }
        let container = terminal.container
        container.removeFromSuperview()
        container.frame = host.bounds
        container.autoresizingMask = [.width, .height]
        host.addSubview(container)
        (host as? HostView)?.terminal = terminal
    }

    private final class HostView: NSView {
        weak var terminal: SessionTerminal?
        var focusOnAppear = true

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard focusOnAppear, window != nil else { return }
            DispatchQueue.main.async { [weak self] in self?.terminal?.focus() }
        }
    }
}
