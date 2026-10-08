import NotchestraCore
import SwiftUI

/// Items of the menu bar menu.
struct MenuBarContent: View {
    let viewModel: RunViewModel
    let mainModel: MainWindowModel

    @Environment(\.openWindow) private var openWindow

    var body: some View {
        if viewModel.state.isActive {
            Text(statusLine)
            Button("Cancelar execução") { viewModel.cancel() }
                .disabled(viewModel.state.isCancelling)
            Divider()
        }

        Button("Abrir Notchestra") {
            openWindow(id: MainWindow.windowID)
            NSApp.activate(ignoringOtherApps: true)
        }
        .keyboardShortcut("0")

        Button("Nova execução…") {
            openWindow(id: MainWindow.windowID)
            NSApp.activate(ignoringOtherApps: true)
            mainModel.compose()
        }
        .keyboardShortcut("n")
        .disabled(viewModel.state.isActive)

        Divider()
        Button("Mostrar agents.json no Finder") {
            NSWorkspace.shared.activateFileViewerSelecting([AgentCatalog.defaultURL])
        }
        Button("Abrir pasta de execuções") {
            try? FileManager.default.createDirectory(at: NotchestraPaths.runs, withIntermediateDirectories: true)
            NSWorkspace.shared.open(NotchestraPaths.runs)
        }

        #if DEBUG
        Divider()
        Menu("Demonstração") {
            Button("Execução aprovada") { DemoRun.play(on: viewModel, approve: true) }
            Button("Execução reprovada") { DemoRun.play(on: viewModel, approve: false) }
        }
        .disabled(viewModel.state.isActive)
        #endif

        Divider()
        Button("Sair do Notchestra") {
            viewModel.cancel()
            NSApp.terminate(nil)
        }
        .keyboardShortcut("q")
    }

    private var statusLine: String {
        let state = viewModel.state
        guard let agent = state.activeAgent else { return state.roundLabel }
        return "\(state.roundLabel) · \(viewModel.agentName(agent.id)) \(agent.role.workingLabel.lowercased())"
    }
}
