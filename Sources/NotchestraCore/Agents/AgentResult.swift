import Foundation

/// Final result of one agent execution.
public struct AgentResult: Sendable {
    public let exitCode: Int32
    /// Already extracted according to the agent's `OutputSpec`.
    public let text: String
    /// Exact stdout.
    public let rawOutput: String
    public let duration: Duration
    /// Exact stderr (only the last 64 KB are kept).
    public let stderr: String
    /// True when JSON output flagged an error at `OutputSpec.json(errorPath:)`.
    public let reportedError: Bool
    /// One line explaining what went wrong, taken from the output. Meaningful only when `failed`.
    public let failureMessage: String?
    /// Tool calls the CLI refused, read from `OutputSpec.json(permissionDenialsPath:)`.
    public let permissionDenials: [PermissionDenial]
    /// Tokens and cost the CLI reported in its final event. Nil when it reports nothing (text agents).
    public let usage: TokenUsage?

    public init(
        exitCode: Int32,
        text: String,
        rawOutput: String,
        duration: Duration,
        stderr: String = "",
        reportedError: Bool = false,
        failureMessage: String? = nil,
        permissionDenials: [PermissionDenial] = [],
        usage: TokenUsage? = nil
    ) {
        self.exitCode = exitCode
        self.text = text
        self.rawOutput = rawOutput
        self.duration = duration
        self.stderr = stderr
        self.reportedError = reportedError
        self.failureMessage = failureMessage
        self.permissionDenials = permissionDenials
        self.usage = usage
    }

    /// Exit code other than zero, or an error flagged in the JSON output.
    public var failed: Bool { exitCode != 0 || reportedError }
}

/// One line printed by an agent, already without ANSI sequences.
public struct AgentOutputLine: Sendable, Equatable {
    public enum Stream: String, Sendable, Codable { case stdout, stderr }
    public let stream: Stream
    public let text: String

    public init(stream: Stream, text: String) {
        self.stream = stream
        self.text = text
    }
}

/// Element of `AgentRunner.stream`: live lines and then the final result.
public enum AgentRunUpdate: Sendable {
    case output(AgentOutputLine)
    case finished(AgentResult)
}

public enum AgentRunnerError: Error, CustomStringConvertible {
    case executableNotFound(String)
    case launchFailed(executable: String, reason: String)
    case timedOut(agentId: String, seconds: Int, partialOutput: String)

    public var description: String {
        switch self {
        case .executableNotFound(let name):
            "Executable '\(name)' not found in PATH. Is it installed?"
        case .launchFailed(let executable, let reason):
            "Could not start '\(executable)': \(reason)"
        case .timedOut(let agentId, let seconds, _):
            "Agent '\(agentId)' timed out after \(seconds) s."
        }
    }
}
