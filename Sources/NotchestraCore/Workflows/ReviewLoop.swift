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
            let executorRun = try await runAgent(executor, role: .executor, round: round, prompt: executorPrompt, directory: directory)
            try store?.write(executorRun.text, runId: runId, round: round, file: "executor-output.txt")
            if case .json = executor.output, let raw = executorRun.raw {
                try store?.write(raw, runId: runId, round: round, file: "executor-raw-output.txt")
            }
            if let detail = executorRun.failureDetail("Executor '\(executor.id)'", round: round) {
                return Ending(outcome: .executorFailed, detail: detail)
            }

            if config.gitCheckpoints {
                let changed = try await checkpoint(git, round: round)
                if !changed { try sink.emit(.warning(.noChanges(round: round))) }
            }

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
            let run = try await runAgent(reviewer, role: .reviewer, round: round, prompt: currentPrompt, directory: directory)
            try store?.write(run.text, runId: runId, round: round, file: "\(prefix)-output.txt")
            if case .json = reviewer.output, let raw = run.raw {
                try store?.write(raw, runId: runId, round: round, file: "\(prefix)-raw-output.txt")
            }
            if let detail = run.failureDetail("Reviewer '\(reviewer.id)'", round: round) {
                return .failure(Ending(outcome: .reviewerFailed, detail: detail))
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

    /// Commits the round. Returns false when the executor left the tree unchanged (the commit is then empty).
    @discardableResult
    private func checkpoint(_ git: Git, round: Int) async throws -> Bool {
        let changed = try await !git.dirtyFiles().isEmpty
        try await git.run(["add", "-A"])
        var arguments = ["commit", "--allow-empty", "--no-verify", "-q", "-m", "notchestra: round \(round)"]
        // Repositories without an identity would make the commit fail; use a neutral one only in that case.
        if (try? await git.run(["config", "user.email"]))?.isEmpty ?? true {
            arguments = ["-c", "user.name=Notchestra", "-c", "user.email=notchestra@localhost"] + arguments
        }
        try await git.run(arguments)
        return changed
    }

    // MARK: Agents

    private struct AgentRun {
        let text: String
        let raw: String?
        /// Nil on success; otherwise a phrase like "exited with code 3".
        let failure: String?
        /// What the agent said about the failure, if anything.
        let reason: String?

        /// "Executor 'kiro' exited with code 1 in round 2: Failed to authenticate."
        func failureDetail(_ label: String, round: Int) -> String? {
            guard let failure else { return nil }
            let base = "\(label) \(failure) in round \(round)"
            return reason.map { "\(base): \($0)" } ?? "\(base)."
        }
    }

    /// Runs an agent and emits its events. Cancellation propagates; other runner errors become failures.
    ///
    /// For JSON agents the raw stdout is not useful live (usually one huge line at the end), so their
    /// stdout lines are held back and the extracted text is emitted, line by line, when the agent finishes.
    /// stderr is always emitted live.
    private func runAgent(
        _ agent: AgentDefinition, role: AgentRole, round: Int, prompt: String, directory: URL
    ) async throws -> AgentRun {
        try sink.emit(.agentStarted(agentId: agent.id, role: role))
        let sink = sink
        let isJSON = if case .json = agent.output { true } else { false }
        do {
            let result = try await context.runner.run(agent, prompt: prompt, workingDirectory: directory) { line in
                if isJSON && line.stream == .stdout { return }
                try? sink.emit(.agentOutput(agentId: agent.id, line: line.text, stream: line.stream))
            }
            if isJSON {
                for line in result.text.split(separator: "\n", omittingEmptySubsequences: false) {
                    try sink.emit(.agentOutput(agentId: agent.id, line: String(line)))
                }
            }
            if !result.permissionDenials.isEmpty {
                try sink.emit(.warning(.permissionDenied(
                    agentId: agent.id, role: role, round: round, denials: result.permissionDenials
                )))
            }
            try sink.emit(.agentFinished(agentId: agent.id, exitCode: result.exitCode, duration: result.duration))
            var failure: String?
            if result.failed {
                failure = result.exitCode != 0 ? "exited with code \(result.exitCode)" : "reported an error"
            }
            return AgentRun(text: result.text, raw: result.rawOutput, failure: failure, reason: result.failureMessage)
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
            return AgentRun(text: partial, raw: nil, failure: failure, reason: nil)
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
