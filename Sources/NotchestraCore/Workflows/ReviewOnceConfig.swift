import Foundation

/// Settings of a `review-once` run: only the reviewer, once, over the changes of a folder.
public struct ReviewOnceConfig: Codable, Sendable, Equatable {
    public let reviewer: String
    public let workingDirectory: String
    public let task: String
    public let acceptanceCriteria: [String]
    public let scope: ReviewScope

    public init(reviewer: String, workingDirectory: String, task: String, acceptanceCriteria: [String] = [], scope: ReviewScope) {
        self.reviewer = reviewer
        self.workingDirectory = workingDirectory
        self.task = task
        self.acceptanceCriteria = acceptanceCriteria
        self.scope = scope
    }

    /// Human readable problems; empty when valid. Does not check the agents or the disk.
    public func validate() -> [String] {
        var problems: [String] = []
        if reviewer.trimmingCharacters(in: .whitespaces).isEmpty { problems.append("reviewer is empty.") }
        if workingDirectory.trimmingCharacters(in: .whitespaces).isEmpty { problems.append("workingDirectory is empty.") }
        if task.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { problems.append("task is empty.") }
        if case .commits(let base) = scope, base.trimmingCharacters(in: .whitespaces).isEmpty {
            problems.append("base commit is empty.")
        }
        return problems
    }

    func with(workingDirectory: String, scope: ReviewScope) -> ReviewOnceConfig {
        ReviewOnceConfig(reviewer: reviewer, workingDirectory: workingDirectory, task: task, acceptanceCriteria: acceptanceCriteria, scope: scope)
    }
}
