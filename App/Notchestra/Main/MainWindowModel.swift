import Foundation
import NotchestraCore
import Observation

/// State of the main window: run history from disk, sidebar and list selection, and the detail shown.
/// The live run comes from `RunViewModel`; past runs (and runs of other processes, like the CLI) are
/// rebuilt from disk with `RunStore.detail`.
@MainActor
@Observable
final class MainWindowModel {
    /// Direction of the last run swap in the detail column (`troca`).
    struct RunSwap: Equatable {
        var direction: SlideDirection = .none
        /// Into a task run from the stage and back; the run list swaps vertically.
        var isHorizontal = false
    }

    enum SidebarItem: Hashable {
        case running
        case all
        case project(String)
        case agents
        case session(UUID)
        case newSession
        /// Orchestras (Fase 4): the list in the middle column, the score in the detail.
        case orchestras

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
    /// Orchestras (sidebar "Orquestras"). Inert unless the app passes its own.
    let orchestras: OrchestraModel

    private(set) var records: [RunRecord] = []
    /// Last write to each run folder, to tell running from interrupted.
    private(set) var activity: [String: Date] = [:]
    private(set) var hasLoaded = false

    var sidebarSelection: SidebarItem? = .all {
        didSet {
            // Picking "Agentes", a session or "Orquestras" leaves the composer; ⌘N opens it again.
            if sidebarSelection == .agents || sidebarSelection?.isSessions == true || sidebarSelection == .orchestras,
               sidebarSelection != oldValue {
                isComposing = false
                if sidebarSelection == .orchestras { selectedRunId = nil }
            }
        }
    }
    var selectedRunId: String? {
        didSet {
            guard selectedRunId != oldValue else { return }
            runSwap = swap(from: oldValue, to: selectedRunId)
            isComposing = false
            selectedRound = nil
            selectedFile = nil
            terminal.selectedTab = nil
            loadSelected()
        }
    }
    /// How the detail column slides to the run just picked (`troca`): down or up the list, or into a
    /// task run from the stage and back.
    private(set) var runSwap = RunSwap()

    private func swap(from old: String?, to new: String?) -> RunSwap {
        if sidebarSelection == .orchestras {
            return RunSwap(direction: new == nil ? .backward : .forward, isHorizontal: true)
        }
        return RunSwap(direction: SlideDirection.between(old, new, in: listedRuns.map(\.runId)), isHorizontal: false)
    }

    /// Chip picked above the run list (Todas, Rodando, Aprovadas, Falhas).
    var listFilter: RunListFilter = .all
    /// Round picked in the timeline; nil shows the whole run.
    var selectedRound: Int?
    /// File picked in "Arquivos alterados": its diff replaces the terminal. Kept when the round changes,
    /// so the same file can be compared round by round.
    var selectedFile: String?
    /// Reads the files changed by a run. Replaced by the demo, whose projects do not exist on disk.
    /// Git runs in the project, not in an orchestra task's worktree (removed at the end): the round
    /// commits are on the task branch, which the project shares.
    @ObservationIgnored var changesProvider: @Sendable (RunRecord, Int?) async -> RunChanges.Result = { record, round in
        let inspector = GitInspector(directory: URL(fileURLWithPath: RunLocation(record: record).folder))
        return await RunChanges.load(record: record, round: round, inspector: inspector)
    }
    /// Reads the diff of one file (whole run or round). Replaced by the demo.
    @ObservationIgnored var diffProvider: @Sendable (RunRecord, Int?, String) async -> RunChanges.DiffResult = { record, round, path in
        let inspector = GitInspector(directory: URL(fileURLWithPath: RunLocation(record: record).folder))
        return await RunChanges.diff(record: record, round: round, path: path, inspector: inspector)
    }
    /// The composer (new run) replaces the detail column.
    var isComposing = false

    /// Detail of the selected run when it is not the live one.
    private(set) var pastDetail: RunDetail?
    @ObservationIgnored private var poller: Task<Void, Never>?

    /// `defaults` keeps the composer choices between launches; nil for the demo.
    init(
        run: RunViewModel, store: RunStore? = nil, defaults: UserDefaults? = .standard, usage: UsageModel? = nil,
        orchestras: OrchestraModel? = nil
    ) {
        self.run = run
        // Without the app's model (snapshots, debug checks) nothing is read: the agents there are fake.
        self.usage = usage ?? UsageModel.inert()
        self.orchestras = orchestras ?? OrchestraModel.inert()
        self.store = store ?? run.store
        terminal = TerminalController()
        composer = ComposerModel(run: run, defaults: defaults)
        agents = AgentsModel()
        sessions = SessionsModel(defaults: defaults)
        agents.onSaved = { [weak run] _ in run?.reloadAgents() }
        sessions.catalogProvider = { [weak run] in run?.catalog }
        sessions.reloadAgents = { [weak run] in run?.reloadAgents() }
        let orchestraModel = self.orchestras
        let usageModel = self.usage
        composer.orchestraInProgress = { orchestraModel.isRunning }
        composer.orchestraPolicy = { orchestraModel.policy() }
        composer.usageSnapshots = { usageModel.board.snapshots }
        composer.launchOrchestra = { [weak self] config, statuses in self?.startOrchestra(config, statuses: statuses) }
        composer.launchConversation = { [weak self] config, statuses in self?.startConversation(config, statuses: statuses) }
        orchestraModel.onTakenOver = { [weak self] orchestraId, taskId, agent, directory in
            self?.openTakeOver(orchestraId: orchestraId, taskId: taskId, agentId: agent, directory: directory)
        }
    }

