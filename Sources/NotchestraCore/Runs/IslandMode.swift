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
    /// The orchestra waits for a decision (plan ready, a task failed): title and buttons.
    case orchestraApproval
    /// The orchestra runs: first agent and "4/7".
    case orchestraCompact
    /// Hover while the orchestra runs: "Orquestra 4/7 · Kiro T3 · Claude T5" and the tasks.
    case orchestraExpanded
    /// End of the orchestra; dismissed by a timer like the run result.
    case orchestraResult

    /// How long the result stays before hiding (unless the pointer is over it).
    public static let resultDuration: Duration = .seconds(5)

    /// A result that did not approve (or failed) stays until the user decides (MASTER, "Ilha no
    /// notch": "sem aprovação, fica até decidir"). Approved and cancelled hide after `resultDuration`.
    public static func resultStays(run state: RunState) -> Bool {
        state.tone == .failure
    }

    /// Same for the orchestra: failed or not approved by the final review stays.
    public static func resultStays(orchestra state: OrchestraState) -> Bool {
        switch state.outcome {
        case .failed, .notApproved: true
        default: false
        }
    }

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

    /// Adds the orchestra to the run's mode. A decision the orchestra waits for always shows (it
    /// blocks work). Otherwise a single run on screen wins, then the running orchestra, then its
    /// result until dismissed.
    public static func resolve(
        runMode: IslandMode, orchestra: OrchestraState?, isHovering: Bool, orchestraResultDismissed: Bool
    ) -> IslandMode {
        guard let orchestra, orchestra.orchestraId != nil else { return runMode }
        if !orchestra.isFinished, !orchestra.pendingApprovals.isEmpty { return .orchestraApproval }
        switch runMode {
        case .compact, .expanded, .result: return runMode
        default: break
        }
        if !orchestra.isFinished { return isHovering ? .orchestraExpanded : .orchestraCompact }
        return orchestraResultDismissed ? runMode : .orchestraResult
    }
}
