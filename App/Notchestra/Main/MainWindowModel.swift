import Foundation
import NotchestraCore
import Observation

/// State of the main window: run history from disk, sidebar and list selection, and the detail shown.
/// The live run comes from `RunViewModel`; past runs (and runs of other processes, like the CLI) are
/// rebuilt from disk with `RunStore.detail`.
@MainActor
@Observable
final class MainWindowModel {
    enum SidebarItem: Hashable {
        case running
        case all
        case project(String)
        case agents
        case session(UUID)
        case newSession

        /// Items whose middle column is the session list.
        var isSessions: Bool {
            switch self {
            case .session, .newSession: true
            default: false
            }
        }
    }

    let run: RunViewModel
    @ObservationIgnored let store: RunStore
    /// Terminal of the detail (tab, search, scrolling). One per window.
    let terminal: TerminalController
    /// Composer of a new run (shown in the detail column while `isComposing`).
    let composer: ComposerModel
    /// Agents page (sidebar "Agentes").
    let agents: AgentsModel
    /// Interactive terminal sessions (sidebar "Sessões"). Outlive the window.
    let sessions: SessionsModel
    /// Limits of each agent (sidebar "Limites" and the composer warning). Shared with the island.
    /// Inert unless the app passes its own.
    let usage: UsageModel

    private(set) var records: [RunRecord] = []
    /// Last write to each run folder, to tell running from interrupted.
    private(set) var activity: [String: Date] = [:]
    private(set) var hasLoaded = false

    var sidebarSelection: SidebarItem? = .all {
        didSet {
            // Picking "Agentes" or a session leaves the composer; ⌘N opens it again.
            if sidebarSelection == .agents || sidebarSelection?.isSessions == true, sidebarSelection != oldValue {
                isComposing = false
            }
        }
    }
    var selectedRunId: String? {
        didSet {
            guard selectedRunId != oldValue else { return }
            isComposing = false
            selectedRound = nil
            selectedFile = nil
            terminal.selectedTab = nil
            loadSelected()
        }
    }
    /// Round picked in the timeline; nil shows the whole run.
    var selectedRound: Int?
    /// File picked in "Arquivos alterados": its diff replaces the terminal. Kept when the round changes,
    /// so the same file can be compared round by round.
    var selectedFile: String?
    /// Reads the files changed by a run. Replaced by the demo, whose projects do not exist on disk.
    @ObservationIgnored var changesProvider: @Sendable (RunRecord, Int?) async -> RunChanges.Result = { record, round in
        let inspector = GitInspector(directory: URL(fileURLWithPath: record.config.workingDirectory))
        return await RunChanges.load(record: record, round: round, inspector: inspector)
    }
    /// Reads the diff of one file (whole run or round). Replaced by the demo.
    @ObservationIgnored var diffProvider: @Sendable (RunRecord, Int?, String) async -> RunChanges.DiffResult = { record, round, path in
        let inspector = GitInspector(directory: URL(fileURLWithPath: record.config.workingDirectory))
        return await RunChanges.diff(record: record, round: round, path: path, inspector: inspector)
    }
    /// The composer (new run) replaces the detail column.
    var isComposing = false

    /// Detail of the selected run when it is not the live one.
    private(set) var pastDetail: RunDetail?
    @ObservationIgnored private var poller: Task<Void, Never>?

    /// `defaults` keeps the composer choices between launches; nil for the demo.
    init(run: RunViewModel, store: RunStore? = nil, defaults: UserDefaults? = .standard, usage: UsageModel? = nil) {
        self.run = run
        // Without the app's model (snapshots, debug checks) nothing is read: the agents there are fake.
        self.usage = usage ?? UsageModel.inert()
        self.store = store ?? run.store
        terminal = TerminalController()
        composer = ComposerModel(run: run, defaults: defaults)
        agents = AgentsModel()
        sessions = SessionsModel(defaults: defaults)
        agents.onSaved = { [weak run] _ in run?.reloadAgents() }
        sessions.catalogProvider = { [weak run] in run?.catalog }
        sessions.reloadAgents = { [weak run] in run?.reloadAgents() }
    }

    // MARK: Derived

    var groups: [RunHistory.ProjectGroup] { RunHistory.groupByProject(records) }

    var liveRunId: String? { run.state.runId }

    func status(of record: RunRecord) -> RunHistory.Status {
        if record.runId == liveRunId {
            switch run.state.phase {
            case .idle, .starting, .running: return .running
            case .finished(let outcome): return .finished(outcome)
            case .failed: return .failed
            }
        }
        return RunHistory.status(of: record, lastActivity: activity[record.runId])
    }

    /// Current round for the list: live state for the live run, `run.json` for the others.
    func rounds(of record: RunRecord) -> Int {
        record.runId == liveRunId ? max(run.state.round, record.rounds) : record.rounds
    }

