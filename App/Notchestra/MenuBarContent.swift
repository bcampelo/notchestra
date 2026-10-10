import NotchestraCore
import SwiftUI

/// Items of the menu bar menu.
struct MenuBarContent: View {
    let viewModel: RunViewModel
    let opener: MainWindowOpener
    /// Plays the scripted orchestra of the demo mode (menu Debug).
    var onDemoOrchestra: () -> Void = {}

    var body: some View {
        if viewModel.state.isActive {
            Text(statusLine)
            Button("Ver execução") { opener.open(.islandClick(state: viewModel.state)) }
            Button("Cancelar execução") { viewModel.cancel() }
                .disabled(viewModel.state.isCancelling)
            Divider()
        }

        Button("Abrir Notchestra") { opener.open() }
            .keyboardShortcut("0")

        Button("Nova execução…") { opener.open(.composer) }
            .keyboardShortcut("n")
            .disabled(viewModel.state.isActive)

        Divider()
        SettingsLink {
            Text("Ajustes…")
        }
        .keyboardShortcut(",")
        Button("Mostrar agents.json no Finder") {
            NSWorkspace.shared.activateFileViewerSelecting([AgentCatalog.defaultURL])
        }
        Button("Abrir pasta de execuções") {
            try? FileManager.default.createDirectory(at: NotchestraPaths.runs, withIntermediateDirectories: true)
            NSWorkspace.shared.open(NotchestraPaths.runs)
        }

        #if DEBUG
        Divider()
        Menu("Debug") {
            Button("Execução aprovada") { DemoRun.play(on: viewModel, approve: true) }
                .disabled(viewModel.state.isActive)
            Button("Execução reprovada") { DemoRun.play(on: viewModel, approve: false) }
                .disabled(viewModel.state.isActive)
            Divider()
            Button("Orquestra de demonstração") { onDemoOrchestra() }
        }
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
