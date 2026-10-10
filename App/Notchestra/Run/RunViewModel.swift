import Foundation
import NotchestraCore
import Observation

/// App-side state of the current run. Feeds `RunDetail` (core) and adds what only the UI cares about:
/// hover and the result timer. Every decision lives in the core (`RunState`, `RunDetail`, `IslandMode`).
@MainActor
@Observable
final class RunViewModel {
    /// The detail is mutated in place for every output line. Keeping it out of observation avoids copying
    /// the whole transcript on each change; `revision` is what views observe.
    @ObservationIgnored private var storage = RunDetail()
    private(set) var revision = 0

    /// Everything about the live run: state, full transcript, rounds and warnings.
    var detail: RunDetail {
        _ = revision
        return storage
    }

    var state: RunState { detail.state }

    /// Agent display names by id, from agents.json.
    private(set) var agentNames: [String: String] = [:]

    /// Pointer over the island. Set by `NotchController`.
    var isHovering = false {
        didSet {
            if isHovering != oldValue {
                restartResultTimerIfNeeded()
                restartOrchestraTimer()
            }
        }
    }
    private(set) var resultDismissed = false
    /// Pointer resting on the hardware notch while no run is on screen. Set by `NotchController`.
    var pointerAtNotch = false

    @ObservationIgnored private var resultTimer: Task<Void, Never>?

    /// Agents from ~/Library/Application Support/Notchestra/agents.json.
    private(set) var catalog: AgentCatalog?
    private(set) var catalogError: String?
    @ObservationIgnored private var session: RunSession?
    @ObservationIgnored let store: RunStore
    /// Called once per run, after the last update (used for the system notification).
    @ObservationIgnored var onRunEnded: ((RunState) -> Void)?
    /// Called when a run is accepted by the workflow (`runStarted`), with its id.
    @ObservationIgnored var onRunStarted: ((String) -> Void)?

    init(store: RunStore = RunStore()) {
        self.store = store
    }

    var islandMode: IslandMode {
        let runMode = IslandMode.resolve(state: state, isHovering: isHovering, resultDismissed: resultDismissed, pointerAtNotch: pointerAtNotch)
        return IslandMode.resolve(runMode: runMode, orchestra: orchestra, isHovering: isHovering,
                                  orchestraResultDismissed: orchestraResultDismissed)
    }

    // MARK: Orchestra

    /// The orchestra this app runs, for the island. Set by `AppDelegate` from `OrchestraModel`.
    private(set) var orchestra: OrchestraState?
    private(set) var orchestraResultDismissed = false
    @ObservationIgnored private var orchestraTimer: Task<Void, Never>?
    /// Island actions, set by `AppDelegate`.
    @ObservationIgnored var onApproveOrchestraPlan: (() -> Void)?
    @ObservationIgnored var onRespondOrchestra: ((ApprovalRequest, String) -> Void)?

    /// Last action of each agent of the orchestra (hover), from `OrchestraModel.stage`.
    private(set) var orchestraStage = OrchestraStage()

    func setOrchestraStage(_ stage: OrchestraStage, at date: Date = Date()) {
        orchestraStage = stage
        orchestraBaton.update(lineCount: stage.lineCount, at: date)
    }

    // MARK: Mascot

    /// Baton of the single run: one beat per output line of its agents.
    private(set) var baton = BatonMotion()
    /// Baton of the orchestra: beats when the stage receives lines (tasks and maestro).
    private(set) var orchestraBaton = BatonMotion()
    /// Lines per second of each agent of the single run, for the island meters.
    @ObservationIgnored private var lineRates: [String: LineRate] = [:]

    /// Agent of each role in the single run: from run.json, or as they start.
    func agent(for role: AgentRole) -> String? {
        if let id = roleAgents[role] { return id }
        guard let config = detail.record?.config else { return nil }
        return role == .executor ? config.executor : config.reviewer
    }

    private var roleAgents: [AgentRole: String] = [:]

    /// Pose of the mascot for what the island shows in `mode`.
    func mascotPose(for mode: IslandMode) -> MascotPose {
        MascotPose.of(island: mode, run: state, orchestra: orchestra)
    }

    func baton(for mode: IslandMode) -> BatonMotion {
        switch mode {
        case .orchestraApproval, .orchestraCompact, .orchestraExpanded, .orchestraResult: orchestraBaton
        default: baton
        }
    }

    /// Meter of an agent of the single run at `now` (silent once it has been quiet for a while).
    func meter(of agentId: String, at now: Date = Date()) -> MeterReading {
        MeterReading(rate: lineRates[agentId]?.rate(at: now) ?? 0)
    }

    func setOrchestra(_ state: OrchestraState) {
        let wasFinished = orchestra?.isFinished ?? false
        if orchestra?.orchestraId != state.orchestraId { orchestraResultDismissed = false }
        orchestra = state
        if state.isFinished && !wasFinished { restartOrchestraTimer() }
    }

    /// Opens the window on the orchestra the island shows.
    func openOrchestraInWindow() {
        guard let id = orchestra?.orchestraId else { return }
        if orchestra?.isFinished == true { dismissOrchestraResult() }
        onOpenWindow?(.orchestra(id))
    }

