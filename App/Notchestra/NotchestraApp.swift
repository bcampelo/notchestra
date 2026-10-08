import SwiftUI

@main
struct NotchestraApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra {
            MenuBarContent(viewModel: appDelegate.viewModel, mainModel: appDelegate.mainModel)
        } label: {
            Image(systemName: appDelegate.viewModel.state.isActive ? "music.quarternote.3" : "music.note")
                .accessibilityLabel("Notchestra")
        }

        Window("Notchestra", id: MainWindow.windowID) {
            MainWindow(model: appDelegate.mainModel)
        }
        .defaultSize(width: 1280, height: 820)
        .commands { MainCommands(model: appDelegate.mainModel) }

        Settings {
            SettingsView()
        }
    }
}

/// Menu bar commands of the main window.
struct MainCommands: Commands {
    let model: MainWindowModel

    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Nova execução") {
                openWindow(id: MainWindow.windowID)
                NSApp.activate(ignoringOtherApps: true)
                model.compose()
            }
            .keyboardShortcut("n")
        }
    }
}