    // MARK: Derived

    var groups: [RunHistory.ProjectGroup] { RunHistory.groupByProject(records) }

    /// Projects listed under "Recentes" before "Ver todos".
    static let recentProjectLimit = 8
    /// "Ver todos" was clicked: every project is listed.
    var showsAllProjects = false

    /// Projects in the sidebar: the most recent ones, plus the selected project when it is older.
    var sidebarGroups: [RunHistory.ProjectGroup] {
        let all = groups
        guard !showsAllProjects, all.count > Self.recentProjectLimit else { return all }
        var shown = Array(all.prefix(Self.recentProjectLimit))
        if case .project(let path) = sidebarSelection, !shown.contains(where: { $0.path == path }),
           let selected = all.first(where: { $0.path == path }) {
            shown.append(selected)
        }
        return shown
    }

    /// Projects left out by the limit (0 when all are listed).
    var hiddenProjectCount: Int { groups.count - sidebarGroups.count }

    /// More projects than the limit, so the sidebar offers "Ver todos" or "Mostrar menos".
    var hasMoreProjects: Bool { groups.count > Self.recentProjectLimit }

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

    /// Second line of a run in the list: the project and, for an orchestra task, the orchestra and the
    /// task ("notchestra-teste · Orquestra: crie 3 hellos · T2").
    func origin(of record: RunRecord) -> String {
        guard let origin = record.orchestra else { return record.projectName }
        let request = orchestras.records.first { $0.orchestraId == origin.orchestraId }?.requestSummary
        let orchestra = request.map { "Orquestra: \($0)" } ?? "Orquestra"
        return "\(record.projectName) · \(orchestra) · \(origin.taskId.uppercased())"
    }

    var listedRuns: [RunRecord] {
        let section: [RunRecord] = switch sidebarSelection {
        case .running: runningRuns
        case .all, nil: records
        case .project(let path): records.filter { $0.projectPath == path }
        case .agents, .session, .newSession, .orchestras: []
        }
        return listFilter.apply(section) { status(of: $0) }
    }

    /// Selects the run above (−1) or below (+1) the selected one in the list. False at the ends.
    @discardableResult
    func selectAdjacentRun(_ offset: Int) -> Bool {
        let runs = listedRuns
        guard !runs.isEmpty else { return false }
        guard let current = runs.firstIndex(where: { $0.runId == selectedRunId }) else {
            selectedRunId = (offset > 0 ? runs.first : runs.last)?.runId
            return true
        }
        let next = current + offset
        guard runs.indices.contains(next) else { return false }
        selectedRunId = runs[next].runId
        return true
    }

    var listTitle: String {
        switch sidebarSelection {
        case .running: "Em andamento"
        case .all, nil: "Todas as execuções"
        case .project(let path): URL(fileURLWithPath: path).lastPathComponent
        case .agents: "Agentes"
        case .session, .newSession: "Sessões"
        case .orchestras: "Orquestras"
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
        await orchestras.refresh()
        if let selectedRunId, selectedRunId != liveRunId, sidebarSelection != .orchestras,
           !records.contains(where: { $0.runId == selectedRunId }) {
            self.selectedRunId = nil
        }
    }

    /// Selects a run in the list, switching the sidebar to a section that contains it (the live run
    /// goes to "Em andamento").
    func show(runId: String) {
        let isListed = listedRuns.contains { $0.runId == runId }
        if !isListed { listFilter = .all }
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
        case .orchestra(let id): showOrchestra(id)
        case .current: break
        }
    }

    // MARK: Orchestras

    /// Shows an orchestra's score.
    func showOrchestra(_ id: String) {
        sidebarSelection = .orchestras
        selectedRunId = nil
        orchestras.selectedId = id
        isComposing = false
    }

    /// Opens the run of a task over the score (the back button returns to it).
    func openTaskRun(_ runId: String) {
        selectedRunId = runId
    }

    /// The run of a task is open over the score.
    var showsTaskRun: Bool { sidebarSelection == .orchestras && selectedRunId != nil }

    /// Starts an orchestra from the composer and goes to its score.
    func startOrchestra(_ config: OrchestraConfig, statuses: [String: AgentStatus]) {
        if let error = launchOrchestra(config, statuses: statuses) {
            composer.orchestraFailed(error)
            return
        }
        composer.orchestraStarted()
        sidebarSelection = .orchestras
        isComposing = false
    }

