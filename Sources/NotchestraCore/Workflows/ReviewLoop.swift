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

    init(config: ReviewLoopConfig, context: RunContext, continuation: AsyncThrowingStream<RunEvent, Error>.Continuation) {
        self.config = config
        self.context = context
        self.sink = EventSink(runId: context.runId, store: context.store, continuation: continuation)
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

        var record = RunRecord(runId: runId, workflow: ReviewLoop.name, config: resolvedConfig, startedAt: Date())
        try store?.save(record)
        try sink.emit(.runStarted(runId: runId, workflow: ReviewLoop.name))

        let ending: Ending
        do {
            var baseCommit: String?
            if config.gitCheckpoints {
                let branch = "notchestra/\(runId)"
                baseCommit = try await git.headCommit()
                try await git.run(["switch", "-c", branch])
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
            try? store?.save(record)
            throw error
        }

        record.finishedAt = Date()
        record.outcome = ending.outcome
        record.detail = ending.detail
        try store?.save(record)
        try sink.emit(.runFinished(ending.outcome))
    }

    private func checkRepository(_ git: Git, path: String) async throws {
        guard try await git.isRepository() else { throw ReviewLoopError.notAGitRepository(path) }
        guard try await git.headCommit() != nil else { throw ReviewLoopError.noCommits(path) }
        let dirty = try await git.dirtyFiles()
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
            try store?.save(record)
            try sink.emit(.roundStarted(round: round, maxRounds: config.maxRounds))

            // Executor
            let executorPrompt = ReviewLoopPrompts.executor(config: config, round: round, feedback: feedback)
            try store?.write(executorPrompt, runId: runId, round: round, file: "executor-prompt.md")
            let executorRun = try await runAgent(executor, role: .executor, prompt: executorPrompt, directory: directory)
            try store?.write(executorRun.text, runId: runId, round: round, file: "executor-output.txt")
            if let failure = executorRun.failure {
                return Ending(outcome: .executorFailed, detail: "Executor '\(executor.id)' \(failure) in round \(round).")
            }

            if config.gitCheckpoints { try await checkpoint(git, round: round) }

            // Reviewer
            let reviewerPrompt = ReviewLoopPrompts.reviewer(config: config, baseCommit: baseCommit)
            let verdict: Verdict
            switch try await review(reviewer, prompt: reviewerPrompt, round: round, directory: directory) {
            case .success(let parsed):
                verdict = parsed
            case .failure(let ending):
                return ending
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

    /// Runs the reviewer, retrying once with a format reminder when the verdict is missing or invalid.
    private func review(
        _ reviewer: AgentDefinition, prompt: String, round: Int, directory: URL
    ) async throws -> Result<Verdict, Ending> {
        var currentPrompt = prompt
        var prefix = "reviewer"
        var lastError: VerdictParser.ParseError = .noBlock
        for attempt in 1...2 {
            try store?.write(currentPrompt, runId: runId, round: round, file: "\(prefix)-prompt.md")
            let run = try await runAgent(reviewer, role: .reviewer, prompt: currentPrompt, directory: directory)
            try store?.write(run.text, runId: runId, round: round, file: "\(prefix)-output.txt")
            if case .json = reviewer.output, let raw = run.raw {
                try store?.write(raw, runId: runId, round: round, file: "\(prefix)-raw-output.txt")
            }
            if let failure = run.failure {
                return .failure(Ending(outcome: .reviewerFailed, detail: "Reviewer '\(reviewer.id)' \(failure) in round \(round)."))
            }
            do {
                return .success(try VerdictParser.parse(run.text))
            } catch {
                lastError = error
                if attempt == 1 {
                    currentPrompt = ReviewLoopPrompts.reviewerRetry(original: prompt, error: error)
                    prefix = "reviewer-retry"
                }
            }
        }
        return .failure(Ending(
            outcome: .invalidVerdict,
            detail: "Reviewer '\(reviewer.id)' did not return a valid verdict in round \(round), even after a retry: \(lastError.description)"
        ))
    }

    private func checkpoint(_ git: Git, round: Int) async throws {
        try await git.run(["add", "-A"])
        var arguments = ["commit", "--allow-empty", "--no-verify", "-q", "-m", "notchestra: round \(round)"]
        // Repositories without an identity would make the commit fail; use a neutral one only in that case.
        if (try? await git.run(["config", "user.email"]))?.isEmpty ?? true {
            arguments = ["-c", "user.name=Notchestra", "-c", "user.email=notchestra@localhost"] + arguments
        }
        try await git.run(arguments)
    }

    // MARK: Agents

    private struct AgentRun {
        let text: String
        let raw: String?
        /// Nil on success; otherwise a phrase like "exited with code 3".
        let failure: String?
    }

    /// Runs an agent and emits its events. Cancellation propagates; other runner errors become failures.
    private func runAgent(_ agent: AgentDefinition, role: AgentRole, prompt: String, directory: URL) async throws -> AgentRun {
        try sink.emit(.agentStarted(agentId: agent.id, role: role))
        let sink = sink
        do {
            let result = try await context.runner.run(agent, prompt: prompt, workingDirectory: directory) { line in
                try? sink.emit(.agentOutput(agentId: agent.id, line: line.text))
            }
            try sink.emit(.agentFinished(agentId: agent.id, exitCode: result.exitCode, duration: result.duration))
            let failure = result.exitCode == 0 ? nil : "exited with code \(result.exitCode)"
            return AgentRun(text: result.text, raw: result.rawOutput, failure: failure)
        } catch let error as AgentRunnerError {
            let partial: String
            let failure: String
            switch error {
            case .timedOut(_, let seconds, let output):
                partial = AgentRunner.extractText(from: output, spec: agent.output)
                failure = "timed out after \(seconds) s"
            case .executableNotFound(let name):
                partial = ""
                failure = "could not start: '\(name)' not found in PATH"
            case .launchFailed(_, let reason):
                partial = ""
                failure = "could not start: \(reason)"
            }
            return AgentRun(text: partial, raw: nil, failure: failure)
        }
    }
}

/// Forwards events to the stream and to `events.jsonl`, serialized.
private final class EventSink: @unchecked Sendable {
    private let lock = NSLock()
    private let runId: String
    private let store: RunStore?
    private let continuation: AsyncThrowingStream<RunEvent, Error>.Continuation

    init(runId: String, store: RunStore?, continuation: AsyncThrowingStream<RunEvent, Error>.Continuation) {
        self.runId = runId
        self.store = store
        self.continuation = continuation
    }

    func emit(_ event: RunEvent) throws {
        try lock.withLock {
            try store?.append(event, runId: runId)
            continuation.yield(event)
        }
    }
}
