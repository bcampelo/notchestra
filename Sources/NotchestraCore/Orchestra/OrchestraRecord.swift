import Foundation

/// `orchestra.json`: what the orchestra was asked, how it ended and where each task's runs are.
public struct OrchestraRecord: Codable, Sendable, Equatable, Identifiable {
    public struct TaskSummary: Codable, Sendable, Equatable {
        public var status: OrchestraState.TaskStatus
        /// Runs in the `RunStore`, oldest first.
        public var runIds: [String]
        public var commit: String?
        public var detail: String?
        /// Agent calls of every run of the task, with what they used.
        public var calls: [AgentCall]?
    }

    public var id: String { orchestraId }
    public let orchestraId: String
    public let config: OrchestraConfig
    public let startedAt: Date
    public var finishedAt: Date?
    public var outcome: OrchestraOutcome?
    public var detail: String?
    public var maestro: String?
    /// The plan as it runs (agents after reroutes, waves appended).
    public var score: Score?
    public var tasks: [String: TaskSummary]
    public var integrationBranch: String?
    public var baseCommit: String?
    /// The project's branch when the orchestra started: the pull request's base.
    public var baseBranch: String?
    /// Every run of the test gate, oldest first.
    public var tests: [TestGateResult]?
    /// Opened with "Abrir PR" (`PullRequestPublisher`); kept when the state updates the record.
    public var pullRequest: PullRequestInfo?
    public var approvals: [ApprovalResponse]
    public var waves: Int
    /// Calls of the maestro (planning and final reviews), with what they used.
    public var maestroCalls: [AgentCall]?
    /// Estimated and real cost per agent and per task, brought up to date with every saved event.
    public var costs: CostSummary?

    public init(orchestraId: String, config: OrchestraConfig, startedAt: Date) {
        self.orchestraId = orchestraId
        self.config = config
        self.startedAt = startedAt
        tasks = [:]
        approvals = []
        waves = 0
    }

    /// No `finishedAt`: running here, in another process, or interrupted.
    public var isOpen: Bool { finishedAt == nil }

    /// Merged and total tasks.
    public var progress: (merged: Int, total: Int) {
        (tasks.values.filter { $0.status == .merged }.count, score?.tasks.count ?? tasks.count)
    }

    /// Updates everything that comes from the state.
    public mutating func update(from state: OrchestraState) {
        maestro = state.maestro
        score = state.score
        integrationBranch = state.integrationBranch
        baseCommit = state.baseCommit
        baseBranch = state.baseBranch
        tests = state.testResults.isEmpty ? nil : state.testResults
        approvals = state.approvals
        waves = state.wave
        outcome = state.outcome
        detail = state.detail
        finishedAt = state.finishedAt
        tasks = state.tasks.mapValues {
            TaskSummary(status: $0.status, runIds: $0.runIds, commit: $0.commit, detail: $0.detail, calls: $0.calls)
        }
        maestroCalls = state.maestroCalls
        costs = state.costSummary
    }
}

/// An `OrchestraEvent` with the time it happened, as stored in `events.jsonl`.
public struct StoredOrchestraEvent: Codable, Sendable, Equatable {
    public let at: Date
    public let event: OrchestraEvent

    public init(at: Date, event: OrchestraEvent) {
        self.at = at
        self.event = event
    }
}
