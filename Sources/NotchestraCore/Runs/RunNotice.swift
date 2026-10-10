/// One item of the "Avisos" panel of the run detail: a warning emitted by the workflow, or the reason
/// the run failed. Built by `RunDetail.notices(round:)`.
public struct RunNotice: Sendable, Equatable, Identifiable {
    public enum Kind: Sendable, Equatable {
        /// The run stopped because an agent failed, the verdict was invalid, or the workflow threw.
        case failure(String)
        /// The agent CLI refused some tool calls.
        case permissionDenied(agentId: String, role: AgentRole, denials: [PermissionDenial])
        /// The executor finished the round without changing any file.
        case noChanges
        /// The reviewer changed the project; its changes were undone except `notRestored`.
        case reviewerChangedFiles(agentId: String, changes: [WorkspaceChange], movedHead: Bool, notRestored: [String])
        /// The reviewer changed only lock files of `IgnoredPaths`; they were put back.
        case reviewerChangedIgnoredFiles(agentId: String, changes: [WorkspaceChange])
        /// The agent failed with a service error and the same call ran again (`attempt` 2 or 3).
        case agentRetried(agentId: String, role: AgentRole, attempt: Int, reason: String)
    }

    public enum Severity: Sendable, Equatable {
        /// Something to know (orange).
        case warning
        /// Why the run failed (red).
        case error
    }

    /// Position in the list; stable while the run only grows.
    public let id: Int
    /// Round it belongs to. Nil when it concerns the whole run (a failure before the first round).
    public let round: Int?
    public let kind: Kind

    public init(id: Int, round: Int?, kind: Kind) {
        self.id = id
        self.round = round
        self.kind = kind
    }

    public var severity: Severity {
        if case .failure = kind { .error } else { .warning }
    }
}

extension RunDetail {
    /// Warnings and failure reason, for one round or for the whole run (`round` nil).
    /// Notices without a round are shown for every round.
    public func notices(round: Int? = nil) -> [RunNotice] {
        var kinds: [(Int?, RunNotice.Kind)] = warnings.map { warning in
            switch warning {
            case .permissionDenied(let agentId, let role, let round, let denials):
                (round, .permissionDenied(agentId: agentId, role: role, denials: denials))
            case .noChanges(let round):
                (round, .noChanges)
            case .reviewerChangedFiles(let agentId, let round, let changes, let movedHead, let notRestored):
                (round, .reviewerChangedFiles(agentId: agentId, changes: changes, movedHead: movedHead, notRestored: notRestored))
            case .reviewerChangedIgnoredFiles(let agentId, let round, let changes):
                (round, .reviewerChangedIgnoredFiles(agentId: agentId, changes: changes))
            case .agentRetried(let agentId, let role, let round, let attempt, let reason):
                (round, .agentRetried(agentId: agentId, role: role, attempt: attempt, reason: reason))
            }
        }
        if let reason = failureReason {
            kinds.append((state.round == 0 ? nil : state.round, .failure(reason)))
        }
        return kinds.enumerated()
            .map { RunNotice(id: $0.offset, round: $0.element.0, kind: $0.element.1) }
            .filter { round == nil || $0.round == nil || $0.round == round }
    }

    /// Why the run failed, when it did. Nil while running and for approved, rejected or cancelled runs
    /// (a rejection is explained by the verdict).
    public var failureReason: String? {
        switch state.phase {
        case .failed(let message):
            return message
        case .finished(let outcome):
            let fallback: String
            switch outcome {
            case .executorFailed: fallback = "The executor failed."
            case .reviewerFailed: fallback = "The reviewer failed."
            case .invalidVerdict: fallback = "The reviewer did not return a valid verdict."
            case .approved, .maxRoundsReached, .cancelled: return nil
            }
            return state.detail ?? fallback
        case .idle, .starting, .running:
            return nil
        }
    }

    /// Verdict of one round, or the last one of the run when `round` is nil.
    public func verdict(round: Int? = nil) -> RunState.RoundVerdict? {
        guard let round else { return state.lastVerdict }
        return rounds.first { $0.round == round }?.verdict.map { RunState.RoundVerdict(round: round, verdict: $0) }
    }

    /// Rounds allowed by the config. `RunState.maxRounds` is 0 before the first round starts.
    public var maxRounds: Int {
        state.maxRounds > 0 ? state.maxRounds : (record?.config.maxRounds ?? 0)
    }
}