    func dismissOrchestraResult() {
        orchestraTimer?.cancel()
        orchestraResultDismissed = true
    }

    private func restartOrchestraTimer() {
        orchestraTimer?.cancel()
        guard let orchestra, orchestra.isFinished, !orchestraResultDismissed, !isHovering,
              !IslandMode.resultStays(orchestra: orchestra) else { return }
        orchestraTimer = Task { [weak self] in
            try? await Task.sleep(for: IslandMode.resultDuration)
            guard !Task.isCancelled else { return }
            self?.orchestraResultDismissed = true
        }
    }

    func agentName(_ id: String) -> String {
        agentNames[id] ?? id
    }

    func setAgentNames(_ names: [String: String]) {
        agentNames = names
    }

    // MARK: Agents and runs

    func reloadAgents() {
        do {
            let catalog = try AgentCatalog.load(from: AgentCatalog.defaultURL)
            self.catalog = catalog
            catalogError = nil
            setAgentNames(Dictionary(catalog.agents.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first }))
        } catch {
            catalog = nil
            catalogError = error.description
        }
    }

    /// Debug demo: agents given directly instead of read from agents.json.
    func setCatalog(_ catalog: AgentCatalog) {
        self.catalog = catalog
        catalogError = nil
        setAgentNames(Dictionary(catalog.agents.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first }))
    }

    /// Starts a review loop. Precondition errors end as `.failed` (shown by the composer, not the notch).
    func start(_ config: ReviewLoopConfig) {
        guard !state.isActive, let catalog else { return }
        begin()
        let session = RunSession(
            workflow: ReviewLoop(config: config),
            context: RunContext(
                agents: catalog, store: store, ignoredPaths: AppSettings.load().ignoredPaths,
                profiles: (try? ModelProfiles.load()) ?? .standard
            )
        )
        self.session = session
        onCancel = { session.cancel() }
        Task {
            for await update in session.start() {
                switch update {
                case .event(let event): apply(event)
                case .detail(let detail): setDetail(detail)
                case .failed(let message): fail(message)
                }
            }
            self.session = nil
            onCancel = nil
            reloadRecord()
            onRunEnded?(state)
        }
    }

    // MARK: State updates

    func begin(at date: Date = Date()) {
        resultTimer?.cancel()
        resultDismissed = false
        baton = BatonMotion()
        lineRates = [:]
        roleAgents = [:]
        mutate { $0.start(at: date) }
    }

    func apply(_ event: RunEvent, at date: Date = Date()) {
        mutate { $0.apply(event, at: date) }
        if case .agentStarted(let agentId, let role) = event { roleAgents[role] = agentId }
        if case .agentOutput(let agentId, let line, _, _) = event, !line.trimmingCharacters(in: .whitespaces).isEmpty {
            baton.record(at: date)
            lineRates[agentId, default: LineRate()].record(at: date)
        }
        switch event {
        case .runStarted(let runId, _):
            reloadRecord()
            onRunStarted?(runId)
        case .roundStarted:
            // Branch and base commit are saved right after `runStarted`.
            if storage.record?.baseCommit == nil { reloadRecord() }
        case .runFinished:
            reloadRecord()
        default:
            break
        }
        if state.isFinished { restartResultTimerIfNeeded() }
    }

    func fail(_ message: String) {
        mutate { $0.fail(message) }
        restartResultTimerIfNeeded()
    }

    func setDetail(_ detail: String?) {
        mutate { $0.setDetail(detail) }
    }

    /// Debug demo: the record is not on disk, so it is given directly.
    func setRecord(_ record: RunRecord?) {
        mutate { $0.record = record }
    }

    private func reloadRecord() {
        guard let runId = storage.state.runId, let record = try? store.record(runId: runId) else { return }
        mutate { $0.record = record }
    }

    private func mutate(_ change: (inout RunDetail) -> Void) {
        change(&storage)
        revision &+= 1
    }

    /// Set by whoever runs the workflow (the run controller, or the debug demo).
    @ObservationIgnored var onCancel: (() -> Void)?

    func cancel() {
        guard state.isActive, !state.isCancelling else { return }
        mutate { $0.requestCancel() }
        onCancel?()
    }

    func dismissResult() {
        resultTimer?.cancel()
        resultDismissed = true
    }

    /// Opens the main window on what the island shows. Set by `AppDelegate`.
    @ObservationIgnored var onOpenWindow: ((MainWindowRoute) -> Void)?

    /// Click on the island. The result is dismissed: the window now shows it.
    func openInWindow() {
        let route = MainWindowRoute.islandClick(state: state)
        if state.isFinished { dismissResult() }
        onOpenWindow?(route)
    }

    /// The result hides after `IslandMode.resultDuration`, counted again after the pointer leaves.
    private func restartResultTimerIfNeeded() {
        resultTimer?.cancel()
        // A result without approval stays until the user opens or closes it (MASTER).
        guard state.isFinished, !resultDismissed, !isHovering, !IslandMode.resultStays(run: state) else { return }
        resultTimer = Task { [weak self] in
            try? await Task.sleep(for: IslandMode.resultDuration)
            guard !Task.isCancelled else { return }
            self?.resultDismissed = true
        }
    }
}
