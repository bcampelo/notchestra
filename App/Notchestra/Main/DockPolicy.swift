import AppKit

/// Shows the app in the Dock (and the app menu) while a regular window is open; back to a menu bar
/// app when the last one closes.
@MainActor
enum DockPolicy {
    private static var openWindows = Set<String>()

    static func windowOpened(_ id: String) {
        openWindows.insert(id)
        if NSApp.activationPolicy() != .regular {
            NSApp.setActivationPolicy(.regular)
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    static func windowClosed(_ id: String) {
        openWindows.remove(id)
        guard openWindows.isEmpty else { return }
        NSApp.setActivationPolicy(.accessory)
    }
}
