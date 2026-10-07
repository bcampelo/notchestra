import Foundation

/// Final result of one agent execution.
public struct AgentResult: Sendable {
    public let exitCode: Int32
    /// Already extracted according to the agent's `OutputSpec`.
    public let text: String
    /// Exact stdout.
    public let rawOutput: String
    public let duration: Duration

    public init(exitCode: Int32, text: String, rawOutput: String, duration: Duration) {
        self.exitCode = exitCode
        self.text = text
        self.rawOutput = rawOutput
        self.duration = duration
    }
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
