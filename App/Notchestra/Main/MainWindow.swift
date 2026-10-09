import AppKit
import NotchestraCore
import SwiftUI

/// Main window: sidebar, run list and detail, like Mail or Xcode.
struct MainWindow: View {
    static let windowID = "main"

    @Bindable var model: MainWindowModel
    /// Off for snapshots, where the window is not a real scene.
    var managesDock = true

    @State private var columns = NavigationSplitViewVisibility.all

    var body: some View {
        NavigationSplitView(columnVisibility: $columns) {
            SidebarView(model: model)
        } content: {
            if model.sidebarSelection == .agents {
                AgentListView(model: model.agents)
            } else if model.sidebarSelection?.isSessions == true {
                SessionListView(model: model)
            } else if model.sidebarSelection == .orchestras {
                OrchestraListView(model: model)
            } else {
                RunListView(model: model)
            }
        } detail: {
            DetailColumn(model: model)
        }
        .frame(minWidth: 1020, minHeight: 640)
        .task { await model.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            Task { await model.refresh() }
            // agents.json may have been edited in a text editor meanwhile.
            if model.sidebarSelection == .agents { model.agents.reload() }
        }
        .onAppear { if managesDock { DockPolicy.windowOpened(Self.windowID) } }
        .onDisappear { if managesDock { DockPolicy.windowClosed(Self.windowID) } }
    }
}

/// Detail column: composer, selected agent, selected run, or an empty state.
struct DetailColumn: View {
    @Bindable var model: MainWindowModel

    /// The score of the selected orchestra, or the run of one of its tasks.
    @ViewBuilder
    private var orchestraDetail: some View {
        if model.showsTaskRun {
            VStack(spacing: 0) {
                HStack {
                    let back = backTitle
                    Button {
                        model.selectedRunId = nil
                    } label: {
                        Label(back, systemImage: "chevron.left")
                    }
                    .buttonStyle(.link)
                    .keyboardShortcut("[", modifiers: .command)
                    .help("\(back) (Esc ou ⌘[)")
                    // Esc goes back too, unless the terminal search is open (Esc closes it).
                    Button(back) { model.selectedRunId = nil }
                        .keyboardShortcut(model.terminal.isSearching ? nil : .cancelAction)
                        .frame(width: 0, height: 0)
                        .opacity(0)
                        .accessibilityHidden(true)
                    Spacer()
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 8)
                Divider()
                if let detail = model.selectedDetail {
                    RunDetailView(model: model, detail: detail)
                } else {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        } else if let id = model.orchestras.selectedId, let state = model.orchestras.state(of: id) {
            OrchestraDetailView(model: model, id: id, state: state)
        } else if model.orchestras.selectedId != nil {
            ProgressView()
        } else {
            ContentUnavailableView {
                Label("Nenhuma orquestra selecionada", systemImage: "music.quarternote.3")
            } description: {
                Text("Escolha uma orquestra na lista ou comece uma nova pelo compositor.")
            } actions: {
                Button("Nova orquestra") {
                    model.composer.mode = .orchestra
                    model.compose()
                }
            }
        }
    }

    /// "Voltar ao palco" or "Voltar para a partitura": where the task run was opened from.
    private var backTitle: String {
        guard let id = model.orchestras.selectedId, let state = model.orchestras.state(of: id) else { return "Voltar" }
        return model.orchestras.viewMode(of: id, state: state) == .stage ? "Voltar ao palco" : "Voltar para a partitura"
    }

    var body: some View {
        if model.isComposing {
            RunComposerView(model: model.composer, runs: model.records, usage: model.usage)
        } else if model.sidebarSelection == .orchestras {
            orchestraDetail
        } else if model.sidebarSelection == .newSession {
            NewSessionView(model: model.sessions) { id in model.sidebarSelection = .session(id) }
        } else if let session = model.selectedSession {
            SessionDetailView(model: model, session: session)
        } else if model.sidebarSelection?.isSessions == true {
            ContentUnavailableView("Sessão fechada", systemImage: "terminal")
        } else if model.sidebarSelection == .agents {
            if let agent = model.agents.selectedAgent {
                AgentDetailView(model: model.agents, agent: agent)
            } else if model.agents.loadError != nil {
                ContentUnavailableView {
                    Label("agents.json tem um problema", systemImage: "doc.badge.ellipsis")
                } description: {
                    Text("Corrija o arquivo no editor. A lista é lida de novo quando você volta para esta janela.")
                } actions: {
                    Button("Mostrar no Finder") { model.agents.showInFinder() }
                }
            } else {
                ContentUnavailableView("Nenhum agente selecionado", systemImage: "person.2", description: Text("Escolha um agente na lista."))
            }
        } else if let detail = model.selectedDetail {
            RunDetailView(model: model, detail: detail)
        } else if model.selectedRunId != nil {
            ProgressView()
        } else {
            ContentUnavailableView {
                Label("Nenhuma execução selecionada", systemImage: "sidebar.squares.left")
            } description: {
                Text("Escolha uma execução na lista ou comece uma nova.")
            } actions: {
                Button("Nova execução") { model.compose() }
            }
        }
    }
}
