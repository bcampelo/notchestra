import NotchestraCore
import SwiftUI

/// Small LED in the agent's channel color while the process is alive; off when it is gone
/// (docs/design/MASTER.md, "Canais").
struct SessionLED: View {
    let session: TerminalSession
    var executable: String?
    var size: CGFloat = 8

    var body: some View {
        let color = Theme.channel(AgentChannel.of(agentId: session.agentId, executable: executable))
        Circle()
            .fill(session.isAlive ? color : Theme.ledOff)
            .frame(width: size, height: size)
            .shadow(color: session.isRunning ? color.opacity(0.7) : .clear, radius: 3)
            .accessibilityLabel(session.isAlive ? "Ativa" : "Parada")
    }
}

/// One session: LED, name, folder and state with the time of the current launch.
struct SessionRow: View {
    let session: TerminalSession
    let name: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            SessionLED(session: session)
                .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1 }
            VStack(alignment: .leading, spacing: 3) {
                Text(name)
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                Text(session.projectName)
                    .font(.subheadline)
                    .foregroundStyle(Theme.textTertiary)
                    .lineLimit(1)
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text("\(session.statusText) · \(Formatters.elapsed(session.elapsed(at: context.date)))")
                        .font(.caption)
                        .foregroundStyle(Theme.textTertiary)
                        .monospacedDigit()
                        .lineLimit(1)
                }
            }
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }
}

/// Middle column for "Sessões": every open session.
struct SessionListView: View {
    @Bindable var model: MainWindowModel

    var body: some View {
        let sessions = model.sessions.sessions
        VStack(spacing: 0) {
        ListColumnHeader(title: "Sessões", count: sessions.count) {
            HeaderIconButton(systemImage: "plus", label: "Nova sessão", help: "Nova sessão (⇧⌘T)") {
                model.sidebarSelection = .newSession
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 18)
        .padding(.bottom, 10)
        Group {
            if sessions.isEmpty {
                ContentUnavailableView {
                    Label("Nenhuma sessão aberta", systemImage: "terminal")
                } description: {
                    Text("Abra o Claude, o Kiro ou outro agente num terminal dentro do Notchestra.")
                } actions: {
                    Button("Nova sessão") { model.sidebarSelection = .newSession }
                }
            } else {
                List(selection: $model.sidebarSelection) {
                    ForEach(Array(sessions.enumerated()), id: \.element.id) { index, session in
                        SessionRow(session: session, name: model.sessions.displayName(of: session))
                            .cascadeItem(index)
                            .tag(MainWindowModel.SidebarItem.session(session.id))
                            .contextMenu { SessionMenu(model: model, session: session) }
                    }
                }
                .listStyle(.inset)
                .themeList()
                .cascadeList(id: 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Theme.list.ignoresSafeArea())
        .navigationTitle("Sessões")
        .navigationSplitViewColumnWidth(min: 240, ideal: 280, max: 400)
    }
}

/// Context menu of a session (sidebar and list).
struct SessionMenu: View {
    let model: MainWindowModel
    let session: TerminalSession

    var body: some View {
        Button("Reiniciar") { model.sessions.restart(session.id) }
            .disabled(!session.canRestart)
        Button("Encerrar") { model.sessions.stop(session.id) }
            .disabled(!session.canStop)
        Divider()
        Button("Fechar sessão") { model.closeSession(session.id) }
    }
}
