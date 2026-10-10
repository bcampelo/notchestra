import Foundation

/// Every line printed by every agent of a run, split in segments (one per agent execution).
/// `RunState` keeps only the last lines; this keeps all of them, for the terminal view.
///
/// A segment is one agent execution in one round. The reviewer can run twice in a round when its first
/// answer had no valid verdict (`attempt` 2).
public struct RunTranscript: Sendable, Equatable {
    public struct Line: Sendable, Equatable {
        public let stream: AgentOutputLine.Stream
        public let text: String
        public let kind: AgentDisplayLine.Kind

        public init(stream: AgentOutputLine.Stream, text: String, kind: AgentDisplayLine.Kind = .text) {
            self.stream = stream
            self.text = text
            self.kind = kind
        }
    }

    public struct Segment: Sendable, Equatable, Identifiable {
        /// Position in `segments`; stable for the whole run.
        public let id: Int
        public let round: Int
        public let agentId: String
        public let role: AgentRole
        /// 1 for the first execution of this role in the round, 2 for the reviewer retry.
        public let attempt: Int
        public internal(set) var lines: [Line] = []
        public internal(set) var exitCode: Int32?
        public internal(set) var duration: Duration?
        /// Started and not finished yet.
        public internal(set) var isRunning = true
        /// When `agentStarted` arrived. Nil for transcripts built without dates.
        public internal(set) var startedAt: Date?
        /// Lines per second while it prints (the meter of the agent card).
        public internal(set) var rate = LineRate()

        /// Seconds it took (finished) or has taken so far (running, at `now`).
        public func elapsed(at now: Date) -> TimeInterval? {
            if let duration { return Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18 }
            guard let startedAt else { return nil }
            return max(0, now.timeIntervalSince(startedAt))
        }
    }

    public private(set) var segments: [Segment] = []
    /// Total lines in all segments. Lets a view know cheaply that something was appended.
    public private(set) var lineCount = 0
    private var round = 0

    public init() {}

    public mutating func apply(_ event: RunEvent, at date: Date = Date()) {
        switch event {
        case .roundStarted(let round, _):
            self.round = round
        case .agentStarted(let agentId, let role):
            let attempt = segments.filter { $0.round == round && $0.role == role }.count + 1
            var segment = Segment(id: segments.count, round: round, agentId: agentId, role: role, attempt: attempt)
            segment.startedAt = date
            segments.append(segment)
        case .agentOutput(let agentId, let line, let stream, let kind):
            guard let index = segments.lastIndex(where: { $0.agentId == agentId && $0.isRunning }) else { return }
            segments[index].lines.append(Line(stream: stream, text: line, kind: kind))
            segments[index].rate.record(at: date)
            lineCount += 1
        case .agentFinished(let agentId, let exitCode, let duration):
            guard let index = segments.lastIndex(where: { $0.agentId == agentId && $0.isRunning }) else { return }
            segments[index].exitCode = exitCode
            segments[index].duration = duration
            segments[index].isRunning = false
        case .runFinished:
            // Timeouts and cancellation end the agent without `agentFinished`.
            for index in segments.indices where segments[index].isRunning { segments[index].isRunning = false }
        case .runStarted, .verdict, .warning, .agentUsage:
            break
        }
    }

    /// Marks every running segment as stopped (the workflow threw).
    public mutating func stopAll() {
        for index in segments.indices where segments[index].isRunning { segments[index].isRunning = false }
    }

    /// Segments of one round, or all of them when `round` is nil.
    public func segments(round: Int?) -> [Segment] {
        guard let round else { return segments }
        return segments.filter { $0.round == round }
    }

    /// Lines filtered by round and/or agent, in the order they were printed.
    public func lines(round: Int? = nil, agentId: String? = nil) -> [Line] {
        segments
            .filter { round == nil || $0.round == round }
            .filter { agentId == nil || $0.agentId == agentId }
            .flatMap(\.lines)
    }
}
