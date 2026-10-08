import SwiftUI

/// Items of the menu bar menu.
struct MenuBarContent: View {
    var body: some View {
        Button("Sair do Notchestra") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }
}
