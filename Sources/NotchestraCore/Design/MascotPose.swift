/// The five states of the maestro mascot (MASTER, "Mascote"). The app draws eyes, baton and color
/// from the pose; which pose to show is decided here, from the state of the run or the orchestra.
public enum MascotPose: String, Sendable, CaseIterable {
    /// The executor works: eyes looking to the side, baton up, amber.
    case conducting
    /// The reviewer evaluates (or nothing plays): horizontal lines, baton down, amber.
    case listening
    /// Waits for an authorization: big round eyes, baton raised, amber with an outline.
    case asking
    /// Approved: ^ ^ arcs, baton very high, green.
    case bravo
    /// Not approved or failed: drooping lines, baton dropped, red.
    case offKey

    /// "Regendo", "Ouvindo"... (MASTER table).
    public var title: String {
        switch self {
        case .conducting: "Regendo"
        case .listening: "Ouvindo"
        case .asking: "Pedindo"
        case .bravo: "Bravo"
        case .offKey: "Desafinou"
        }
    }

    /// The only pose whose baton follows the agent's output.
    public var followsOutput: Bool { self == .conducting }

    // MARK: Derived

    /// A single run: the executor conducts, the reviewer is listened to. Nothing on screen, or a
    /// cancelled run, rests in `listening` (still).
    public static func of(run state: RunState) -> MascotPose {
        switch state.tone {
        case .success: return .bravo
        case .failure: return .offKey
        case .neutral: return .listening
        case nil: break
        }
        guard state.isActive else { return .listening }
        return state.activeAgent?.role == .reviewer ? .listening : .conducting
    }

    /// An orchestra: a decision waiting asks; planning and executors conduct; only reviewers playing,
    /// the final review or a pause listen; the end is bravo or off key.
    public static func of(orchestra state: OrchestraState) -> MascotPose {
        switch state.phase {
        case .finished(let outcome):
            switch outcome {
            case .approved, .completed: return .bravo
            case .partial, .notApproved, .failed: return .offKey
            case .cancelled, .planCancelled: return .listening
            }
        case .awaitingApproval:
            return .asking
        case .idle, .planning:
            return .conducting
        case .testing, .reviewing:
            return state.pendingApprovals.isEmpty ? .listening : .asking
        case .running:
            if !state.pendingApprovals.isEmpty { return .asking }
            if state.isPaused { return .listening }
            let roles = state.runningTasks.map { state.progress(of: $0.id).activeRole }
            if roles.contains(.executor) { return .conducting }
            return roles.contains(.reviewer) ? .listening : .conducting
        }
    }

    /// What the island shows: the orchestra in its modes, the run in the others, resting with no run.
    public static func of(island mode: IslandMode, run: RunState, orchestra: OrchestraState?) -> MascotPose {
        switch mode {
        case .orchestraApproval: return .asking
        case .orchestraCompact, .orchestraExpanded, .orchestraResult:
            return orchestra.map { of(orchestra: $0) } ?? .listening
        case .compact, .expanded, .result: return of(run: run)
        case .hidden, .limits: return .listening
        }
    }
}
