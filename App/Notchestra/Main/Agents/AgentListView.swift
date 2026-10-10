import NotchestraCore
import SwiftUI

/// Middle column of the agents page: every agent of agents.json with its command and status.
struct AgentListView: View {
    @Bindable var model: AgentsModel

    var body: some View {
        VStack(spacing: 0) {
        ListColumnHeader(title: "Agentes", count: model.agents.count) {
            HeaderIconButton(systemImage: "arrow.clockwise", label: "Procurar de novo", help: "Ler o agents.json e procurar os executáveis de novo (⌘R)") {
                model.reload()
                model.refreshStatus()
            }
            .keyboardShortcut("r")
        }
        .padding(.horizontal, 18)
        .padding(.top, 18)
        .padding(.bottom, 10)
        Group {
            if let error = model.loadError {
                ContentUnavailableView {
                    Label("Não foi possível ler agents.json", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(error)
                        .font(.callout)
                        .textSelection(.enabled)
                } actions: {
                    Button("Abrir no editor") { model.openInEditor() }
                    Button("Tentar de novo") { model.reload() }
                }
            } else if model.hasLoaded && model.agents.isEmpty {
                ContentUnavailableView("Nenhum agente", systemImage: "person.2", description: Text("Adicione agentes no agents.json."))
            } else {
                List(model.agents, selection: $model.selectedId) { agent in
                    AgentRow(
                        agent: agent,
                        health: model.health(of: agent.id),
                        availability: model.availability[agent.id],
                        isModified: model.isModified(agent)
                    )
                    .cascadeItem(model.agents.firstIndex { $0.id == agent.id } ?? 0)
                    .tag(agent.id)
                }
                .listStyle(.inset)
                .themeList()
                .cascadeList(id: 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Theme.list.ignoresSafeArea())
        .navigationTitle("Agentes")
        .navigationSplitViewColumnWidth(min: 280, ideal: 340, max: 480)
        .onAppear { model.reload() }
    }
}

/// One agent: name, command line and whether it was found or answered the last test.
private struct AgentRow: View {
    let agent: AgentDefinition
    let health: AgentHealth
    let availability: AgentAvailability?
    let isModified: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            AgentBadge(name: agent.name, size: 32)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(agent.name)
                        .font(.body.weight(.medium))
                        .lineLimit(1)
                    if isModified {
                        Text("Alterado")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(Theme.textTertiary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(Theme.textPrimary.opacity(0.08)))
                    }
                }
                Text(AgentDraft(agent).commandLine)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(Theme.textTertiary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Label {
                    Text(statusText)
                        .lineLimit(1)
                        .truncationMode(.middle)
                } icon: {
                    Image(systemName: health.symbol)
                        .foregroundStyle(health.color)
                }
                .font(.caption)
                .foregroundStyle(Theme.textTertiary)
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(agent.name), \(health.title)\(isModified ? ", alterado" : "")")
    }

    /// The path when found and not tested yet; otherwise the health.
    private var statusText: String {
        if health == .installed, case .installed(let path) = availability {
            return (path as NSString).abbreviatingWithTildeInPath
        }
        return health.title
    }
}
