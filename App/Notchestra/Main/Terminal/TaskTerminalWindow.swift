import AppKit
import NotchestraCore
import Observation
import SwiftUI

/// Follows the log of one orchestra task for its own window: re-reads the task's current run from
/// disk while it changes (a retry moves to the new run). One per window, so several windows keep
/// updating side by side.
@MainActor
@Observable
final class TaskTerminalModel {
    let target: TaskTerminalTarget
    /// Tab, search and scrolling of this window only.
    let controller = TerminalController()
    private(set) var runId: String?
    private(set) var detail: RunDetail?
    /// Why "Abrir no Terminal" did not open, until the next try.
    private(set) var openError: String?

    @ObservationIgnored let store: RunStore
    /// The run the task has now (live state, else the record on disk).
    @ObservationIgnored var runIdProvider: () -> String?
    @ObservationIgnored private var poller: Task<Void, Never>?

    init(target: TaskTerminalTarget, store: RunStore, runIdProvider: @escaping () -> String?) {
        self.target = target
        self.store = store
        self.runIdProvider = runIdProvider
    }

    func start() {
        poller?.cancel()
        let store = store
        poller = Task { [weak self] in
            var lastSeen: Date?
            while !Task.isCancelled {
                guard let self else { return }
                let current = self.runIdProvider()
                if current != self.runId {
                    self.runId = current
                    self.detail = nil
                    self.controller.selectedTab = nil
                    lastSeen = nil
                }
                if let runId = current {
                    let activity = store.lastActivity(runId: runId)
                    if lastSeen == nil || activity != lastSeen {
                        lastSeen = activity
                        let detail = await Task.detached { try? store.detail(runId: runId) }.value
                        guard !Task.isCancelled, self.runId == runId else { continue }
                        self.detail = detail
                    }
                }
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    func stop() {
        poller?.cancel()
        poller = nil
    }

    /// The macOS Terminal with `tail -f` of the saved log (`output.log`).
    func openInTerminal(title: String) {
        openError = nil
        guard let runId, let log = store.ensureLog(runId: runId) else {
            openError = "A tarefa ainda não tem log salvo."
            return
        }
        do {
            let script = try TailCommand.write(log: log, title: title)
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = true
            if let terminal = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal") {
                NSWorkspace.shared.open([script], withApplicationAt: terminal, configuration: configuration)
            } else {
                NSWorkspace.shared.open(script)
            }
        } catch {
            openError = "Não deu para abrir o Terminal: \(error.localizedDescription)"
        }
    }
}

/// "Abrir terminal": the live log of one task in a window of its own (executor and reviewer in tabs,
/// search, copy), read-only. The agents run without an interactive terminal; the footer says so and
/// points to Pausar and the decisions panel.
struct TaskTerminalWindow: View {
    static let windowID = "task-terminal"

    let main: MainWindowModel
    /// Brings the main window to the orchestra (Pausar, decisions).
    let onShowOrchestra: () -> Void
    @State private var model: TaskTerminalModel
    @Environment(\.colorScheme) private var scheme

    init(target: TaskTerminalTarget, main: MainWindowModel, managesDock: Bool = true, onShowOrchestra: @escaping () -> Void) {
        self.main = main
        self.onShowOrchestra = onShowOrchestra
        self.managesDock = managesDock
        let orchestras = main.orchestras
        _model = State(initialValue: TaskTerminalModel(target: target, store: main.store) { [weak orchestras] in
            guard let orchestras else { return nil }
            let record = orchestras.records.first { $0.orchestraId == target.orchestraId }
            return target.runId(state: orchestras.state(of: target.orchestraId), record: record)
        })
    }

    private let managesDock: Bool

    private var target: TaskTerminalTarget { model.target }
    private var catalog: AgentCatalog? { main.run.catalog }
    private var state: OrchestraState? { main.orchestras.state(of: target.orchestraId) }
    private var record: OrchestraRecord? { main.orchestras.records.first { $0.orchestraId == target.orchestraId } }
    private var task: ScoreTask? { state?.score?.task(id: target.taskId) ?? record?.score?.task(id: target.taskId) }
    private var title: String { target.title(task: task) }
    private var windowKey: String { "\(Self.windowID)-\(target.orchestraId)-\(target.taskId)" }

    var body: some View {
        VStack(spacing: 0) {
            header
            Group {
                if let detail = model.detail {
                    TerminalView(controller: model.controller, detail: detail, catalog: catalog, store: model.store)
                } else {
                    placeholder
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous).strokeBorder(Theme.terminalBorder, lineWidth: 1))
            .padding(.horizontal, 14)
            footer
        }
        .frame(minWidth: 520, minHeight: 360)
        .background(Theme.window)
        .navigationTitle(title)
        .onAppear {
            model.start()
            if managesDock { DockPolicy.windowOpened(windowKey) }
        }
        .onDisappear {
            model.stop()
            if managesDock { DockPolicy.windowClosed(windowKey) }
        }
    }

    // MARK: Header

    private var executor: String? { model.detail?.record?.config.executor ?? task?.executor }
    private var reviewer: String? { model.detail?.record?.config.reviewer ?? task?.reviewer }

    private func channel(_ agent: String?) -> Color {
        agent.map { Theme.channel(agentId: $0, catalog: catalog) } ?? Theme.ledOff
    }

    private func channelText(_ agent: String?) -> Color {
        agent.map { Theme.channelText(agentId: $0, catalog: catalog) } ?? Theme.textLabel
    }

    private var isActive: Bool { model.detail?.state.isActive ?? false }
    private var isReviewing: Bool { isActive && model.detail?.state.activeAgent?.role == .reviewer }

    private var header: some View {
        HStack(alignment: .center, spacing: 10) {
            if isReviewing {
                HStack(spacing: -3) {
                    LED(color: channel(executor), isOn: false)
                    LED(color: channel(reviewer))
                }
            } else {
                LED(color: channel(executor), isOn: isActive)
            }
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    SilkLabel(task?.label ?? target.taskId.uppercased(), color: channelText(executor))
                    Text(task?.title ?? "")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                }
                agents
            }
            .layoutPriority(1)
            Spacer(minLength: 8)
            pill
            Button {
                model.openInTerminal(title: title)
            } label: {
                Label("Abrir no Terminal", systemImage: "apple.terminal")
            }
            .buttonStyle(.theme(.secondary, size: .small))
            .disabled(model.runId == nil)
            .help("Abre o Terminal do macOS com tail -f do log salvo da tarefa")
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 12)
    }

