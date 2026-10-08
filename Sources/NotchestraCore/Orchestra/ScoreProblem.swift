/// Why a score cannot run. Sent back to the maestro on the retry and shown in the plan editor.
public enum ScoreProblem: Sendable, Equatable, CustomStringConvertible {
    case noTasks
    /// Position starting at 1.
    case emptyId(position: Int)
    case duplicatedId(String)
    case emptyTitle(id: String)
    case invalidComplexity(id: String, value: Int)
    case unknownDependency(id: String, dependency: String)
    case dependsOnItself(id: String)
    /// Ids in the cycle, starting and ending with the same id.
    case cycle([String])

    public var description: String {
        switch self {
        case .noTasks: "The score has no tasks."
        case .emptyId(let position): "Task \(position) has an empty id."
        case .duplicatedId(let id): "Task id '\(id)' is used more than once."
        case .emptyTitle(let id): "Task '\(id)' has an empty title."
        case .invalidComplexity(let id, let value): "Task '\(id)' has complexity \(value); use 1, 2 or 3."
        case .unknownDependency(let id, let dependency): "Task '\(id)' depends on '\(dependency)', which does not exist."
        case .dependsOnItself(let id): "Task '\(id)' depends on itself."
        case .cycle(let ids): "Dependency cycle: \(ids.joined(separator: " -> "))."
        }
    }
}
