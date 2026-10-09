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

    var selectedId: String? {
        didSet {
            guard selectedId != oldValue else { return }
            loadSelected()
        }
    }

    @ObservationIgnored let store: OrchestraStore
    @ObservationIgnored let runStore: RunStore
    @ObservationIgnored private var approvals = ApprovalCenter()
    @ObservationIgnored private var control = OrchestraControl()
    @ObservationIgnored private var consumer: Task<Void, Never>?
    @ObservationIgnored private var poller: Task<Void, Never>?
    /// Off for the demo, whose orchestras are fixed.
    @ObservationIgnored private var readsDisk = true
    /// Called for every event of the live orchestra (island, notifications).
    @ObservationIgnored var onEvent: ((OrchestraEvent, OrchestraState) -> Void)?
    /// Reads routing.json (replaced by the demo and the checks).
    @ObservationIgnored var policyLoader: () throws(ConfigError) -> RoutingPolicy = { () throws(ConfigError) in
        try RoutingPolicy.load()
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

    // MARK: Derived

    var isRunning: Bool { liveId != nil && !liveState.isFinished }

    func state(of id: String) -> OrchestraState? {
        id == liveId ? liveState : loaded[id]
    }

    var selectedState: OrchestraState? { selectedId.flatMap(state(of:)) }

    func isLive(_ id: String) -> Bool { id == liveId && !liveState.isFinished }


    var runningCount: Int {
        records.filter { record in
            isLive(record.orchestraId) || (record.isOpen && record.orchestraId != liveId && loaded[record.orchestraId]?.isFinished != true)
        }.count
    }

    // MARK: Starting

    /// Starts an orchestra. Precondition errors come back as `lastError` and nothing is listed.
    func start(_ config: OrchestraConfig, catalog: AgentCatalog, policy: RoutingPolicy, statuses: [String: AgentStatus]) {
        guard !isRunning else { return }
        let id = RunStore.makeRunId()
        approvals = ApprovalCenter()
        control = OrchestraControl()
        liveId = id
        liveState = OrchestraState()
        router = Router(policy: policy, catalog: catalog, statuses: statuses)
        isCancelling = false
        lastError = nil
        let orchestra = Orchestra(
            orchestraId: id, config: config, catalog: catalog, policy: policy, statuses: statuses,
            store: runStore, approvals: approvals, control: control, orchestraStore: store,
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
            await self?.refresh()
        }
        selectedId = id
    }

    private func apply(_ event: OrchestraEvent) {
        liveState.apply(event)
        if case .started = event {
            Task { await refresh() }
        }
        if case .approvalRequested = event { lastError = nil }
        onEvent?(event, liveState)
    }

    private func failedToStart(_ message: String) {
        lastError = message
        if liveState.orchestraId == nil {
            liveId = nil
            if selectedId != nil, records.first(where: { $0.orchestraId == selectedId }) == nil { selectedId = nil }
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
    func setDemo(records: [OrchestraRecord], states: [String: OrchestraState], live: String?, router: Router? = nil) {
        readsDisk = false
        self.router = router
        self.records = records
        loaded = states
        liveId = live
        liveState = live.flatMap { states[$0] } ?? OrchestraState()
        hasLoaded = true
    }
    #endif
}