    /// routing.json and models.json, or why they cannot be used.
    private func orchestraSettings() -> Result<(RoutingPolicy, ModelProfiles), OrchestraModel.PolicyError> {
        switch (orchestras.policy(), orchestras.profiles()) {
        case (.success(let policy), .success(let profiles)): .success((policy, profiles))
        case (.failure(let error), _), (_, .failure(let error)): .failure(error)
        }
    }

    /// Starts the orchestra; returns why it could not.
    private func launchOrchestra(_ config: OrchestraConfig, statuses: [String: AgentStatus], orchestraId: String? = nil) -> String? {
        guard let catalog = run.catalog else { return "O agents.json não foi lido." }
        guard !orchestras.isRunning else { return "Já existe uma orquestra em andamento. Espere terminar ou cancele." }
        switch orchestraSettings() {
        case .failure(let error): return error.description
        case .success(let (policy, profiles)):
            orchestras.start(config, catalog: catalog, policy: policy, profiles: profiles, statuses: statuses, orchestraId: orchestraId)
            return nil
        }
    }

    // MARK: Maestro conversation and taken over tasks

    /// "Conversar com o maestro": opens the maestro in a session in the project, with the plan panel
    /// next to it. Approving the plan there starts the orchestra.
    func startConversation(_ config: OrchestraConfig, statuses: [String: AgentStatus]) {
        guard let catalog = run.catalog, let maestroId = config.maestro,
              let agent = catalog.agents.first(where: { $0.id == maestroId })
        else {
            composer.orchestraFailed("Nenhum maestro disponível.")
            return
        }
        let settings: (RoutingPolicy, ModelProfiles)
        switch orchestraSettings() {
        case .failure(let error):
            composer.orchestraFailed(error.description)
            return
        case .success(let loaded): settings = loaded
        }
        let conversation = MaestroConversation(orchestraId: RunStore.makeRunId(), config: config, store: orchestras.store)
        let router = orchestras.makeRouter(catalog: catalog, policy: settings.0, profiles: settings.1, statuses: statuses)
        let directory = URL(fileURLWithPath: config.workingDirectory)
        let ignored = AppSettings.load().ignoredPaths
        Task {
            let context = (try? await ProjectContext.gather(directory: directory, runner: AgentRunner())) ?? ProjectContext(files: [])
            let instructions = conversation.instructions(context: context, agents: catalog.agents)
            do {
                try conversation.prepare(instructions: instructions)
            } catch {
                self.composer.orchestraFailed("Não foi possível criar a pasta do maestro: \(error.localizedDescription)")
                return
            }
            let chat = MaestroChatModel(
                conversation: conversation, maestroId: maestroId, router: router,
                guardian: ReadOnlyGuard(directory: directory, ignored: ignored)
            )
            chat.onApprove = { [weak self] config in
                guard let self else { return "A janela foi fechada." }
                if let error = self.launchOrchestra(config, statuses: statuses, orchestraId: conversation.orchestraId) { return error }
                self.showOrchestra(conversation.orchestraId)
                return nil
            }
            let id = self.sessions.openMaestro(
                agent: agent, directory: config.workingDirectory,
                start: conversation.start(agent: agent, instructions: instructions), chat: chat
            )
            self.composer.orchestraStarted()
            self.isComposing = false
            self.sidebarSelection = .session(id)
        }
    }

    /// The orchestra stopped a task for "Assumir": opens the executor in its worktree, resuming its
    /// conversation when the CLI can, with the task panel next to it.
    func openTakeOver(orchestraId: String, taskId: String, agentId: String, directory: String) {
        guard let state = orchestras.state(of: orchestraId), let task = state.score?.task(id: taskId),
              let agent = run.catalog?.agents.first(where: { $0.id == agentId })
        else { return }
        let progress = state.progress(of: taskId)
        let output = orchestras.runStore.lastExecutorOutput(runIds: progress.runIds)
        let start = TakeOverStart.make(
            agent: agent, task: task, directory: directory, verdict: progress.lastVerdict, executorOutput: output
        )
        let takeOver = TakeOverSession(
            orchestraId: orchestraId, task: task, agentId: agentId, resumes: start.resumes, lastVerdict: progress.lastVerdict
        )
        let orchestras = orchestras
        takeOver.onChoice = { choice in orchestras.handBack(taskId, choice) }
        let id = sessions.openTakeOver(agent: agent, directory: directory, start: start, takeOver: takeOver)
        isComposing = false
        sidebarSelection = .session(id)
    }

    /// "Assumir" on a tile or a card. A task already taken over goes to its session (or opens it again).
    func takeOver(_ taskId: String, of orchestraId: String) {
        if let id = sessions.takeOverSession(orchestraId: orchestraId, taskId: taskId) {
            sidebarSelection = .session(id)
            return
        }
        if let progress = orchestras.state(of: orchestraId)?.progress(of: taskId), progress.status == .takenOver,
           let directory = progress.takenOverDirectory, let agent = progress.takenOverAgent {
            openTakeOver(orchestraId: orchestraId, taskId: taskId, agentId: agent, directory: directory)
            return
        }
        orchestras.takeOver(taskId)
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

    /// Esc in the composer: back to the list and whatever it shows.
    func closeComposer() {
        isComposing = false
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
