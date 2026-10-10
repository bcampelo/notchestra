import Foundation
import NotchestraCore
import Observation

/// Orchestras for the window and the island: the one this app runs (live, one at a time) and the
/// past ones from `orchestras/` (also those of the CLI, re-read while they are open).
///
/// The rules live in the core (`Orchestra`, `OrchestraState`, `ScoreEditor`); this class starts the
/// orchestra, forwards decisions and keeps the states the views draw.
@MainActor
@Observable
final class OrchestraModel {
    private(set) var records: [OrchestraRecord] = []
    /// State of the orchestra this app runs. Kept after it ends, until the next one starts.
    private(set) var liveState = OrchestraState()
    private(set) var liveId: String?
    /// States of the other orchestras, read from disk when selected.
    private(set) var loaded: [String: OrchestraState] = [:]
    private(set) var hasLoaded = false
    /// The live orchestra was asked to stop and has not finished yet.
    private(set) var isCancelling = false
    /// Error of the last start or answer; cleared when the next request arrives.
    private(set) var lastError: String?
    /// Router of the live orchestra, for editing the plan (re-routing after edits).
    private(set) var router: Router?
    /// Task selected when the approval screen opens (snapshots).
    @ObservationIgnored var initialPlanSelection: String?
    /// The approval screen opens on the full editor instead of the lean summary (snapshots).
    @ObservationIgnored var initialPlanEditing = false
    /// Rows open in the lean approval when it appears (snapshots).
    @ObservationIgnored var initialPlanExpanded: Set<String> = []
    /// Tasks at the same time in the live orchestra, for the plan's estimated time.
    private var liveMaxParallel: Int?
    /// Last lines, rates and actions of the live orchestra's tasks (Palco), published at most
    /// `UpdateThrottle.maxPerSecond` times per second.
    private(set) var stage = OrchestraStage()
    /// The orchestra drawn at the top of the Palco is open; collapsed it leaves room for the tiles.
    /// Holds for every orchestra until the app quits.
    var showsPit = true
    /// Palco or Partitura picked in the header of each orchestra.
    private var viewChoices: [String: OrchestraViewChoice] = [:]
    /// "Abrir PR" of each finished orchestra: what is missing, sending, opened or the error.
    private(set) var pullRequests: [String: PullRequestStatus] = [:]

    enum PullRequestStatus: Equatable {
        case checking
        case ready(PullRequestPublisher.Readiness)
        case unavailable(PullRequestPublisher.Readiness)
        case publishing
        case opened(PullRequestInfo)
        case failed(String)
    }

    var selectedId: String? {
        didSet {
            guard selectedId != oldValue else { return }
            loadSelected()
        }
    }

    /// Opens pull requests (a fake gh in the debug checks).
    @ObservationIgnored var publisher = PullRequestPublisher()
    /// Reads the auto-open setting (replaced by the demo).
    @ObservationIgnored var settingsLoader: () -> AppSettings = { AppSettings.load() }
    @ObservationIgnored let store: OrchestraStore
    @ObservationIgnored let runStore: RunStore
    @ObservationIgnored private var approvals = ApprovalCenter()
    @ObservationIgnored private var control = OrchestraControl()
    @ObservationIgnored private var consumer: Task<Void, Never>?
    @ObservationIgnored private var poller: Task<Void, Never>?
    /// Every event goes here at once; `stage` is a copy of it, throttled.
    @ObservationIgnored private var stageStorage = OrchestraStage()
    @ObservationIgnored private var stageThrottle = UpdateThrottle()
    @ObservationIgnored private var changesPoller: Task<Void, Never>?
    /// Called when `stage` is published (the island shows the last action of each agent).
    @ObservationIgnored var onStage: ((OrchestraStage) -> Void)?
    /// Off for the demo, whose orchestras are fixed.
    @ObservationIgnored private var readsDisk = true
    /// Called for every event of the live orchestra (island, notifications).
    @ObservationIgnored var onEvent: ((OrchestraEvent, OrchestraState) -> Void)?
    /// A task of the live orchestra was taken over: open its session (orchestra id, task, agent, worktree).
    @ObservationIgnored var onTakenOver: ((String, String, String, String) -> Void)?
    /// Reads routing.json (replaced by the demo and the checks).
    @ObservationIgnored var policyLoader: () throws(ConfigError) -> RoutingPolicy = { () throws(ConfigError) in
        try RoutingPolicy.load()
    }
    /// Reads models.json (replaced by the demo and the checks).
    @ObservationIgnored var profilesLoader: () throws(ConfigError) -> ModelProfiles = { () throws(ConfigError) in
        try ModelProfiles.load()
    }

