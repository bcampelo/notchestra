import AppKit
import SwiftUI

/// The terminal text: a read-only `NSTextView` (selectable, VoiceOver readable) whose content is
/// managed by `TerminalController`, so thousands of lines are appended without re-rendering.
struct TerminalTextView: NSViewRepresentable {
    let controller: TerminalController
    /// Background of the window's theme (the content itself is always drawn dark).
    var background: NSColor = TerminalStyle.background

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSTextView.scrollableTextView()
        scrollView.drawsBackground = true
        scrollView.backgroundColor = background
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.scrollerKnobStyle = .light
        scrollView.borderType = .noBorder

        if let textView = scrollView.documentView as? NSTextView {
            textView.isEditable = false
            textView.isSelectable = true
            textView.isRichText = true
            textView.allowsUndo = false
            textView.drawsBackground = true
            textView.backgroundColor = background
            textView.textColor = TerminalStyle.text
            textView.font = TerminalStyle.font
            textView.textContainerInset = NSSize(width: 14, height: 12)
            textView.isAutomaticLinkDetectionEnabled = false
            textView.selectedTextAttributes = [.backgroundColor: TerminalStyle.selection]
            textView.layoutManager?.allowsNonContiguousLayout = true
            textView.setAccessibilityLabel("Saída do agente")
            controller.attach(textView)
        }

        scrollView.contentView.postsBoundsChangedNotifications = true
        context.coordinator.observe(scrollView.contentView, controller: controller)
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard scrollView.backgroundColor != background else { return }
        scrollView.backgroundColor = background
        (scrollView.documentView as? NSTextView)?.backgroundColor = background
    }

    static func dismantleNSView(_ scrollView: NSScrollView, coordinator: Coordinator) {
        coordinator.stop()
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    @MainActor
    final class Coordinator {
        private var observers: [NSObjectProtocol] = []

        /// Scrolls (clip view bounds) and growth of the text (document frame, after layout).
        func observe(_ clipView: NSClipView, controller: TerminalController) {
            let center = NotificationCenter.default
            observers.append(center.addObserver(
                forName: NSView.boundsDidChangeNotification, object: clipView, queue: .main
            ) { [weak controller] _ in
                MainActor.assumeIsolated { controller?.boundsChanged() }
            })
            if let document = clipView.documentView {
                document.postsFrameChangedNotifications = true
                observers.append(center.addObserver(
                    forName: NSView.frameDidChangeNotification, object: document, queue: .main
                ) { [weak controller] _ in
                    MainActor.assumeIsolated { controller?.documentResized() }
                })
            }
        }

        func stop() {
            for observer in observers { NotificationCenter.default.removeObserver(observer) }
            observers = []
        }
    }
}
