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
                ContentUnavailableView("Agentes", systemImage: "person.2", description: Text("Lista de agentes do agents.json."))
                    .navigationTitle("Agentes")
                    .navigationSplitViewColumnWidth(min: 280, ideal: 340, max: 480)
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
        }
        .onAppear { if managesDock { DockPolicy.windowOpened(Self.windowID) } }
        .onDisappear { if managesDock { DockPolicy.windowClosed(Self.windowID) } }
    }
}

/// Detail column: composer, selected run, or an empty state.
struct DetailColumn: View {
    @Bindable var model: MainWindowModel

    var body: some View {
        if model.isComposing {
            ScrollView {
                NewRunView(viewModel: model.run)
                    .padding(32)
            }
            .navigationTitle("Nova execução")
        } else if let detail = model.selectedDetail {
            RunDetailPlaceholder(detail: detail, record: detail.record ?? model.selectedRecord)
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

/// Temporary detail until the full screen exists: task and status.
struct RunDetailPlaceholder: View {
    let detail: RunDetail
    let record: RunRecord?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(record?.taskSummary ?? "Execução")
                .font(.title2.weight(.semibold))
            if let record {
                Text((record.config.workingDirectory as NSString).abbreviatingWithTildeInPath)
                    .foregroundStyle(.secondary)
            }
            Text("Rodada \(detail.state.round) de \(detail.state.maxRounds)")
                .foregroundStyle(.secondary)
            Spacer()
        }
        .padding(28)
        .frame(maxWidth: .infinity, alignment: .leading)
        .navigationTitle(record?.projectName ?? "Execução")
    }
}
