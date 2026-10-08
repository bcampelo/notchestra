import Foundation

/// The "Testar" button of the agents page: runs the agent with a short prompt and tells whether it
/// answered, or why not (not installed, session expired, timeout).
///
/// The agent runs in an empty temporary git repository (some CLIs, like `codex exec`, refuse to run
/// outside one), so it cannot touch any project. The folder is removed afterwards.
public enum AgentCheck {
    public static let prompt = "This is a connection test. Reply with the single word OK. Do not use tools and do not create or change files."
    /// The test never waits longer than this, even for agents with a long `timeoutSeconds`.
    public static let timeoutLimit = 120
    /// Longest reply kept.
    static let replyLimit = 200

    public enum Result: Sendable, Equatable {
        /// Exit code 0 and no error flagged in the output. `reply` is the last line of the answer.
        case responded(reply: String, seconds: Double)
        /// Exit code other than 0 or an error in the JSON output. `message` is the reason found in the output.
        case failed(exitCode: Int32, message: String?)
        /// Exit code 0 but nothing on stdout. `message` is what the agent said on stderr, if anything
        /// (agy, for example, explains that headless mode refused a tool it needed).
        case emptyAnswer(message: String?)
        case timedOut(seconds: Int)
        case notFound(executable: String)
        case couldNotStart(reason: String)

        public var succeeded: Bool {
            if case .responded = self { true } else { false }
        }

        /// The failure reads like an expired or missing login, so the page can say how to fix it.
        public var looksLikeLoginProblem: Bool {
            guard case .failed(_, let message?) = self else { return false }
            let text = message.lowercased()
            return AgentCheck.loginHints.contains { text.contains($0) }
        }

        /// The agent answered with nothing because headless mode refused a tool (agy: "a tool required
        /// the \"command\" permission that headless mode cannot prompt for, so it was auto-denied").
        public var looksLikePermissionProblem: Bool {
            guard case .emptyAnswer(let message?) = self else { return false }
            let text = message.lowercased()
            return text.contains("permission") || text.contains("denied")
        }
    }

    static let loginHints = [
        "authenticat", "unauthorized", "not logged in", "log in", "login", "sign in", "expired", "credential", " 401",
    ]

    /// Throws only `CancellationError` (the agent is killed).
    public static func run(
        _ agent: AgentDefinition,
        runner: AgentRunner = AgentRunner(killGracePeriod: .seconds(2))
    ) async throws -> Result {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("notchestra-check-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        _ = try? await Git(runner: runner, directory: directory).run(["init", "-q"])

        let timeout = min(agent.timeoutSeconds, timeoutLimit)
        let test = AgentDefinition(
            id: agent.id, name: agent.name, executable: agent.executable, arguments: agent.arguments,
            output: agent.output, timeoutSeconds: max(timeout, 1), environment: agent.environment
        )
        do {
            return interpret(try await runner.run(test, prompt: prompt, workingDirectory: directory))
        } catch let error as AgentRunnerError {
            switch error {
            case .executableNotFound(let name): return .notFound(executable: name)
            case .launchFailed(_, let reason): return .couldNotStart(reason: reason)
            case .timedOut(_, let seconds, _): return .timedOut(seconds: seconds)
            }
        }
    }

    static func interpret(_ result: AgentResult) -> Result {
        guard !result.failed else {
            return .failed(exitCode: result.exitCode, message: result.failureMessage)
        }
        if result.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return .emptyAnswer(message: result.failureMessage)
        }
        let components = result.duration.components
        let seconds = Double(components.seconds) + Double(components.attoseconds) / 1e18
        return .responded(reply: reply(from: result.text), seconds: seconds)
    }

    /// Last non-empty line of the answer, on one line and shortened.
    static func reply(from text: String) -> String {
        let line = text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .last { !$0.isEmpty } ?? ""
        guard line.count > replyLimit else { return line }
        return String(line.prefix(replyLimit - 1)) + "…"
    }
}
