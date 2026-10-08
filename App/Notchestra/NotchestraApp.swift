import SwiftUI

@main
struct NotchestraApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra {
            MenuBarContent(viewModel: appDelegate.viewModel)
        } label: {
            Image(systemName: "music.quarternote.3")
                .accessibilityLabel("Notchestra")
        }
    }
}