    var runningRuns: [RunRecord] { records.filter { status(of: $0) == .running } }

    var listedRuns: [RunRecord] {
        switch sidebarSelection {
        case .running: runningRuns
        case .all, nil: records
        case .project(let path): records.filter { $0.config.workingDirectory == path }
        case .agents, .session, .newSession: []
        }
    }

    var listTitle: String {
        switch sidebarSelection {
        case .running: "Em andamento"
        case .all, nil: "Todas as execuções"
        case .project(let path): URL(fileURLWithPath: path).lastPathComponent
        case .agents: "Agentes"
        case .session, .newSession: "Sessões"
        }
    }

    var selectedRecord: RunRecord? {
        records.first { $0.runId == selectedRunId }
    }

    /// What the detail column shows for the selected run.
    var selectedDetail: RunDetail? {
        guard let selectedRunId else { return nil }
        if selectedRunId == liveRunId { return run.detail }
        return pastDetail
    }

    /// Status for the detail header. The record can be missing for a live run that just started.
    func status(of detail: RunDetail) -> RunHistory.Status {
        if let record = detail.record ?? selectedRecord { return status(of: record) }
        switch detail.state.phase {
        case .idle, .starting, .running: return .running
        case .finished(let outcome): return .finished(outcome)
        case .failed: return .failed
        }
    }

    /// Only the run started by this app can be cancelled from here (not one of the CLI).
    func canCancel(_ detail: RunDetail) -> Bool {
        detail.runId != nil && detail.runId == liveRunId && run.state.isActive && !run.state.isCancelling
    }

    // MARK: Actions

    func cancelLiveRun() {
        run.cancel()
    }

    /// Clicking the selected round again goes back to the whole run.
    func toggleRound(_ round: Int) {
        selectedRound = selectedRound == round ? nil : round
    }

    /// Clicking the open file again goes back to the terminal.
    func toggleFile(_ path: String) {
        selectedFile = selectedFile == path ? nil : path
    }

    /// Reads the run list from disk, off the main thread.
    func refresh() async {
        let store = store
        let (records, activity) = await Task.detached(priority: .userInitiated) {
            let records = store.list()
            let activity = Dictionary(uniqueKeysWithValues: records.filter(\.isOpen).compactMap { record in
                store.lastActivity(runId: record.runId).map { (record.runId, $0) }
            })
            return (records, activity)
        }.value
        self.records = records
        self.activity = activity
        hasLoaded = true
        if let selectedRunId, selectedRunId != liveRunId, !records.contains(where: { $0.runId == selectedRunId }) {
            self.selectedRunId = nil
        }
    }

    /// Selects a run in the list, switching the sidebar to a section that contains it (the live run
    /// goes to "Em andamento").
    func show(runId: String) {
        let isListed = listedRuns.contains { $0.runId == runId }
        if !isListed || sidebarSelection == .agents || sidebarSelection?.isSessions == true || sidebarSelection == nil {
            sidebarSelection = runId == liveRunId && run.state.isActive ? .running : .all
        }
        selectedRunId = runId
        isComposing = false
    }

    /// The window was opened from the island, the global shortcut or the menu bar.
    func open(_ route: MainWindowRoute) {
        switch route {
        case .run(let runId): show(runId: runId)
        case .composer: compose()
        case .current: break
        }
    }

    /// Selected session, when the sidebar points to one.
    var selectedSession: TerminalSession? {
        guard case .session(let id) = sidebarSelection else { return nil }
        return sessions.session(id)
    }

    /// Removes a session from the sidebar (stopping it) and selects the next one.
    func closeSession(_ id: UUID) {
        let next = sessions.close(id)
        if sidebarSelection == .session(id) {
            sidebarSelection = next.map { .session($0) } ?? .newSession
        }
    }

    /// Opens the composer in the detail column. The list selection is cleared so it does not look selected.
    func compose() {
        selectedRunId = nil
        isComposing = true
    }

    /// The live run started: go straight to its detail.
    func liveRunStarted(_ runId: String) {
        composer.runStarted()
        Task {
            await refresh()
            show(runId: runId)
        }
    }

    // MARK: Loading

    private func loadSelected() {
        poller?.cancel()
        pastDetail = nil
        guard let runId = selectedRunId, runId != liveRunId else { return }
        let store = store
        poller = Task { [weak self] in
            var lastSeen: Date?
            // Open runs of another process (the CLI) are re-read while they change.
            while !Task.isCancelled {
                let activity = store.lastActivity(runId: runId)
                if lastSeen == nil || activity != lastSeen {
                    lastSeen = activity
                    let detail = await Task.detached { try? store.detail(runId: runId) }.value
                    guard !Task.isCancelled, let self, self.selectedRunId == runId else { return }
                    self.pastDetail = detail
                    guard detail?.record?.isOpen == true else { return }
                }
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }
}