    /// "Kiro · Sonnet faz · Gemini · Pro revisa", each in its channel color.
    private var agents: some View {
        var text = Text(executor.map { AgentLabel.text(agentId: $0, catalog: catalog) } ?? "sem executor")
            .foregroundStyle(channelText(executor))
            + Text(" faz").foregroundStyle(Theme.textLabel)
        if let reviewer {
            text = text + Text("  ·  ").foregroundStyle(Theme.textLabel)
                + Text(AgentLabel.text(agentId: reviewer, catalog: catalog)).foregroundStyle(channelText(reviewer))
                + Text(" revisa").foregroundStyle(Theme.textLabel)
        }
        if let state = model.detail?.state, state.round > 0 {
            text = text + Text("  ·  R\(state.round)/\(state.maxRounds)").foregroundStyle(Theme.textTertiary)
        }
        return text.font(.system(size: 12, weight: .medium)).lineLimit(1)
    }

    @ViewBuilder
    private var pill: some View {
        if let detail = model.detail {
            if isReviewing {
                StatePill(text: "Revisando", color: channelText(reviewer), glows: true)
            } else if isActive {
                StatePill(text: "Executando", color: Theme.accentText, glows: true)
            } else if let record = detail.record {
                let status = RunHistory.status(of: record, lastActivity: model.store.lastActivity(runId: record.runId))
                StatePill(text: status.title, color: status.color)
            }
        } else {
            StatePill(text: model.runId == nil ? "Ainda não rodou" : "Carregando", color: Theme.textTertiary, background: Theme.inset, dot: false)
        }
    }

    // MARK: Body and footer

    private var placeholder: some View {
        VStack(spacing: 10) {
            Image(systemName: "terminal")
                .font(.system(size: 28, weight: .light))
            Text(model.runId == nil ? "A tarefa começa quando as dependências forem mescladas." : "Lendo o log da tarefa")
                .font(.callout)
        }
        .foregroundStyle(Color.white.opacity(0.45))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.terminal(for: scheme))
    }

    private var footer: some View {
        HStack(spacing: 8) {
            Image(systemName: "lock")
                .font(.system(size: 10.5, weight: .semibold))
                .accessibilityHidden(true)
            if let error = model.openError {
                Text(error).foregroundStyle(Theme.dangerText)
            } else {
                Text("Só leitura. O agente roda sem terminal interativo; para intervir, use Pausar ou o painel de decisão da orquestra.")
            }
            Spacer(minLength: 8)
            Button("Ir para a orquestra", action: onShowOrchestra)
                .buttonStyle(.link)
                .help("Abrir a orquestra na janela principal")
        }
        .font(.system(size: 11.5))
        .foregroundStyle(Theme.textTertiary)
        .lineLimit(1)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }
}

/// "Abrir terminal" on a tile of the Palco or a card of the Partitura: the task's log in a window of
/// its own. Opening the same task again brings its window forward.
struct OpenTerminalButton: View {
    let target: TaskTerminalTarget
    var color: Color = Theme.textTertiary

    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button {
            openWindow(id: TaskTerminalWindow.windowID, value: target)
            NSApp.activate(ignoringOtherApps: true)
        } label: {
            Image(systemName: "terminal")
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 22, height: 18)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(color)
        .help("Abrir terminal: o log ao vivo desta tarefa numa janela própria")
        .accessibilityLabel("Abrir terminal de \(target.taskId.uppercased())")
    }
}

/// "Assumir" on a tile of the Palco or a card of the Partitura: stops the task's agent and opens a
/// session of it in the task's worktree.
struct TakeOverButton: View {
    let action: () -> Void
    let taskId: String
    var color: Color = Theme.textTertiary

    var body: some View {
        Button(action: action) {
            Image(systemName: "hand.raised")
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 22, height: 18)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(color)
        .help("Assumir: parar o agente e trabalhar nesta tarefa num terminal seu, no worktree dela")
        .accessibilityLabel("Assumir \(taskId.uppercased())")
    }
}
