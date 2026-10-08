import Foundation

/// Contents of `run.json`.
public struct RunRecord: Codable, Sendable, Equatable {
    public let runId: String
    public let workflow: String
    /// Config with `workingDirectory` already resolved to an absolute path.
    public let config: ReviewLoopConfig
    public let startedAt: Date
    public var finishedAt: Date?
    public var outcome: RunOutcome?
    /// Human readable reason for the outcome, or the error that stopped the run.
    public var detail: String?
    /// Last round that started.
    public var rounds: Int
    public var branch: String?
    public var baseCommit: String?

    public init(
        runId: String, workflow: String, config: ReviewLoopConfig, startedAt: Date,
        finishedAt: Date? = nil, outcome: RunOutcome? = nil, detail: String? = nil,
        rounds: Int = 0, branch: String? = nil, baseCommit: String? = nil
    ) {
        self.runId = runId
        self.workflow = workflow
        self.config = config
        self.startedAt = startedAt
        self.finishedAt = finishedAt
        self.outcome = outcome
        self.detail = detail
        self.rounds = rounds
        self.branch = branch
        self.baseCommit = baseCommit
    }
}

extension RunRecord {
    /// Folder name of the project ("notchestra-teste").
    public var projectName: String {
        URL(fileURLWithPath: config.workingDirectory).lastPathComponent
    }

    /// Not closed yet: running now (here or in another process) or interrupted (app or CLI killed).
    public var isOpen: Bool { finishedAt == nil }
}
