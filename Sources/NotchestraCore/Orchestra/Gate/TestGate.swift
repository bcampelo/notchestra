import Foundation

/// Runs the project's tests on the integration branch before the final review.
///
/// The command runs in the integration worktree with the same process rules as the agents (login
/// shell PATH, null stdin, process group killed on timeout or cancel) and `CI=1`, so test runners
/// do not wait for input. Afterwards the worktree goes back to its last commit (`reset --hard`,
/// `clean -fd`): what the tests wrote must not get in the way of the next merges. Ignored files
/// (`.build/`, `node_modules/`) stay, so the next run is faster.
public struct TestGate: Sendable {
    public static let defaultTimeoutSeconds = 1_800
    /// Lines kept in `TestGateResult.outputTail`.
    public static let tailLines = 60

    let runner: AgentRunner
    let timeoutSeconds: Int

    public init(runner: AgentRunner = AgentRunner(), timeoutSeconds: Int = TestGate.defaultTimeoutSeconds) {
        self.runner = runner
        self.timeoutSeconds = timeoutSeconds
    }

    public struct Run: Sendable, Equatable {
        public let result: TestGateResult
        /// Everything the command printed, stdout and stderr in the order they came.
        public let output: String
    }

    /// Runs `command` in `directory`. Nil command: `.noTests`. Cancelling kills the tests.
    public func run(
        _ command: TestCommand?, in directory: URL, wave: Int = 0,
        onOutput: (@Sendable (AgentOutputLine) -> Void)? = nil
    ) async throws -> Run {
        guard let command, let program = command.arguments.first else {
            return Run(result: TestGateResult(status: .noTests, wave: wave), output: "")
        }
        let definition = AgentDefinition(
            id: "tests", name: "Tests", executable: program, arguments: Array(command.arguments.dropFirst()),
            timeoutSeconds: timeoutSeconds, environment: ["CI": "1"]
        )
        let lines = LineLog()
        let clock = ContinuousClock()
        let start = clock.now
        var result: TestGateResult
        do {
            let finished = try await runner.run(definition, prompt: "", workingDirectory: directory) { line in
                lines.append(line.text)
                onOutput?(line)
            }
            result = TestGateResult(
                status: finished.exitCode == 0 ? .passed : .failed, command: command, exitCode: finished.exitCode,
                durationSeconds: Self.seconds(clock.now - start), outputTail: lines.tail(Self.tailLines), wave: wave
            )
        } catch let error as AgentRunnerError {
            let detail: String
            switch error {
            case .executableNotFound(let name): detail = "'\(name)' not found in PATH"
            case .launchFailed(_, let reason): detail = reason
            case .timedOut(_, let seconds, _): detail = "timed out after \(seconds) s"
            }
            result = TestGateResult(
                status: .couldNotRun, command: command, durationSeconds: Self.seconds(clock.now - start),
                outputTail: lines.tail(Self.tailLines), detail: detail, wave: wave
            )
        }
        try await clean(directory)
        return Run(result: result, output: lines.all.joined(separator: "\n"))
    }

    /// Back to the last commit, keeping ignored files. Detached so it also runs when cancelled.
    private func clean(_ directory: URL) async throws {
        let git = Git(runner: runner, directory: directory)
        try await Task.detached {
            try await git.run(["reset", "--hard", "--quiet", "HEAD"])
            try await git.run(["clean", "-fdq"])
        }.value
    }

    private static func seconds(_ duration: Duration) -> Double {
        Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18
    }

    private final class LineLog: @unchecked Sendable {
        private let lock = NSLock()
        private var lines: [String] = []
        func append(_ line: String) { lock.withLock { lines.append(line) } }
        var all: [String] { lock.withLock { lines } }
        func tail(_ count: Int) -> [String] { lock.withLock { Array(lines.suffix(count)) } }
    }
}
