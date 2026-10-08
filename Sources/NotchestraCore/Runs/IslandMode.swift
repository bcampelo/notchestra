/// Which presentation the notch island should have. Pure decision, so the app only animates between modes.
public enum IslandMode: Sendable, Equatable {
    case hidden
    /// Small: active agent icon and round.
    case compact
    /// Hover while running: agent, last output, last verdict, cancel.
    case expanded
    /// Short approved/rejected animation after the end; dismissed by a timer.
    case result

    /// How long the result stays before hiding (unless the pointer is over it).
    public static let resultDuration: Duration = .seconds(5)

    /// - Parameters:
    ///   - isHovering: pointer over the island.
    ///   - resultDismissed: the result timer fired (or the user dismissed it) for the current run.
    public static func resolve(state: RunState, isHovering: Bool, resultDismissed: Bool) -> IslandMode {
        switch state.phase {
        case .idle:
            return .hidden
        case .starting, .running:
            return isHovering ? .expanded : .compact
        case .finished:
            return resultDismissed ? .hidden : .result
        case .failed:
            // Failing before `runStarted` is shown in the form that started the run, not in the notch.
            if state.runId == nil { return .hidden }
            return resultDismissed ? .hidden : .result
        }
    }
}
