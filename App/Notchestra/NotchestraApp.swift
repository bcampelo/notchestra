import NotchestraCore
import SwiftUI

@main
struct NotchestraApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra {
            MenuBarContent(viewModel: appDelegate.viewModel, opener: appDelegate.opener) { [appDelegate] in
                appDelegate.playOrchestraDemo()
            }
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
        .commands {
            MainCommands(opener: appDelegate.opener) { [appDelegate] in appDelegate.playOrchestraDemo() }
        }

        // "Abrir terminal" on a tile or a card: one window per task, several side by side.
        WindowGroup("Terminal da tarefa", id: TaskTerminalWindow.windowID, for: TaskTerminalTarget.self) { $target in
            if let target {
                TaskTerminalWindow(target: target, main: appDelegate.mainModel) { [opener = appDelegate.opener] in
                    opener.open(.orchestra(target.orchestraId))
                }
            }
        }
        .defaultSize(width: 860, height: 600)
        .windowToolbarStyle(.unifiedCompact)

        // First use assistant: opens by itself on a Mac without agents.json, and from Ajustes.
        Window("Configurar agentes", id: SetupWizardView.windowID) {
            SetupWizardView(model: appDelegate.setup)
                .providesOpenWindow(to: appDelegate.opener)
        }
        .windowResizability(.contentSize)
        .windowStyle(.hiddenTitleBar)

        Settings {
            SettingsView(
                shortcuts: appDelegate.shortcuts, claudeLimits: appDelegate.claudeLimits, ignoredPaths: appDelegate.ignoredPaths,
                pullRequests: appDelegate.pullRequestSettings,
                onConfigureAgents: { [opener = appDelegate.opener] in opener.openSetup() }
            )
        }
    }
}

/// Menu bar commands of the main window.
struct MainCommands: Commands {
    let opener: MainWindowOpener
    /// Plays the scripted orchestra of the demo mode.
    var onDemoOrchestra: () -> Void = {}

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Nova execução") { opener.open(.composer) }
                .keyboardShortcut("n")
            Button("Nova sessão") { opener.openNewSession() }
                .keyboardShortcut("t", modifiers: [.command, .shift])
        }
        #if DEBUG
        CommandMenu("Debug") {
            Button("Orquestra de demonstração") { onDemoOrchestra() }
                .keyboardShortcut("d", modifiers: [.command, .option, .shift])
        }
        #endif
    }
}
