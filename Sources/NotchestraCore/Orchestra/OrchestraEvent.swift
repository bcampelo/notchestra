import Foundation

/// How an orchestra ended.
public enum OrchestraOutcome: String, Codable, Sendable, CaseIterable {
    /// Every task merged and the maestro approved the result.
    case approved
    /// Every task merged; no final review (turned off).
    case completed
    /// Some tasks were skipped; the rest merged.
    case partial
    /// The final review did not approve after the last wave and the user kept the result.
    case notApproved
    /// The plan was not approved.
    case planCancelled
    case cancelled
    /// The maestro could not plan, or git failed.
    case failed
}

/// Why a task run started.
public enum TaskRunPurpose: String, Codable, Sendable {
    /// The task itself.
    case work
    /// Resolving a merge conflict of the task with the integration branch.
    case resolveConflict
}

/// Everything a UI needs to follow an orchestra. Task runs forward their `RunEvent`s.
public enum OrchestraEvent: Sendable, Equatable, Codable {
    case started(orchestraId: String, request: String, directory: String)
    case planningStarted(agentId: String)
    case maestroOutput(line: String, stream: AgentOutputLine.Stream)
    /// What one call of the maestro used (planning or final review).
    case maestroUsage(AgentCall)
    /// The maestro's plan, already routed.
    case planReady(Score)
    case approvalRequested(ApprovalRequest)
    case approvalResolved(ApprovalResponse)
    /// The plan that runs (possibly edited).
    case planApproved(Score)
    /// `baseBranch` is the project's branch when the orchestra started (the pull request's base).
    /// Nil in orchestras from before the test gate, and when the project was on a detached HEAD.
    case integrationReady(branch: String, baseCommit: String, baseBranch: String? = nil)
    /// A task got new agents (a retry with another agent).
    case taskRerouted(taskId: String, executor: String, reviewer: String, routing: RoutingReason)
    case taskStarted(taskId: String, runId: String, executor: String, reviewer: String, attempt: Int, purpose: TaskRunPurpose)
    case taskRun(taskId: String, event: RunEvent)
    /// The run of the task ended. `outcome` is nil when the workflow threw (git, disk).
    case taskFinished(taskId: String, runId: String, outcome: RunOutcome?, detail: String?)
    /// Merged into the integration branch. `commit` is nil when the task changed nothing.
    case taskMerged(taskId: String, commit: String?)
    case taskConflict(taskId: String, files: [String])
    /// The task needs a decision (the approval request follows).
    case taskFailed(taskId: String, detail: String)
    /// Left out by the user, or because `dependency` was left out.
    case taskSkipped(taskId: String, dependency: String?)
    /// Someone took the task over ("Assumir"): its agent was stopped and `directory` (the task's
    /// worktree) waits for an interactive session of `agentId`, the task's executor.
    case taskTakenOver(taskId: String, agentId: String, directory: String)
    /// The session of a taken over task closed and the user chose what to do with the worktree.
    case taskHandedBack(taskId: String, choice: TaskHandBack)
    /// The test gate starts on the integration branch (before each final review). Nil command:
    /// nothing was detected nor configured, and `.testsFinished(.noTests)` follows.
    case testsStarted(command: TestCommand?, wave: Int)
    /// A line of the tests' output (live, not stored; the whole output is in `tests/`).
    case testOutput(line: String, stream: AgentOutputLine.Stream)
    case testsFinished(TestGateResult)
    /// The maestro reviews the whole integration diff. `wave` is 0 after the plan, N after wave N.
    case finalReviewStarted(agentId: String, wave: Int)
    /// Nil when the maestro failed or answered without a valid verdict (`detail` says why).
    case finalVerdict(wave: Int, verdict: Verdict?, detail: String?)
    /// Correction tasks from a rejected final review, already routed.
    case waveStarted(wave: Int, tasks: [ScoreTask])
    case paused
    case resumed
    case finished(OrchestraOutcome, detail: String?)
}
