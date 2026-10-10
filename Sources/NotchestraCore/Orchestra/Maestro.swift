import Foundation

/// The planning agent. Asks for a score and retries once when the block is missing, broken or
/// describes a plan that cannot run. Runs in the project folder between `WorkspaceGuard` snapshots:
/// the maestro must not change the project, and anything it changes is undone.
public struct Maestro: Sendable {
    public let agent: AgentDefinition
    let runner: AgentRunner
    /// Tool folders (`.claude-flow/`) the guard does not check or undo.
    let ignoredPaths: IgnoredPaths

    public init(agent: AgentDefinition, runner: AgentRunner = AgentRunner(), ignoredPaths: IgnoredPaths = .standard) {
        self.agent = agent
        self.runner = runner
        self.ignoredPaths = ignoredPaths
    }

    /// One call to the maestro, kept for the logs.
    public struct Attempt: Sendable, Equatable {
        public let prompt: String
        public let text: String
        public let raw: String?
        /// Tokens and cost the CLI reported (nil when it reports nothing).
        public var usage: TokenUsage? = nil
        /// The agent ran (false when it could not start, so the call cost nothing).
        public var launched = true
    }

    public enum Outcome: Sendable, Equatable {
        case score(Score)
        /// The agent failed (exit != 0, timeout, not found, empty answer, changed files).
        case failed(String)
        /// No valid block even after the retry.
        case invalid(String)
    }

    public struct Result: Sendable, Equatable {
        public let outcome: Outcome
        public let attempts: [Attempt]
    }

    /// Plans `request`. `onOutput` gets the maestro's live output (stderr and text agents' stdout).
    public func plan(
        request: String, directory: URL, context: ProjectContext, agents: [AgentDefinition],
        onOutput: (@Sendable (AgentOutputLine) -> Void)? = nil
    ) async throws -> Result {
        let prompt = MaestroPrompts.plan(
            request: request, workingDirectory: directory.path, context: context, agents: agents
        )
        let result = try await ask(
            prompt: prompt, directory: directory, label: "Maestro '\(agent.id)'", what: "a valid score",
            onOutput: onOutput,
            parse: { text -> Swift.Result<Score, ScoreParser.ParseError> in
                do throws(ScoreParser.ParseError) {
                    return .success(try ScoreParser.parse(text, request: request))
                } catch {
                    return .failure(error)
                }
            },
            retry: { MaestroPrompts.planRetry(original: prompt, error: $0) }
        )
        switch result.0 {
        case .value(let score): return Result(outcome: .score(score), attempts: result.1)
        case .failed(let detail): return Result(outcome: .failed(detail), attempts: result.1)
        case .invalid(let detail): return Result(outcome: .invalid(detail), attempts: result.1)
        }
    }

    public enum ReviewOutcome: Sendable, Equatable {
        case verdict(Verdict)
        case failed(String)
        case invalid(String)
    }

    /// The final review: the request and the whole diff, answered with a verdict. Runs in the
    /// integration worktree, so the maestro can build and run the tests.
    public func review(
        request: String, directory: URL, baseCommit: String, tasks: [ScoreTask], skipped: [String],
        diff: String, wave: Int, tests: TestGateResult? = nil, onOutput: (@Sendable (AgentOutputLine) -> Void)? = nil
    ) async throws -> (outcome: ReviewOutcome, attempts: [Attempt]) {
        let prompt = MaestroPrompts.finalReview(
            request: request, workingDirectory: directory.path, baseCommit: baseCommit, tasks: tasks,
            skipped: skipped, diff: diff, wave: wave, tests: tests
        )
        let (answer, attempts) = try await ask(
            prompt: prompt, directory: directory, label: "Maestro '\(agent.id)'", what: "a valid verdict",
            onOutput: onOutput,
            parse: { text -> Swift.Result<Verdict, VerdictParser.ParseError> in
                do throws(VerdictParser.ParseError) {
                    return .success(try VerdictParser.parse(text))
                } catch {
                    return .failure(error)
                }
            },
            retry: { ReviewLoopPrompts.reviewerRetry(original: prompt, error: $0) }
        )
        switch answer {
        case .value(let verdict): return (.verdict(verdict), attempts)
        case .failed(let detail): return (.failed(detail), attempts)
        case .invalid(let detail): return (.invalid(detail), attempts)
        }
    }

