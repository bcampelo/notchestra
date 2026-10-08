import SwiftUI

@main
struct NotchestraApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra {
            MenuBarContent(viewModel: appDelegate.viewModel)
        } label: {
            Image(systemName: appDelegate.viewModel.state.isActive ? "music.quarternote.3" : "music.note")
                .accessibilityLabel("Notchestra")
        }

        Window("Nova execução", id: NewRunView.windowID) {
            NewRunView(viewModel: appDelegate.viewModel)
        }
        .windowResizability(.contentSize)
        .windowStyle(.titleBar)
        .defaultPosition(.center)
    }
}
