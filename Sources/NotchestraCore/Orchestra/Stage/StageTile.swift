import Foundation

/// One tile of the stage: a task that is active, waits or just merged.
public struct StageTile: Sendable, Equatable, Identifiable {
    public enum Status: Sendable, Equatable {
        /// Failed after the last round; waits for the user (Outro agente, Pular, Ver).
        case decision
        /// Stopped with an error and no decision is open (the orchestra ended, or the run threw).
        case failed
        /// The executor works (or the task is between agents).
        case running
        /// A conflict with the integration branch is being resolved.
        case resolvingConflict
        /// The reviewer works.
        case reviewing
        /// Merged a moment ago: green for `StageLayout.mergedHighlight`, then a chip in "Concluídas".
        case merged
        /// Pending, its dependencies are done: waits for a free slot.
        case queued
        /// Pending on these dependencies (not merged nor skipped yet).
        case waiting(on: [String])

        /// Order on the stage: decisions first, waiting last.
        var order: Int {
            switch self {
            case .decision: 0
            case .failed: 1
            case .running, .resolvingConflict: 2
            case .reviewing: 3
            case .merged: 4
            case .queued: 5
            case .waiting: 6
            }
        }

        /// An agent works on the task now.
        public var isActive: Bool {
            switch self {
            case .running, .resolvingConflict, .reviewing: true
            default: false
            }
        }
    }

    public let task: ScoreTask
    public let status: Status
    public let executor: String?
    public let reviewer: String?
    /// Agent working now, if any.
    public let activeAgent: String?
    public let round: Int
    public let maxRounds: Int
    public let attempt: Int
    public let pips: [RoundPip]
    /// Why it failed or what the decision is about.
    public let detail: String?
    /// Summary of the last verdict.
    public let verdictSummary: String?
    /// The most severe issue of the last rejected verdict (shown on a decision tile).
    public let issue: Verdict.Issue?

    public var id: String { task.id }
}
