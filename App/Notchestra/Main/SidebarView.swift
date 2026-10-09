import NotchestraCore
import SwiftUI

/// Sidebar: new run, running, recent runs by project, sessions, agents, limits and settings.
struct SidebarView: View {
    @Bindable var model: MainWindowModel

    @Environment(\.openSettings) private var openSettings

    var body: some View {
        // The footer sits below the list, not over it: with `safeAreaInset` the last rows of a long
        // list ended up under "Ajustes".
        VStack(spacing: 0) {
            list
            Rectangle()
                .fill(Color(nsColor: .separatorColor))
                .frame(height: 1)
                .padding(.horizontal, 12)
            footer
        }
        .navigationSplitViewColumnWidth(min: 200, ideal: 230, max: 320)
    }

    private var list: some View {
        List(selection: $model.sidebarSelection) {
            Section {
                Label("Em andamento", systemImage: "play.circle")
                    .badge(model.runningRuns.count)
                    .tag(MainWindowModel.SidebarItem.running)
            }

            Section("Recentes") {
                Label("Todas as execuções", systemImage: "clock")
                    .tag(MainWindowModel.SidebarItem.all)
                ForEach(model.sidebarGroups) { group in
                    Label(group.name, systemImage: "folder")
                        .badge(group.runs.count)
                        .help(group.path)
                        .tag(MainWindowModel.SidebarItem.project(group.path))
                }
                if model.hasMoreProjects {
                    Button {
                        model.showsAllProjects.toggle()
                    } label: {
                        Label(
                            model.showsAllProjects ? "Mostrar menos" : "Ver todos (\(model.groups.count))",
                            systemImage: model.showsAllProjects ? "chevron.up" : "ellipsis"
                        )
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help(model.showsAllProjects
                        ? "Mostrar só os \(MainWindowModel.recentProjectLimit) projetos mais recentes"
                        : "Mostrar os outros \(model.hiddenProjectCount) projetos")
                }
            }

            Section {
                Label("Orquestras", systemImage: "music.quarternote.3")
                    .badge(model.orchestras.runningCount)
                    .tag(MainWindowModel.SidebarItem.orchestras)
            }

            Section("Sessões") {
                ForEach(model.sessions.sessions) { session in
                    Label {
                        Text(model.sessions.displayName(of: session))
                            .lineLimit(1)
                    } icon: {
                        SessionLED(session: session)
                    }
                    .help("\(session.agentName) em \(session.workingDirectory) · \(session.statusText)")
                    .tag(MainWindowModel.SidebarItem.session(session.id))
                    .contextMenu { SessionMenu(model: model, session: session) }
                }
                Label("Nova sessão", systemImage: "plus.rectangle.on.rectangle")
                    .tag(MainWindowModel.SidebarItem.newSession)
            }

            Section {
                Label("Agentes", systemImage: "person.2")
                    .tag(MainWindowModel.SidebarItem.agents)
            }

            if !model.usage.agents.isEmpty {
                Section("Limites") {
                    ForEach(model.usage.agents) { agent in
                        TimelineView(.periodic(from: .now, by: 30)) { context in
                            UsageAgentRow(
                                agent: agent, entry: model.usage.board[agent.id],
                                isReading: model.usage.reading.contains(agent.id), now: context.date,
                                onEnable: { openSettings() }
                            )
                        }
                        .padding(.vertical, 3)
                        .contextMenu {
                            Button("Atualizar limites") { model.usage.refreshAll() }
                        }
                        .checkAnchor("limits-\(agent.id)")
                    }
                }
            }
        }
        .onAppear { model.usage.refreshIfNeeded() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            model.usage.refreshIfNeeded()
        }
        .listStyle(.sidebar)
        .labelStyle(SidebarLabelStyle())
        .safeAreaInset(edge: .top, spacing: 0) {
            Button {
                model.compose()
            } label: {
                Label("Nova execução", systemImage: "plus")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(ProminentSidebarButtonStyle())
            .help("Nova execução (⌘N)")
            .padding(.horizontal, 12)
            .padding(.top, 8)
            .padding(.bottom, 10)
        }
    }

    private var footer: some View {
        Button {
            openSettings()
        } label: {
            Label("Ajustes", systemImage: "gearshape")
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .labelStyle(SidebarLabelStyle())
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .help("Ajustes (⌘,)")
    }
}


/// Sidebar icons in a solid secondary color. The default vibrant tint is too faint over the sidebar
/// material (and disappears in the snapshots).
private struct SidebarLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        Label {
            configuration.title
        } icon: {
            configuration.icon
                .foregroundStyle(Color(nsColor: .secondaryLabelColor))
        }
    }
}

/// Filled accent button for the main action of a screen (sidebar, composer). Drawn by hand: on macOS 26
/// the system prominent style turns into glass and loses the accent fill.
struct ProminentSidebarButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(isEnabled ? AnyShapeStyle(Color.white) : AnyShapeStyle(.tertiary))
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isEnabled ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(Color.primary.opacity(0.08)))
                    .brightness(configuration.isPressed ? -0.08 : 0)
            )
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}
