import NotchestraCore
import SwiftUI

/// Sidebar of the main window (`Janela.dc.html`): the main button, what runs now, projects, the
/// studio (orchestras, agents), sessions, the limits card and Ajustes. Drawn by hand on the MASTER
/// `sidebar` color, with silk-screened section labels and the amber selection.
struct SidebarView: View {
    @Bindable var model: MainWindowModel

    @Environment(\.openSettings) private var openSettings

    var body: some View {
        // The footer sits below the list, not over it: the last rows of a long list stay reachable.
        VStack(spacing: 0) {
            // The limits card sits at the bottom when everything fits, and scrolls with the rest when not.
            GeometryReader { proxy in
            ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        header
                        runningSection
                        projectsSection
                        studioSection
                        sessionsSection
                        Spacer(minLength: 0)
                        if !model.usage.agents.isEmpty { limits }
                    }
                    .padding(.horizontal, 12)
                    // Below the traffic lights, which sit over the sidebar.
                    .padding(.top, 40)
                    .padding(.bottom, 12)
                    .frame(width: proxy.size.width, alignment: .leading)
                    .frame(minHeight: proxy.size.height, alignment: .top)
                    .background(Theme.sidebar)
            }
            .scrollIndicators(.never)
            .background(Theme.sidebar)
            }
            Rectangle().fill(Theme.hairline).frame(height: 1)
            footer
        }
        .background(Theme.sidebar.ignoresSafeArea())
        .onAppear { model.usage.refreshIfNeeded() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            model.usage.refreshIfNeeded()
        }
        .navigationSplitViewColumnWidth(min: 210, ideal: 240, max: 320)
    }

    // MARK: Sections

    private var header: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Notchestra")
                .font(.system(size: 15, weight: .bold))
                .tracking(-0.15)
                .foregroundStyle(Theme.textPrimary)
                .padding(.horizontal, 6)
                .accessibilityAddTraits(.isHeader)
            Button {
                model.compose()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "plus").font(.system(size: 12, weight: .bold))
                    Text("Nova execução")
                    Text("⌘N").font(.system(size: 11, design: .monospaced)).opacity(0.6)
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.theme(.ink))
            .help("Nova execução (⌘N)")
        }
    }

    @ViewBuilder
    private var runningSection: some View {
        let running = model.runningRuns
        SidebarSection("Em andamento") {
            if running.isEmpty {
                SidebarRow(title: "Nada em andamento", isSelected: model.sidebarSelection == .running, isQuiet: true) {
                    model.sidebarSelection = .running
                } icon: {
                    LED(color: Theme.accent, isOn: false, size: 7)
                }
            }
            ForEach(running, id: \.runId) { record in
                SidebarRow(
                    title: record.taskSummary,
                    count: "R\(max(1, model.rounds(of: record)))",
                    countColor: Theme.accentText,
                    isSelected: model.sidebarSelection == .running && model.selectedRunId == record.runId
                ) {
                    model.sidebarSelection = .running
                    model.selectedRunId = record.runId
                } icon: {
                    LED(color: Theme.accent, size: 7)
                }
                .help("\(record.taskSummary) · \(record.projectName)")
            }
        }
    }

    private var projectsSection: some View {
        SidebarSection("Projetos") {
            SidebarRow(title: "Todas as execuções", count: "\(model.records.count)", isSelected: model.sidebarSelection == .all) {
                model.sidebarSelection = .all
            } icon: {
                SidebarIcon("tray.full")
            }
            ForEach(model.sidebarGroups) { group in
                SidebarRow(
                    title: group.name, count: "\(group.runs.count)",
                    isSelected: model.sidebarSelection == .project(group.path)
                ) {
                    model.sidebarSelection = .project(group.path)
                } icon: {
                    SidebarIcon("folder")
                }
                .help(group.path)
            }
            if model.hasMoreProjects {
                SidebarRow(
                    title: model.showsAllProjects ? "Mostrar menos" : "Ver todos (\(model.groups.count))",
                    isSelected: false, isQuiet: true
                ) {
                    model.showsAllProjects.toggle()
                } icon: {
                    SidebarIcon(model.showsAllProjects ? "chevron.up" : "ellipsis")
                }
                .help(model.showsAllProjects
                    ? "Mostrar só os \(MainWindowModel.recentProjectLimit) projetos mais recentes"
                    : "Mostrar os outros \(model.hiddenProjectCount) projetos")
            }
        }
    }

    private var studioSection: some View {
        SidebarSection("Estúdio") {
            SidebarRow(
                title: "Orquestras",
                count: model.orchestras.runningCount > 0 ? "\(model.orchestras.runningCount)" : nil,
                countColor: Theme.accentText,
                isSelected: model.sidebarSelection == .orchestras
            ) {
                model.sidebarSelection = .orchestras
            } icon: {
                SidebarIcon("music.quarternote.3")
            }
            SidebarRow(
                title: "Agentes", count: model.run.catalog.map { "\($0.agents.count)" },
                isSelected: model.sidebarSelection == .agents
            ) {
                model.sidebarSelection = .agents
            } icon: {
                SidebarIcon("slider.vertical.3")
            }
        }
    }

    private var sessionsSection: some View {
        SidebarSection("Sessões") {
            ForEach(model.sessions.sessions) { session in
                SidebarRow(title: model.sessions.displayName(of: session), isSelected: model.sidebarSelection == .session(session.id)) {
                    model.sidebarSelection = .session(session.id)
                } icon: {
                    SessionLED(session: session, size: 7)
                }
                .help("\(session.agentName) em \(session.workingDirectory) · \(session.statusText)")
                .contextMenu { SessionMenu(model: model, session: session) }
            }
            SidebarRow(title: "Nova sessão", isSelected: model.sidebarSelection == .newSession) {
                model.sidebarSelection = .newSession
            } icon: {
                SidebarIcon("plus.rectangle.on.rectangle")
            }
        }
    }

    /// "LIMITES · AGORA": the most used window of each agent, with the limit bar of the MASTER.
    private var limits: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                SilkLabel("Limites")
                Spacer()
                Text("AGORA")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(Theme.textLabel)
            }
            ForEach(model.usage.agents) { agent in
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    UsageAgentRow(
                        agent: agent, entry: model.usage.board[agent.id],
                        isReading: model.usage.reading.contains(agent.id), now: context.date,
                        onEnable: { openSettings() }
                    )
                }
                .contextMenu {
                    Button("Atualizar limites") { model.usage.refreshAll() }
                }
                .checkAnchor("limits-\(agent.id)")
            }
        }
        .padding(12)
        .background(Theme.window, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Limites")
    }

    private var footer: some View {
        SidebarRow(title: "Ajustes", isSelected: false) {
            openSettings()
        } icon: {
            SidebarIcon("gearshape")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .help("Ajustes (⌘,)")
    }
}

