import AppKit
import NotchestraCore
import SwiftUI

/// Opens the main window from places outside SwiftUI scenes (the notch island, the global shortcut)
/// and applies a `MainWindowRoute`. SwiftUI only hands out `openWindow` inside views, so the views that
/// are always alive (the menu bar icon) and the window itself pass it here when they appear.
@MainActor
final class MainWindowOpener {
    var openWindow: OpenWindowAction?
    private let model: MainWindowModel

    init(model: MainWindowModel) {
        self.model = model
    }

    func open(_ route: MainWindowRoute = .current) {
        if openWindow == nil, mainWindow == nil {
            // At launch, before any scene handed out `openWindow`: opened when one does.
            routePending = route
        }
        if let openWindow {
            openWindow(id: MainWindow.windowID)
        } else if let window = mainWindow {
            window.makeKeyAndOrderFront(nil)
        }
        mainWindow?.deminiaturize(nil)
        NSApp.activate(ignoringOtherApps: true)
        model.open(route)
    }

    /// Opens the window on "Nova sessão".
    func openNewSession() {
        open()
        model.sidebarSelection = .newSession
    }

    var openSettings: OpenSettingsAction?

    /// Asked before any scene handed out `openWindow` (at launch): opened when one does.
    private var setupPending = false
    /// The main window was asked for before any scene handed out `openWindow` (`--demo-orchestra`).
    private var routePending: MainWindowRoute?
    /// Called when the assistant opens, to start a fresh detection.
    var onSetupOpened: (() -> Void)?

    /// Opens the first use assistant (at the first launch and from Ajustes).
    func openSetup() {
        guard let openWindow else {
            setupPending = true
            return
        }
        setupPending = false
        onSetupOpened?()
        openWindow(id: SetupWizardView.windowID)
        NSApp.activate(ignoringOtherApps: true)
    }

    func closeSetup() {
        NSApp.windows.filter { $0.identifier?.rawValue.hasPrefix(SetupWizardView.windowID) == true }.forEach { $0.close() }
    }

    /// A scene handed out `openWindow`: opens what was waiting for it.
    fileprivate func didReceiveOpenWindow() {
        if setupPending { openSetup() }
        if let route = routePending {
            routePending = nil
            open(route)
        }
    }

    /// Opens Ajustes (the window activates the app and shows it in the Dock itself).
    func showSettings() {
        openSettings?()
        NSApp.activate(ignoringOtherApps: true)
    }

    /// SwiftUI names the window of `Window(id: "main")` "main" (later "main-AppWindow-2"…). A closed
    /// window can stay in the list, so the visible one wins.
    var mainWindow: NSWindow? {
        let windows = NSApp.windows.filter { $0.identifier?.rawValue.hasPrefix(MainWindow.windowID) == true }
        return windows.first { $0.isVisible } ?? windows.first
    }
}

extension View {
    /// Gives the opener this scene's `openWindow`.
    func providesOpenWindow(to opener: MainWindowOpener) -> some View {
        modifier(OpenWindowProvider(opener: opener))
    }
}

private struct OpenWindowProvider: ViewModifier {
    let opener: MainWindowOpener
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    func body(content: Content) -> some View {
        content.onAppear {
            opener.openWindow = openWindow
            opener.openSettings = openSettings
            opener.didReceiveOpenWindow()
        }
    }
}
