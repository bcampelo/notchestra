import AppKit
import NotchestraCore
import SwiftUI

/// Main window: sidebar, run list and detail, like Mail or Xcode.
struct MainWindow: View {
    static let windowID = "main"

    @Bindable var model: MainWindowModel
    /// Off for snapshots, where the window is not a real scene.
    var managesDock = true

    var body: some View {
        // Three fixed columns drawn by the app (`Janela.dc.html`), not a NavigationSplitView: the system
        // sidebar is a glass panel and the toolbar a glass strip, which the MASTER surfaces replace.
        HStack(spacing: 0) {
            SidebarView(model: model)
                .frame(width: 240)
            // The composer takes the list's room too (`Compositor.dc.html`).
            if !model.isComposing {
            ColumnDivider()
            Group {
                if model.sidebarSelection == .agents {
                    AgentListView(model: model.agents)
                } else if model.sidebarSelection?.isSessions == true {
                    SessionListView(model: model)
                } else if model.sidebarSelection == .orchestras {
                    OrchestraListView(model: model)
                } else {
                    RunListView(model: model)
                }
            }
            .frame(width: 360)
            }
            ColumnDivider()
            DetailColumn(model: model)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.window.ignoresSafeArea())
        }
        .frame(minWidth: 1020, minHeight: 640)
        .flatScrollEdges()
        .background(Theme.window.ignoresSafeArea())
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

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// What the `troca` follows: the run on screen, or the stage and a task run over it.
    private var swapKey: String? {
        if model.sidebarSelection == .orchestras {
            return model.showsTaskRun ? "task:\(model.selectedRunId ?? "")" : "orchestra"
        }
        return model.selectedDetail.map { $0.runId ?? "live" }
    }

    private var swapTransition: AnyTransition { .themeSwap(model.runSwap, reduceMotion: reduceMotion) }

    /// The score of the selected orchestra, or the run of one of its tasks.
    private var orchestraDetail: some View {
        ZStack {
            orchestraContent
                .id(swapKey)
                .transition(swapTransition)
        }
    }

    @ViewBuilder
    private var orchestraContent: some View {
        if model.showsTaskRun {
            VStack(spacing: 0) {
                HStack {
                    let back = backTitle
                    Button {
                        model.selectedRunId = nil
                    } label: {
                        Label(back, systemImage: "chevron.left")
                    }
                    .buttonStyle(.theme(.secondary, size: .small))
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
                .padding(.horizontal, 28)
                .padding(.top, 14)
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
                MascotLabel("Nenhuma orquestra selecionada")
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
        content
            // Picking another run slides it in the direction of the navigation (`troca`); the
            // composer grows from the "Nova execução" button at the top of the sidebar (`entrada`).
            .animation(.theme(.troca, reduceMotion: reduceMotion), value: swapKey)
            .animation(.theme(.entrada, reduceMotion: reduceMotion), value: model.isComposing)
    }

    @ViewBuilder
    private var content: some View {
        if model.isComposing {
            RunComposerView(model: model.composer, runs: model.records, usage: model.usage) {
                model.closeComposer()
            }
            .transition(.themeEntrance(from: .topLeading, reduceMotion: reduceMotion))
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
        } else if model.selectedRunId != nil {
            ZStack {
                Group {
                    if let detail = model.selectedDetail {
                        RunDetailView(model: model, detail: detail)
                    } else {
                        ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
                .id(swapKey)
                .transition(swapTransition)
            }
        } else {
            ContentUnavailableView {
                MascotLabel("Nenhuma execução selecionada")
            } description: {
                Text("Escolha uma execução na lista ou comece uma nova.")
            } actions: {
                Button("Nova execução") { model.compose() }
            }
        }
    }
}

/// 1 pt hairline between the columns, up to the top of the window.
private struct ColumnDivider: View {
    var body: some View {
        Rectangle().fill(Theme.hairline).frame(width: 1).ignoresSafeArea()
    }
}
