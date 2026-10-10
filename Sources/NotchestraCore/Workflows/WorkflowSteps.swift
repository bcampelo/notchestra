import Foundation

/// Steps shared by the workflows (`ReviewLoop`, `ReviewOnce`): running one agent while emitting its
/// events, and asking a reviewer for a verdict with one retry when the format is wrong.
struct WorkflowSteps: Sendable {
    let runId: String
    let runner: AgentRunner
    let store: RunStore?
    let sink: EventSink
    var ignoredPaths: IgnoredPaths = .standard
    var transientRetry: TransientRetry = .standard
    /// Prices the tokens of agents whose CLI reports tokens but no dollars (`AgentCall.measured`).
    var profiles: ModelProfiles = .standard

    struct AgentRun {
        let text: String
        let raw: String?
        /// Nil on success; otherwise a phrase like "exited with code 3".
        let failure: String?
        /// What the agent said about the failure, if anything.
        let reason: String?
        /// The failure was a service error of the CLI (`TransientAgentError`): the pattern found.
        var transient: String? = nil

        /// "Executor 'kiro' exited with code 1 in round 2: Failed to authenticate."
        func failureDetail(_ label: String, round: Int) -> String? {
            guard let failure else { return nil }
            let base = "\(label) \(failure) in round \(round)"
            return reason.map { "\(base): \($0)" } ?? "\(base)."
        }
    }

    enum ReviewResult {
        case verdict(Verdict)
        /// The reviewer failed (exit != 0, timeout, not found). Carries the detail.
        case failed(String)
        /// No valid verdict even after the retry. Carries the detail.
        case invalid(String)
    }

