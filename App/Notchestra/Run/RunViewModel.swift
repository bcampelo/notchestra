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

    var islandMode: IslandMode {
        IslandMode.resolve(state: state, isHovering: isHovering, resultDismissed: resultDismissed)
    }

    func agentName(_ id: String) -> String {
        agentNames[id] ?? id
    }

    func setAgentNames(_ names: [String: String]) {
        agentNames = names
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
