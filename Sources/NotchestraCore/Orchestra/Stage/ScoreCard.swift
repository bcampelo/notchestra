import Foundation

/// What a card of the score (Partitura) draws: its tone (the pill and the border), the two agents,
/// which one plays now (its channel lights the LED and the border) and the round pips.
public struct ScoreCard: Sendable, Equatable {
    public enum Tone: Sendable, Equatable {
        /// The executor works (or a conflict is being resolved).
        case working
        /// The reviewer works.
        case reviewing
        /// Failed after the last round; waits for the user.
        case decision
        /// Someone took it over: an interactive session works in its worktree.
        case takenOver
        /// Stopped with an error.
        case failed
        case merged
        /// Pending: dependencies or a free slot.
        case waiting
        /// Skipped or cancelled without an error.
        case stopped

        /// An agent works on the task now.
        public var isActive: Bool { self == .working || self == .reviewing }
    }

    public let tone: Tone
    public let executor: String?
    public let reviewer: String?
    /// Agent whose channel lights the border, while it works. Nil when nobody works on the task.
    public let workingAgent: String?
    public let pips: [RoundPip]

    public init(task: ScoreTask, progress: OrchestraState.TaskProgress, verdicts: [Int: Bool] = [:]) {
        let executor = progress.executor ?? task.executor
        let reviewer = progress.reviewer ?? task.reviewer
        let failed = progress.lastOutcome.map { $0 != .approved && $0 != .cancelled } ?? false
        let tone: Tone
        switch progress.status {
        case .running, .resolvingConflict:
            if failed {
                tone = .failed
            } else if progress.activeAgent != nil, progress.activeRole == .reviewer {
                tone = .reviewing
            } else {
                tone = .working
            }
        case .waitingDecision: tone = .decision
        case .takenOver: tone = .takenOver
        case .merged: tone = .merged
        case .pending: tone = .waiting
        case .skipped: tone = .stopped
        case .cancelled: tone = progress.detail != nil || failed ? .failed : .stopped
        }
        self.tone = tone
        self.executor = executor
        self.reviewer = reviewer
        switch tone {
        case .working: workingAgent = progress.activeAgent ?? executor
        case .reviewing: workingAgent = progress.activeAgent ?? reviewer
        default: workingAgent = nil
        }
        pips = StageLayout.pips(progress: progress, verdicts: verdicts, isActive: tone.isActive)
    }

    /// The executor's LED is lit while it works; the reviewer's while it reviews.
    public var executorLit: Bool { tone == .working }
    public var reviewerLit: Bool { tone == .reviewing }
}
