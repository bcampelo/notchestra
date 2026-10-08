import SwiftUI

/// Items of the menu bar menu.
struct MenuBarContent: View {
    let viewModel: RunViewModel

    var body: some View {
        #if DEBUG
        Menu("Demonstração") {
            Button("Execução aprovada") { DemoRun.play(on: viewModel, approve: true) }
            Button("Execução reprovada") { DemoRun.play(on: viewModel, approve: false) }
        }
        Divider()
        #endif
        Button("Sair do Notchestra") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }
}
