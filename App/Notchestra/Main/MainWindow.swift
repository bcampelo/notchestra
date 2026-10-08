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

    var body: some View {
        if model.isComposing {
            RunComposerView(model: model.composer, runs: model.records, usage: model.usage)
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