    init(store: OrchestraStore = OrchestraStore(), runStore: RunStore = RunStore()) {
        self.store = store
        self.runStore = runStore
    }

    /// Never reads the disk (snapshots and debug checks).
    static func inert() -> OrchestraModel {
        let model = OrchestraModel()
        model.readsDisk = false
        model.policyLoader = { RoutingPolicy.standard }
        model.profilesLoader = { ModelProfiles.standard }
        return model
    }

    struct PolicyError: Error, CustomStringConvertible {
        let description: String
    }

    /// routing.json, or why it cannot be used.
    func policy() -> Result<RoutingPolicy, PolicyError> {
        do throws(ConfigError) {
            return .success(try policyLoader())
        } catch {
            return .failure(PolicyError(description: error.description))
        }
    }

    /// models.json, or why it cannot be used.
    func profiles() -> Result<ModelProfiles, PolicyError> {
        do throws(ConfigError) {
            return .success(try profilesLoader())
        } catch {
            return .failure(PolicyError(description: error.description))
        }
    }

    // MARK: Derived

    var isRunning: Bool { liveId != nil && !liveState.isFinished }

    /// Tasks at the same time in the live orchestra (its config, else routing.json).
    var maxParallel: Int {
        liveMaxParallel ?? router?.policy.maxParallel ?? RoutingPolicy.standard.maxParallel
    }

    /// Relative speed of an agent in models.json, for the plan's estimated time.
    func speed(of agentId: String) -> Double? {
        guard let router, let agent = router.catalog.agents.first(where: { $0.id == agentId }) else { return nil }
        return router.profiles.profile(for: agent)?.speed
    }

    func state(of id: String) -> OrchestraState? {
        id == liveId ? liveState : loaded[id]
    }

    var selectedState: OrchestraState? { selectedId.flatMap(state(of:)) }

    func isLive(_ id: String) -> Bool { id == liveId && !liveState.isFinished }

    /// The stage of an orchestra: the live one has lines; the others only their state.
    func stage(of id: String) -> OrchestraStage {
        id == liveId ? stage : OrchestraStage()
    }

    /// Palco or Partitura for the orchestra now.
    func viewMode(of id: String, state: OrchestraState) -> OrchestraViewChoice.Mode {
        (viewChoices[id] ?? OrchestraViewChoice()).mode(for: state)
    }

    func pickView(_ mode: OrchestraViewChoice.Mode, of id: String) {
        guard let state = state(of: id) else { return }
        viewChoices[id, default: OrchestraViewChoice()].pick(mode, in: state)
    }

    var runningCount: Int {
        records.filter { record in
            isLive(record.orchestraId) || (record.isOpen && record.orchestraId != liveId && loaded[record.orchestraId]?.isFinished != true)
        }.count
    }

    // MARK: Starting

    /// The router an orchestra would use now, with the history of past orchestras (the maestro
    /// conversation routes its plan with it).
    func makeRouter(catalog: AgentCatalog, policy: RoutingPolicy, profiles: ModelProfiles, statuses: [String: AgentStatus]) -> Router {
        let history = readsDisk ? RoutingHistory.load(orchestras: store, runs: runStore) : .empty
        return Router(policy: policy, catalog: catalog, statuses: statuses, profiles: profiles, history: history)
    }

    /// Starts an orchestra. Precondition errors come back as `lastError` and nothing is listed.
    /// `orchestraId` is given by the maestro conversation, whose folder already holds the plan.
    func start(
        _ config: OrchestraConfig, catalog: AgentCatalog, policy: RoutingPolicy, profiles: ModelProfiles,
        statuses: [String: AgentStatus], orchestraId: String? = nil
    ) {
        guard !isRunning else { return }
        let id = orchestraId ?? RunStore.makeRunId()
        approvals = ApprovalCenter()
        control = OrchestraControl()
        liveId = id
        liveState = OrchestraState()
        stageStorage = OrchestraStage()
        stage = stageStorage
        // How the executors did on the tasks of past orchestras (the router demotes bad records).
        let history = readsDisk ? RoutingHistory.load(orchestras: store, runs: runStore) : .empty
        router = Router(policy: policy, catalog: catalog, statuses: statuses, profiles: profiles, history: history)
        liveMaxParallel = config.maxParallel ?? policy.maxParallel
        isCancelling = false
        lastError = nil
        let orchestra = Orchestra(
            orchestraId: id, config: config, catalog: catalog, policy: policy, statuses: statuses,
            profiles: profiles, history: history, store: runStore, approvals: approvals, control: control, orchestraStore: store,
            ignoredPaths: AppSettings.load().ignoredPaths
        )
        consumer = Task { [weak self] in
            do {
                for try await event in orchestra.run() {
                    self?.apply(event)
                }
            } catch {
                self?.failedToStart(String(describing: error))
            }
            self?.isCancelling = false
            self?.changesPoller?.cancel()
            await self?.refresh()
            self?.autoOpenPullRequest(id, catalog: catalog, profiles: profiles)
        }
        selectedId = id
        pollChanges()
    }

