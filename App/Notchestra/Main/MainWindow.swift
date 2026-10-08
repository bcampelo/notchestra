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
