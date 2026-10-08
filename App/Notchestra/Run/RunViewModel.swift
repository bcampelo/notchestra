import Foundation
import NotchestraCore
import Observation

/// App-side state of the current run. Feeds `RunState` (core) and adds what only the UI cares about:
/// hover and the result timer. Every decision lives in the core (`RunState`, `IslandMode`).
@MainActor
@Observable
final class RunViewModel {
    private(set) var state = RunState()
    /// Agent display names by id, from agents.json.
    private(set) var agentNames: [String: String] = [:]

    /// Pointer over the island. Set by `NotchController`.
    var isHovering = false {
        didSet { if isHovering != oldValue { restartResultTimerIfNeeded() } }
    }
    private(set) var resultDismissed = false

    @ObservationIgnored private var resultTimer: Task<Void, Never>?

    /// Agents from ~/Library/Application Support/Notchestra/agents.json.
    private(set) var catalog: AgentCatalog?
    private(set) var catalogError: String?
    @ObservationIgnored private var session: RunSession?
    /// Called once per run, after the last update (used for the system notification).
    @ObservationIgnored var onRunEnded: ((RunState) -> Void)?

    var islandMode: IslandMode {
        IslandMode.resolve(state: state, isHovering: isHovering, resultDismissed: resultDismissed)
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

    /// Starts a review loop. Precondition errors end as `.failed` (shown by the form, not the notch).
    func start(_ config: ReviewLoopConfig) {
        guard !state.isActive, let catalog else { return }
        begin()
        let session = RunSession(workflow: ReviewLoop(config: config), context: RunContext(agents: catalog))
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
            onRunEnded?(state)
        }
    }

    // MARK: State updates

    func begin() {
        resultTimer?.cancel()
        resultDismissed = false
        state.start()
    }

    func apply(_ event: RunEvent) {
        state.apply(event)
        if state.isFinished { restartResultTimerIfNeeded() }
    }

    func fail(_ message: String) {
        state.fail(message)
        restartResultTimerIfNeeded()
    }

    func setDetail(_ detail: String?) {
        state.setDetail(detail)
    }

    func markCancelling() {
        state.requestCancel()
    }

    /// Set by whoever runs the workflow (the run controller, or the debug demo).
    @ObservationIgnored var onCancel: (() -> Void)?

    func cancel() {
        guard state.isActive, !state.isCancelling else { return }
        state.requestCancel()
        onCancel?()
    }

    func dismissResult() {
        resultTimer?.cancel()
        resultDismissed = true
    }

    /// The result hides after `IslandMode.resultDuration`, counted again after the pointer leaves.
    private func restartResultTimerIfNeeded() {
        resultTimer?.cancel()
        guard state.isFinished, !resultDismissed, !isHovering else { return }
        resultTimer = Task { [weak self] in
            try? await Task.sleep(for: IslandMode.resultDuration)
            guard !Task.isCancelled else { return }
            self?.resultDismissed = true
        }
    }
}
