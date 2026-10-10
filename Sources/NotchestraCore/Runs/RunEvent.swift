import Foundation

public enum AgentRole: String, Codable, Sendable {
    case executor, reviewer
}

public enum RunOutcome: String, Codable, Sendable, CaseIterable {
    case approved
    case maxRoundsReached
    case executorFailed
    case reviewerFailed
    case invalidVerdict
    case cancelled
}

/// Everything a UI needs to follow a run. Emitted by workflows, stored in `events.jsonl`.
public enum RunEvent: Sendable, Equatable {
    case runStarted(runId: String, workflow: String)
    case roundStarted(round: Int, maxRounds: Int)
    case agentStarted(agentId: String, role: AgentRole)
    /// One line printed by the agent, already formatted for display (`AgentOutputFormatter`). `stream` is
    /// stored only for stderr and `kind` only when it is not text (older logs have neither: stdout text).
    case agentOutput(agentId: String, line: String, stream: AgentOutputLine.Stream = .stdout, kind: AgentDisplayLine.Kind = .text)
    case agentFinished(agentId: String, exitCode: Int32, duration: Duration)
    /// What one agent call used (tokens and dollars, or nothing when the CLI reports nothing).
    /// Sent right before the `agentFinished` of that call; also for a call cut by a timeout.
    case agentUsage(AgentCall)
    case verdict(round: Int, Verdict)
    /// Not a failure, but worth showing (refused tool calls, a round without changes).
    case warning(RunWarning)
    case runFinished(RunOutcome)
}

extension RunEvent: Codable {
    private enum CodingKeys: String, CodingKey {
        case type, runId, workflow, round, maxRounds, agentId, role, line, exitCode, durationSeconds, verdict, outcome, stream, warning, kind, call
    }

    private enum Kind: String, Codable {
        case runStarted, roundStarted, agentStarted, agentOutput, agentFinished, agentUsage, verdict, warning, runFinished
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .runStarted(let runId, let workflow):
            try c.encode(Kind.runStarted, forKey: .type)
            try c.encode(runId, forKey: .runId)
            try c.encode(workflow, forKey: .workflow)
        case .roundStarted(let round, let maxRounds):
            try c.encode(Kind.roundStarted, forKey: .type)
            try c.encode(round, forKey: .round)
            try c.encode(maxRounds, forKey: .maxRounds)
        case .agentStarted(let agentId, let role):
            try c.encode(Kind.agentStarted, forKey: .type)
            try c.encode(agentId, forKey: .agentId)
            try c.encode(role, forKey: .role)
        case .agentOutput(let agentId, let line, let stream, let kind):
            try c.encode(Kind.agentOutput, forKey: .type)
            try c.encode(agentId, forKey: .agentId)
            try c.encode(line, forKey: .line)
            if stream != .stdout { try c.encode(stream, forKey: .stream) }
            if kind != .text { try c.encode(kind, forKey: .kind) }
        case .agentFinished(let agentId, let exitCode, let duration):
            try c.encode(Kind.agentFinished, forKey: .type)
            try c.encode(agentId, forKey: .agentId)
            try c.encode(exitCode, forKey: .exitCode)
            try c.encode(duration.seconds, forKey: .durationSeconds)
        case .agentUsage(let call):
            try c.encode(Kind.agentUsage, forKey: .type)
            try c.encode(call, forKey: .call)
        case .verdict(let round, let verdict):
            try c.encode(Kind.verdict, forKey: .type)
            try c.encode(round, forKey: .round)
            try c.encode(verdict, forKey: .verdict)
        case .warning(let warning):
            try c.encode(Kind.warning, forKey: .type)
            try c.encode(warning, forKey: .warning)
        case .runFinished(let outcome):
            try c.encode(Kind.runFinished, forKey: .type)
            try c.encode(outcome, forKey: .outcome)
        }
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        switch try c.decode(Kind.self, forKey: .type) {
        case .runStarted:
            self = .runStarted(runId: try c.decode(String.self, forKey: .runId),
                               workflow: try c.decode(String.self, forKey: .workflow))
        case .roundStarted:
            self = .roundStarted(round: try c.decode(Int.self, forKey: .round),
                                 maxRounds: try c.decode(Int.self, forKey: .maxRounds))
        case .agentStarted:
            self = .agentStarted(agentId: try c.decode(String.self, forKey: .agentId),
                                 role: try c.decode(AgentRole.self, forKey: .role))
        case .agentOutput:
            self = .agentOutput(agentId: try c.decode(String.self, forKey: .agentId),
                                line: try c.decode(String.self, forKey: .line),
                                stream: try c.decodeIfPresent(AgentOutputLine.Stream.self, forKey: .stream) ?? .stdout,
                                kind: (try? c.decodeIfPresent(AgentDisplayLine.Kind.self, forKey: .kind)) ?? .text)
        case .agentFinished:
            self = .agentFinished(agentId: try c.decode(String.self, forKey: .agentId),
                                  exitCode: try c.decode(Int32.self, forKey: .exitCode),
                                  duration: .milliseconds(Int64((try c.decode(Double.self, forKey: .durationSeconds) * 1000).rounded())))
        case .agentUsage:
            self = .agentUsage(try c.decode(AgentCall.self, forKey: .call))
        case .verdict:
            self = .verdict(round: try c.decode(Int.self, forKey: .round),
                            try c.decode(Verdict.self, forKey: .verdict))
        case .warning:
            self = .warning(try c.decode(RunWarning.self, forKey: .warning))
        case .runFinished:
            self = .runFinished(try c.decode(RunOutcome.self, forKey: .outcome))
        }
    }
}

/// A `RunEvent` with the time it happened, as stored in `events.jsonl`.
public struct StoredEvent: Codable, Sendable, Equatable {
    public let at: Date
    public let event: RunEvent

    public init(at: Date, event: RunEvent) {
        self.at = at
        self.event = event
    }

    private enum CodingKeys: String, CodingKey { case at }

    // Flat layout: {"at": ..., "type": ..., ...event fields}
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(at, forKey: .at)
        try event.encode(to: encoder)
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        at = try c.decode(Date.self, forKey: .at)
        event = try RunEvent(from: decoder)
    }
}

extension Duration {
    /// Duration as fractional seconds, for logs and JSON.
    public var seconds: Double {
        Double(components.seconds) + Double(components.attoseconds) / 1e18
    }
}
