/// One finished task in the "Concluídas" strip.
public struct StageChip: Sendable, Equatable, Identifiable {
    public enum Status: Sendable, Equatable {
        case merged
        case skipped
        case cancelled
    }

    public let task: ScoreTask
    public let status: Status
    /// Merge commit, when the task changed something.
    public let commit: String?

    public var id: String { task.id }
}