    /// Runs the reviewer, retrying once with a format reminder when the verdict is missing or invalid.
    /// Prompts and outputs go to `round-NN/` (`reviewer-*` and `reviewer-retry-*`).
    func review(_ reviewer: AgentDefinition, prompt: String, round: Int, directory: URL) async throws -> ReviewResult {
        var currentPrompt = prompt
        var prefix = "reviewer"
        var lastError: VerdictParser.ParseError = .noBlock
        for attempt in 1...2 {
            try store?.write(currentPrompt, runId: runId, round: round, file: "\(prefix)-prompt.md")
            let run: AgentRun
            switch try await guarded(reviewer, round: round, directory: directory, body: { [currentPrompt] in
                try await runAgent(reviewer, role: .reviewer, round: round, prompt: currentPrompt, directory: directory)
            }) {
            case .ran(let finished): run = finished
            case .changedFiles(let detail): return .failed(detail)
            }
            try store?.write(run.text, runId: runId, round: round, file: "\(prefix)-output.txt")
            if reviewer.output.isStructured, let raw = run.raw {
                try store?.write(raw, runId: runId, round: round, file: "\(prefix)-raw-output.txt")
            }
            if let detail = run.failureDetail("Reviewer '\(reviewer.id)'", round: round) {
                return .failed(detail)
            }
            // An empty answer is not a format problem: asking again gets the same nothing (agy, for
            // example, answers with nothing when headless mode refused a tool). Say why instead.
            if run.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let base = "Reviewer '\(reviewer.id)' answered with nothing in round \(round)"
                return .failed(run.reason.map { "\(base): \($0)" } ?? "\(base).")
            }
            do {
                return .verdict(try VerdictParser.parse(run.text))
            } catch {
                lastError = error
                if attempt == 1 {
                    currentPrompt = ReviewLoopPrompts.reviewerRetry(original: prompt, error: error)
                    prefix = "reviewer-retry"
                }
            }
        }
        return .invalid(
            "Reviewer '\(reviewer.id)' did not return a valid verdict in round \(round), even after a retry: \(lastError.description)"
        )
    }

    private enum GuardedRun {
        case ran(AgentRun)
        case changedFiles(String)
    }

    /// Runs the reviewer between a `WorkspaceGuard` snapshot and restore. When the reviewer changed the
    /// project, emits `.reviewerChangedFiles` and returns the failure detail. The restore runs detached,
    /// so it still happens when the run is cancelled mid-review.
    private func guarded(
        _ reviewer: AgentDefinition, round: Int, directory: URL, body: () async throws -> AgentRun
    ) async throws -> GuardedRun {
        let workspace = WorkspaceGuard(git: Git(runner: runner, directory: directory), ignored: ignoredPaths)
        guard let snapshot = try await workspace.snapshot() else { return .ran(try await body()) }
        let restore = { try await Task.detached { try await workspace.restore(snapshot) }.value }
        let run: AgentRun
        do {
            run = try await body()
        } catch {
            _ = try? await restore()
            throw error
        }
        let report = try await restore()
        if !report.tolerated.isEmpty {
            try sink.emit(.warning(.reviewerChangedIgnoredFiles(agentId: reviewer.id, round: round, changes: report.tolerated)))
        }
        if report.isClean { return .ran(run) }
        try sink.emit(.warning(.reviewerChangedFiles(
            agentId: reviewer.id, round: round, changes: report.changes,
            movedHead: report.movedHead || report.changedIndex, notRestored: report.notRestored
        )))
        return .changedFiles(report.detail(reviewer: reviewer.id, round: round))
    }

    /// Runs an agent and emits its events. Cancellation propagates; other runner errors become failures.
    /// A failure that is a service error of the CLI (`TransientAgentError`) is repeated with the same
    /// prompt after `transientRetry.delay`, up to `transientRetry.maxRetries` times, in the same round,
    /// with a `.agentRetried` warning before each new call.
    func runAgent(
        _ agent: AgentDefinition, role: AgentRole, round: Int, prompt: String, directory: URL
    ) async throws -> AgentRun {
        var attempt = 1
        while true {
            let run = try await runAgentOnce(agent, role: role, round: round, prompt: prompt, directory: directory)
            guard let transient = run.transient, attempt <= transientRetry.maxRetries else { return run }
            attempt += 1
            try sink.emit(.warning(.agentRetried(
                agentId: agent.id, role: role, round: round, attempt: attempt, reason: run.reason ?? transient
            )))
            try await Task.sleep(for: transientRetry.delay)
        }
    }

    /// One call of the agent.
    ///
    /// What is shown follows `AgentOutputFormatter`: text agents live, JSON agents their extracted text
    /// when they finish, stream-json agents one display line per event, live. stderr is always live.
    private func runAgentOnce(
        _ agent: AgentDefinition, role: AgentRole, round: Int, prompt: String, directory: URL
    ) async throws -> AgentRun {
        try sink.emit(.agentStarted(agentId: agent.id, role: role))
        let sink = sink
        let formatter = AgentOutputFormatter(spec: agent.output, workingDirectory: directory)
        let emit: @Sendable ([AgentDisplayLine]) throws -> Void = { lines in
            for line in lines {
                try sink.emit(.agentOutput(agentId: agent.id, line: line.text, stream: line.stream, kind: line.kind))
            }
        }
        do {
            let result = try await runner.run(agent, prompt: prompt, workingDirectory: directory) { line in
                try? emit(formatter.live(line))
            }
            try emit(formatter.finish(text: result.text))
            try sink.emit(.agentUsage(.measured(agent: agent, role: role, round: round, usage: result.usage, profiles: profiles)))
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
            return AgentRun(
                text: result.text, raw: result.rawOutput, failure: failure, reason: result.failureMessage,
                transient: TransientAgentError.match(result)
            )
        } catch let error as AgentRunnerError {
            // A stream cut by a timeout can still hold the start of a line.
            if case .streamJSON = agent.output { try? emit(formatter.finish(text: "")) }
            let partial: String
            let failure: String
            switch error {
            case .timedOut(_, let seconds, let output):
                partial = AgentRunner.extractText(from: output, spec: agent.output)
                failure = "timed out after \(seconds) s"
                // The agent worked until it was killed; a cut stream rarely has its usage.
                let usage = TokenUsage.parse(output: output, spec: agent.output)
                try sink.emit(.agentUsage(.measured(agent: agent, role: role, round: round, usage: usage, profiles: profiles)))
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
final class EventSink: @unchecked Sendable {
    private let lock = NSLock()
    private let runId: String
    private let store: RunStore?
    private let continuation: AsyncThrowingStream<RunEvent, Error>.Continuation
    private var recordedCalls: [AgentCall] = []

    init(runId: String, store: RunStore?, continuation: AsyncThrowingStream<RunEvent, Error>.Continuation) {
        self.runId = runId
        self.store = store
        self.continuation = continuation
    }

    func emit(_ event: RunEvent) throws {
        try lock.withLock {
            try store?.append(event, runId: runId)
            if case .agentUsage(let call) = event { recordedCalls.append(call) }
            continuation.yield(event)
        }
    }

    /// The agent calls emitted so far, for `run.json`.
    var calls: [AgentCall] {
        lock.withLock { recordedCalls }
    }
}
