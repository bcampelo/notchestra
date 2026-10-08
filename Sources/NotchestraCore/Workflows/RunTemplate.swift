import Foundation

/// A saved combination of task, criteria, agents and rounds, to start similar runs quickly.
public struct RunTemplate: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var name: String
    public var task: String
    public var criteria: [String]
    public var executor: String
    public var reviewer: String
    public var maxRounds: Int
    /// Optional: templates can be tied to a project or reused across projects.
    public var workingDirectory: String?

    public init(
        id: String = UUID().uuidString, name: String, task: String, criteria: [String],
        executor: String, reviewer: String, maxRounds: Int, workingDirectory: String? = nil
    ) {
        self.id = id
        self.name = name
        self.task = task
        self.criteria = criteria
        self.executor = executor
        self.reviewer = reviewer
        self.maxRounds = maxRounds
        self.workingDirectory = workingDirectory
    }
}
