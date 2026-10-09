import SwiftUI

@main
struct NotchestraApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra {
            MenuBarContent(viewModel: appDelegate.viewModel, opener: appDelegate.opener)
        } label: {
            // Always on screen: hands `openWindow` to the opener used by the island and the global shortcut.
            Image(systemName: appDelegate.viewModel.state.isActive ? "music.quarternote.3" : "music.note")
                .accessibilityLabel("Notchestra")
                .providesOpenWindow(to: appDelegate.opener)
        }

        Window("Notchestra", id: MainWindow.windowID) {
            MainWindow(model: appDelegate.mainModel)
                .providesOpenWindow(to: appDelegate.opener)
        }
        .defaultSize(width: 1280, height: 820)
        // The columns run up to the top; the traffic lights sit over the sidebar (`Janela.dc.html`).
        .windowStyle(.hiddenTitleBar)
        .commands { MainCommands(opener: appDelegate.opener) }

        Settings {
            SettingsView(shortcuts: appDelegate.shortcuts, claudeLimits: appDelegate.claudeLimits, ignoredPaths: appDelegate.ignoredPaths)
        }
    }
}

/// Menu bar commands of the main window.
struct MainCommands: Commands {
    let opener: MainWindowOpener

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Nova execução") { opener.open(.composer) }
                .keyboardShortcut("n")
            Button("Nova sessão") { opener.openNewSession() }
                .keyboardShortcut("t", modifiers: [.command, .shift])
        }
    }
}