    private func apply(_ event: OrchestraEvent) {
        stageStorage.apply(event)
        requestStagePublish()
        // Output lines only feed the stage: the state, the island and the notifications do not change.
        if case .taskRun(_, .agentOutput) = event { return }
        liveState.apply(event)
        if case .started = event {
            Task { await refresh() }
        }
        if case .approvalRequested = event { lastError = nil }
        if case .taskTakenOver(let taskId, let agent, let directory) = event, let liveId {
            onTakenOver?(liveId, taskId, agent, directory)
        }
        onEvent?(event, liveState)
    }

    private func failedToStart(_ message: String) {
        lastError = message
        if liveState.orchestraId == nil {
            liveId = nil
            if selectedId != nil, records.first(where: { $0.orchestraId == selectedId }) == nil { selectedId = nil }
        }
    }

    // MARK: Stage

    private func requestStagePublish() {
        switch stageThrottle.request(at: Date()) {
        case .publishNow:
            publishStage()
        case .publish(let delay):
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(delay))
                self?.publishStage()
            }
        case .alreadyScheduled:
            break
        }
    }

    private func publishStage() {
        stageThrottle.published(at: Date())
        guard stage != stageStorage else { return }
        stage = stageStorage
        onStage?(stage)
    }

    /// +/− of the running tasks, read from their run branches every few seconds.
    private func pollChanges() {
        changesPoller?.cancel()
        guard readsDisk else { return }
        let runStore = runStore
        changesPoller = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(3))
                guard let self, !Task.isCancelled else { return }
                let runs = self.liveState.runningTasks.compactMap { task in
                    self.liveState.progress(of: task.id).currentRunId.map { (task.id, $0) }
                }
                for (taskId, runId) in runs {
                    let files: [ChangedFile]? = await Task.detached {
                        guard let record = try? runStore.record(runId: runId) else { return nil }
                        let inspector = GitInspector(directory: URL(fileURLWithPath: record.config.workingDirectory))
                        if case .files(let files) = await RunChanges.load(record: record, round: nil, inspector: inspector) { return files }
                        return nil
                    }.value
                    guard !Task.isCancelled else { return }
                    if let files, self.liveState.progress(of: taskId).currentRunId == runId {
                        self.stageStorage.setChanges(files, of: taskId)
                        self.requestStagePublish()
                    }
                }
            }
        }
    }

    // MARK: Actions

    func pause() {
        let control = control
        Task { await control.pause() }
    }

    func resume() {
        let control = control
        Task { await control.resume() }
    }

    func cancel() {
        guard isRunning else { return }
        isCancelling = true
        let control = control
        Task { await control.cancel() }
    }

    /// "Assumir" is offered on the task: the live orchestra lets it be taken over now.
    func canTakeOver(_ taskId: String, of id: String) -> Bool {
        isLive(id) && liveState.canTakeOver(taskId)
    }

    /// "Assumir": the orchestra stops the task's agent and answers with `.taskTakenOver`.
    func takeOver(_ taskId: String) {
        guard isRunning else { return }
        let control = control
        Task { await control.takeOver(taskId) }
    }

    /// The session of a taken over task closed with the user's choice.
    func handBack(_ taskId: String, _ choice: TaskHandBack) {
        let control = control
        Task { await control.handBack(taskId, choice) }
    }

    /// Answers an open request of the live orchestra.
    func respond(to request: ApprovalRequest, option: String, channel: String) {
        let approvals = approvals
        Task {
            do {
                try await approvals.respond(to: request.id, option: option, channel: channel, respondedBy: NSUserName())
            } catch {
                self.lastError = String(describing: error)
            }
        }
    }

    /// Approves the plan, with the user's edits when there are any.
    func approvePlan(_ score: Score?, channel: String) {
        guard let request = liveState.pendingPlanApproval else { return }
        let control = control
        let approvals = approvals
        Task {
            if let score { await control.submit(score) }
            do {
                try await approvals.respond(to: request.id, option: OrchestraApprovals.PlanOption.approve, channel: channel,
                                            respondedBy: NSUserName())
            } catch {
                self.lastError = String(describing: error)
            }
        }
    }

    // MARK: Pull request

    /// The orchestra ended with work on its integration branch: a pull request makes sense.
    func offersPullRequest(_ state: OrchestraState) -> Bool {
        guard state.isFinished, state.integrationBranch != nil else { return false }
        switch state.outcome {
        case .approved?, .completed?, .partial?, .notApproved?: break
        default: return false
        }
        return state.orderedTasks.contains { state.progress(of: $0.id).status == .merged }
    }

    /// What the "Abrir PR" button shows: the saved pull request, the last check, or nothing yet.
    func pullRequestStatus(of id: String) -> PullRequestStatus? {
        if let status = pullRequests[id] { return status }
        return records.first { $0.orchestraId == id }?.pullRequest.map { .opened($0) }
    }

    /// Checks gh and the remote once per orchestra (again with `force`, "Conferir de novo").
    func checkPullRequest(_ id: String, force: Bool = false) {
        guard readsDisk, let state = state(of: id), offersPullRequest(state) else { return }
        if !force, pullRequestStatus(of: id) != nil { return }
        pullRequests[id] = .checking
        let publisher = publisher
        let directory = URL(fileURLWithPath: state.directory)
        Task {
            let readiness = await publisher.check(repository: directory)
            guard self.pullRequests[id] == .checking else { return }
            self.pullRequests[id] = readiness.isReady ? .ready(readiness) : .unavailable(readiness)
        }
    }

    /// "Abrir PR": pushes the integration branch and opens the pull request. Nothing is sent before.
    func openPullRequest(_ id: String, catalog: AgentCatalog?) {
        guard readsDisk, pullRequests[id] != .publishing else { return }
        let profiles = (try? profilesLoader()) ?? .standard
        publish(id, catalog: catalog ?? AgentCatalog(agents: []), profiles: profiles)
    }

    private func publish(_ id: String, catalog: AgentCatalog, profiles: ModelProfiles) {
        pullRequests[id] = .publishing
        let publisher = publisher
        let store = store
        Task {
            do {
                let info = try await publisher.open(orchestraId: id, store: store, catalog: catalog, profiles: profiles)
                self.pullRequests[id] = .opened(info)
                await self.refresh()
            } catch let error as PullRequestPublisher.PublishError {
                if case .notReady(let readiness) = error {
                    self.pullRequests[id] = .unavailable(readiness)
                } else {
                    self.pullRequests[id] = .failed(error.description)
                }
            } catch {
                self.pullRequests[id] = .failed(String(describing: error))
            }
        }
    }

    /// "Abrir o PR sozinho" in Ajustes: right after the live orchestra ends, when gh is ready.
    private func autoOpenPullRequest(_ id: String, catalog: AgentCatalog, profiles: ModelProfiles) {
        guard readsDisk, settingsLoader().autoOpenPullRequest, liveId == id, offersPullRequest(liveState) else { return }
        let publisher = publisher
        let directory = URL(fileURLWithPath: liveState.directory)
        pullRequests[id] = .checking
        Task {
            let readiness = await publisher.check(repository: directory)
            if readiness.isReady {
                self.publish(id, catalog: catalog, profiles: profiles)
            } else {
                self.pullRequests[id] = .unavailable(readiness)
            }
        }
    }

    // MARK: Disk

    func refresh() async {
        guard readsDisk else { return }
        let store = store
        records = await Task.detached { store.list() }.value
        hasLoaded = true
    }

    private func loadSelected() {
        poller?.cancel()
        guard readsDisk, let id = selectedId, id != liveId else { return }
        let store = store
        poller = Task { [weak self] in
            // Orchestras of another process (the CLI) are re-read while they are open.
            while !Task.isCancelled {
                let state = await Task.detached { try? store.state(id: id) }.value
                guard !Task.isCancelled, let self, self.selectedId == id else { return }
                if let state { self.loaded[id] = state }
                if state?.isFinished != false { return }
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    #if DEBUG
    // MARK: Demo

    /// Fixed orchestras for snapshots (nothing is read or run). `live` is shown as this app's.
    func setDemo(
        records: [OrchestraRecord], states: [String: OrchestraState], live: String?, router: Router? = nil,
        stage: OrchestraStage = OrchestraStage(), pullRequests: [String: PullRequestStatus] = [:]
    ) {
        readsDisk = false
        self.pullRequests = pullRequests
        stageStorage = stage
        self.stage = stage
        self.router = router
        self.records = records
        loaded = states
        liveId = live
        liveState = live.flatMap { states[$0] } ?? OrchestraState()
        hasLoaded = true
    }
    #endif
}
