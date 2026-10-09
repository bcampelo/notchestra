/// Where the main window should go when it is opened from outside (the notch island, the global
/// shortcut, the menu bar). The app applies it to the window; the decision is here.
public enum MainWindowRoute: Sendable, Equatable {
    /// Select this run and show its detail.
    case run(String)
    /// Show the composer (a start that failed before the run existed is explained there).
    case composer
    /// Bring the window forward as it is.
    case current
    /// Select this orchestra and show its score.
    case orchestra(String)

    /// Clicking the island opens the run it is showing.
    public static func islandClick(state: RunState) -> MainWindowRoute {
        if let runId = state.runId { return .run(runId) }
        switch state.phase {
        case .starting, .failed: return .composer
        case .idle, .running, .finished: return .current
        }
    }
}