/// A silk-screened label over its rows.
private struct SidebarSection<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            SilkLabel(title)
                .padding(.horizontal, 10)
                .padding(.bottom, 6)
                .accessibilityAddTraits(.isHeader)
            content
        }
    }
}

/// One row: icon or LED, title, count in SF Mono. The picked row sits on the accent at 10% (18% in
/// the light theme).
private struct SidebarRow<Icon: View>: View {
    let title: String
    var count: String?
    var countColor: Color = Theme.textLabel
    let isSelected: Bool
    /// "Ver todos", "Nada em andamento": secondary text.
    var isQuiet = false
    let action: () -> Void
    @ViewBuilder var icon: Icon

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                icon.frame(width: 16)
                Text(title)
                    .font(.system(size: 13))
                    .foregroundStyle(isSelected ? Theme.textPrimary : isQuiet ? Theme.textTertiary : Theme.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 6)
                if let count {
                    Text(count)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(countColor)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isSelected ? Theme.selection : Theme.textPrimary.opacity(isHovered ? 0.05 : 0))
            )
            // Selection and hover with `resposta`.
            .themeAnimation(.resposta, value: isSelected)
            .themeAnimation(.resposta, value: isHovered)
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(PressableStyle())
        .onHover { isHovered = $0 }
        .accessibilityLabel(count.map { "\(title), \($0)" } ?? title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Sidebar symbol in `text.tertiary`, 15 pt line weight like the canvas icons.
private struct SidebarIcon: View {
    let name: String

    init(_ name: String) {
        self.name = name
    }

    var body: some View {
        Image(systemName: name)
            .font(.system(size: 12.5))
            .foregroundStyle(Theme.textTertiary)
            .accessibilityHidden(true)
    }
}
