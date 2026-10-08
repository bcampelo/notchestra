import NotchestraCore
import SwiftUI

/// Sidebar: new run, running, recent runs by project, agents and settings.
struct SidebarView: View {
    @Bindable var model: MainWindowModel

    @Environment(\.openSettings) private var openSettings

    var body: some View {
        List(selection: $model.sidebarSelection) {
            Section {
                Label("Em andamento", systemImage: "play.circle")
                    .badge(model.runningRuns.count)
                    .tag(MainWindowModel.SidebarItem.running)
            }

            Section("Recentes") {
                Label("Todas as execuções", systemImage: "clock")
                    .tag(MainWindowModel.SidebarItem.all)
                ForEach(model.groups) { group in
                    Label(group.name, systemImage: "folder")
                        .badge(group.runs.count)
                        .help(group.path)
                        .tag(MainWindowModel.SidebarItem.project(group.path))
                }
            }

            Section {
                Label("Agentes", systemImage: "person.2")
                    .tag(MainWindowModel.SidebarItem.agents)
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .top, spacing: 0) {
            Button {
                model.compose()
            } label: {
                Label("Nova execução", systemImage: "square.and.pencil")
                    .frame(maxWidth: .infinity)
            }
            .controlSize(.large)
            .buttonStyle(.borderedProminent)
            .help("Nova execução (⌘N)")
            .padding(.horizontal, 12)
            .padding(.top, 8)
            .padding(.bottom, 10)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Button {
                openSettings()
            } label: {
                Label("Ajustes", systemImage: "gearshape")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .help("Ajustes (⌘,)")
        }
        .navigationSplitViewColumnWidth(min: 200, ideal: 230, max: 320)
    }
}