    enum Answer<T: Sendable>: Sendable {
        case value(T)
        case failed(String)
        case invalid(String)
    }

    /// Runs the maestro with one retry when `parse` fails. Shared by planning and the final review.
    func ask<T: Sendable, E: Error & CustomStringConvertible>(
        prompt: String, directory: URL, label: String, what: String,
        onOutput: (@Sendable (AgentOutputLine) -> Void)?,
        parse: (String) -> Swift.Result<T, E>,
        retry: (E) -> String
    ) async throws -> (Answer<T>, [Attempt]) {
        var attempts: [Attempt] = []
        var current = prompt
        var lastError: E?
        for attempt in 1...2 {
            let run = try await guardedRun(current, directory: directory, onOutput: onOutput)
            attempts.append(Attempt(prompt: current, text: run.text, raw: run.raw, usage: run.usage, launched: run.launched))
            if let failure = run.failure {
                return (.failed("\(label) \(failure)"), attempts)
            }
            if run.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return (.failed("\(label) answered with nothing" + (run.reason.map { ": \($0)" } ?? ".")), attempts)
            }
            switch parse(run.text) {
            case .success(let value): return (.value(value), attempts)
            case .failure(let error):
                lastError = error
                if attempt == 1 { current = retry(error) }
            }
        }
        return (.invalid("\(label) did not return \(what), even after a retry: \(lastError.map(\.description) ?? "")"), attempts)
    }

    private struct Run {
        let text: String
        let raw: String?
        let failure: String?
        let reason: String?
        var usage: TokenUsage? = nil
        var launched = true
    }

    private func guardedRun(
        _ prompt: String, directory: URL, onOutput: (@Sendable (AgentOutputLine) -> Void)?
    ) async throws -> Run {
        let workspace = WorkspaceGuard(git: Git(runner: runner, directory: directory), ignored: ignoredPaths)
        let snapshot = try await workspace.snapshot()
        let run: Run
        do {
            run = try await runOnce(prompt, directory: directory, onOutput: onOutput)
        } catch {
            if let snapshot { _ = try? await Task.detached { try await workspace.restore(snapshot) }.value }
            throw error
        }
        guard let snapshot else { return run }
        let report = try await Task.detached { try await workspace.restore(snapshot) }.value
        if report.isClean { return run }
        let paths = report.changes.map { "\($0.path) (\($0.kind.rawValue))" }
        let what = paths.isEmpty ? "moved HEAD or changed the index" : "changed files: " + paths.joined(separator: ", ")
        return Run(text: run.text, raw: run.raw, failure: "\(what). Its changes were undone.", reason: nil, usage: run.usage)
    }

    private func runOnce(
        _ prompt: String, directory: URL, onOutput: (@Sendable (AgentOutputLine) -> Void)?
    ) async throws -> Run {
        // Same lines as a task's agent (`AgentOutputFormatter`); the maestro's events carry only the text.
        let formatter = AgentOutputFormatter(spec: agent.output, workingDirectory: directory)
        let show: @Sendable ([AgentDisplayLine]) -> Void = { lines in
            for line in lines { onOutput?(AgentOutputLine(stream: line.stream, text: line.text)) }
        }
        do {
            let result = try await runner.run(agent, prompt: prompt, workingDirectory: directory) { line in
                show(formatter.live(line))
            }
            show(formatter.finish(text: result.text))
            var failure: String?
            if result.failed {
                let base = result.exitCode != 0 ? "exited with code \(result.exitCode)" : "reported an error"
                failure = base + (result.failureMessage.map { ": \($0)" } ?? ".")
            }
            return Run(text: result.text, raw: result.rawOutput, failure: failure, reason: result.failureMessage, usage: result.usage)
        } catch let error as AgentRunnerError {
            let failure: String
            var usage: TokenUsage?
            var launched = false
            switch error {
            case .timedOut(_, let seconds, let output):
                failure = "timed out after \(seconds) s."
                usage = TokenUsage.parse(output: output, spec: agent.output)
                launched = true
            case .executableNotFound(let name): failure = "could not start: '\(name)' not found in PATH."
            case .launchFailed(_, let reason): failure = "could not start: \(reason)."
            }
            return Run(text: "", raw: nil, failure: failure, reason: nil, usage: usage, launched: launched)
        }
    }
}
