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
    /// Set when the run is a task of an orchestra. Older runs get it on read (`RunStore.record`).
    public var orchestra: RunOrigin?
    /// Every agent call with the tokens and dollars it used (`AgentCall`). Nil in runs recorded
    /// before costs were measured.
    public var calls: [AgentCall]?

    public init(
        runId: String, workflow: String, config: ReviewLoopConfig, startedAt: Date,
        finishedAt: Date? = nil, outcome: RunOutcome? = nil, detail: String? = nil,
        rounds: Int = 0, branch: String? = nil, baseCommit: String? = nil, orchestra: RunOrigin? = nil,
        calls: [AgentCall]? = nil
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
        self.orchestra = orchestra
        self.calls = calls
    }
}

extension RunRecord {
    /// Project the run belongs to: the orchestra's project for an orchestra task (whose own folder
    /// is a worktree), the working directory otherwise.
    public var projectPath: String {
        orchestra?.projectPath ?? config.workingDirectory
    }

    /// Folder name of the project ("notchestra-teste").
    public var projectName: String {
        URL(fileURLWithPath: projectPath).lastPathComponent
    }

    /// Tokens and dollars of the run. Empty for runs recorded before costs were measured.
    public var usage: CallTotals { CallTotals(calls ?? []) }

    /// Not closed yet: running now (here or in another process) or interrupted (app or CLI killed).
    public var isOpen: Bool { finishedAt == nil }
}
