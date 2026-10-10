import Foundation

/// First workflow: one agent executes, another reviews, feedback goes back until approval or `maxRounds`.
public struct ReviewLoop: Workflow {
    public static let name = "review-loop"

    public let config: ReviewLoopConfig

    public init(config: ReviewLoopConfig) {
        self.config = config
    }

    public func run(context: RunContext) -> AsyncThrowingStream<RunEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                let execution = Execution(config: config, context: context, continuation: continuation)
                do {
                    try await execution.run()
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

// MARK: - Execution

/// State of one run. Not shared across tasks; the sink handles concurrent output callbacks.
private final class Execution: Sendable {
    let config: ReviewLoopConfig
    let context: RunContext
    let sink: EventSink
    let steps: WorkflowSteps

    init(config: ReviewLoopConfig, context: RunContext, continuation: AsyncThrowingStream<RunEvent, Error>.Continuation) {
        self.config = config
        self.context = context
        let sink = EventSink(runId: context.runId, store: context.store, continuation: continuation)
        self.sink = sink
        steps = WorkflowSteps(
            runId: context.runId, runner: context.runner, store: context.store, sink: sink,
            ignoredPaths: context.ignoredPaths, transientRetry: context.transientRetry, profiles: context.profiles
        )
    }

    private var runId: String { context.runId }
    private var store: RunStore? { context.store }

    /// Outcome plus the reason shown to the user.
    private struct Ending: Error {
        let outcome: RunOutcome
        let detail: String?
    }

    func run() async throws {
        // Preconditions: nothing is written to disk if these fail.
        let problems = config.validate()
        guard problems.isEmpty else { throw ReviewLoopError.invalidConfig(problems) }
        let executor = try context.agents.agent(id: config.executor)
        let reviewer = try context.agents.agent(id: config.reviewer)

        let directory = NotchestraPaths.resolve(config.workingDirectory)
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: directory.path, isDirectory: &isDir), isDir.boolValue else {
            throw ReviewLoopError.workingDirectoryNotFound(directory.path)
        }
        let resolvedConfig = config.with(workingDirectory: directory.path)
        let git = Git(runner: context.runner, directory: directory)
        if config.gitCheckpoints { try await checkRepository(git, path: directory.path) }
        try Task.checkCancellation()

        var record = RunRecord(
            runId: runId, workflow: ReviewLoop.name, config: resolvedConfig, startedAt: Date(), orchestra: context.origin
        )
        try store?.save(record)
        try sink.emit(.runStarted(runId: runId, workflow: ReviewLoop.name))

        let ending: Ending
        do {
            var baseCommit: String?
            if config.gitCheckpoints {
                let branch = config.branch ?? "notchestra/\(runId)"
                if let given = config.baseCommit {
                    baseCommit = try await git.run(["rev-parse", "--verify", "\(given)^{commit}"])
                } else {
                    baseCommit = try await git.headCommit()
                }
                let current = try? await git.run(["symbolic-ref", "--quiet", "--short", "HEAD"])
                if current != branch { try await git.run(["switch", "-c", branch]) }
                record.branch = branch
                record.baseCommit = baseCommit
                try store?.save(record)
            }
            ending = try await loop(
                executor: executor, reviewer: reviewer, config: resolvedConfig,
                directory: directory, git: git, baseCommit: baseCommit, record: &record
            )
        } catch is CancellationError {
            ending = Ending(outcome: .cancelled, detail: "Run was cancelled.")
        } catch {
            // Infrastructure failure mid-run (git, disk). Save what happened and rethrow.
            record.finishedAt = Date()
            record.detail = String(describing: error)
            record.calls = sink.calls
            try? store?.save(record)
            throw error
        }

        record.finishedAt = Date()
        record.outcome = ending.outcome
        record.detail = ending.detail
        record.calls = sink.calls
        try store?.save(record)
        try sink.emit(.runFinished(ending.outcome))
    }

    private func checkRepository(_ git: Git, path: String) async throws {
        guard try await git.isRepository() else { throw ReviewLoopError.notAGitRepository(path) }
        guard try await git.headCommit() != nil else { throw ReviewLoopError.noCommits(path) }
        let dirty = try await git.dirtyFiles(ignoring: context.ignoredPaths)
        guard dirty.isEmpty else { throw ReviewLoopError.dirtyWorkingTree(path, files: dirty) }
    }

    private func loop(
        executor: AgentDefinition, reviewer: AgentDefinition, config: ReviewLoopConfig,
        directory: URL, git: Git, baseCommit: String?, record: inout RunRecord
    ) async throws -> Ending {
        var feedback: Verdict?
        for round in 1...config.maxRounds {
            try Task.checkCancellation()
            record.rounds = round
            record.calls = sink.calls
            try store?.save(record)
            try sink.emit(.roundStarted(round: round, maxRounds: config.maxRounds))

            // Executor. A run that starts with the review (a task handed back) skips it in round 1.
            if !(config.reviewFirst && round == 1) {
                let executorPrompt = ReviewLoopPrompts.executor(config: config, round: round, feedback: feedback)
                try store?.write(executorPrompt, runId: runId, round: round, file: "executor-prompt.md")
                let executorRun = try await steps.runAgent(executor, role: .executor, round: round, prompt: executorPrompt, directory: directory)
                try store?.write(executorRun.text, runId: runId, round: round, file: "executor-output.txt")
                if executor.output.isStructured, let raw = executorRun.raw {
                    try store?.write(raw, runId: runId, round: round, file: "executor-raw-output.txt")
                }
                if let detail = executorRun.failureDetail("Executor '\(executor.id)'", round: round) {
                    return Ending(outcome: .executorFailed, detail: detail)
                }

                if config.gitCheckpoints {
                    let changed = try await checkpoint(git, round: round)
                    if !changed { try sink.emit(.warning(.noChanges(round: round))) }
                }
            }

            // Reviewer
            let reviewerPrompt = ReviewLoopPrompts.reviewer(config: config, baseCommit: baseCommit)
            let verdict: Verdict
            switch try await steps.review(reviewer, prompt: reviewerPrompt, round: round, directory: directory) {
            case .verdict(let parsed):
                verdict = parsed
            case .failed(let detail):
                return Ending(outcome: .reviewerFailed, detail: detail)
            case .invalid(let detail):
                return Ending(outcome: .invalidVerdict, detail: detail)
            }

            try store?.write(verdict, runId: runId, round: round)
            try sink.emit(.verdict(round: round, verdict))
            if verdict.approved {
                return Ending(outcome: .approved, detail: "Approved in round \(round): \(verdict.summary)")
            }
            feedback = verdict
        }
        return Ending(
            outcome: .maxRoundsReached,
            detail: "Not approved after \(config.maxRounds) rounds. Last summary: \(feedback?.summary ?? "-")"
        )
    }

    /// Commits the round, without the ignored tool folders. Returns false when the executor left the
    /// tree unchanged (the commit is then empty).
    @discardableResult
    private func checkpoint(_ git: Git, round: Int) async throws -> Bool {
        let changed = try await !git.dirtyFiles(ignoring: context.ignoredPaths).isEmpty
        try await git.addAll(ignoring: context.ignoredPaths)
        var arguments = ["commit", "--allow-empty", "--no-verify", "-q", "-m", "notchestra: round \(round)"]
        // Repositories without an identity would make the commit fail; use a neutral one only in that case.
        if (try? await git.run(["config", "user.email"]))?.isEmpty ?? true {
            arguments = ["-c", "user.name=Notchestra", "-c", "user.email=notchestra@localhost"] + arguments
        }
        try await git.run(arguments)
        return changed
    }
}
