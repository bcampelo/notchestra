/// Which presentation the notch island should have. Pure decision, so the app only animates between modes.
public enum IslandMode: Sendable, Equatable {
    case hidden
    /// Small: active agent icon and round.
    case compact
    /// Hover while running: agent, last output, last verdict, cancel.
    case expanded
    /// Short approved/rejected animation after the end; dismissed by a timer.
    case result
    /// No run on screen and the pointer at the notch (or over the island): each agent's limits.
    case limits

    /// How long the result stays before hiding (unless the pointer is over it).
    public static let resultDuration: Duration = .seconds(5)

    /// - Parameters:
    ///   - isHovering: pointer over the island.
    ///   - resultDismissed: the result timer fired (or the user dismissed it) for the current run.
    ///   - pointerAtNotch: the pointer rested on the hardware notch while the island was hidden. Only
    ///     matters when no run is on screen; then the island opens with the limits.
    public static func resolve(state: RunState, isHovering: Bool, resultDismissed: Bool, pointerAtNotch: Bool = false) -> IslandMode {
        let idle: IslandMode = isHovering || pointerAtNotch ? .limits : .hidden
        switch state.phase {
        case .idle:
            return idle
        case .starting, .running:
            return isHovering ? .expanded : .compact
        case .finished:
            return resultDismissed ? idle : .result
        case .failed:
            // Failing before `runStarted` is shown in the form that started the run, not in the notch.
            if state.runId == nil { return idle }
            return resultDismissed ? idle : .result
        }
    }
}
