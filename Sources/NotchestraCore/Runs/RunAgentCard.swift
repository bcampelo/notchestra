import Foundation

/// The executor and reviewer cards on top of the run detail (`Janela.dc.html`): which agent, whether
/// it plays now, what it is doing or how its last turn ended, for how long and how fast it prints.
public struct RunAgentCard: Sendable, Equatable {
    public enum State: Sendable, Equatable {
        /// Has not played in this run (or in the selected round).
        case waiting
        /// Plays now, in this round.
        case playing(round: Int)
        /// The executor finished its turn, or the reviewer answered without a verdict yet.
        case finished(round: Int)
        case approved(round: Int)
        case rejected(round: Int)
        case failed(round: Int)
        case cancelled(round: Int)
    }

    public let role: AgentRole
    public let agentId: String
    public let state: State
    /// The last line it printed (a tool, a command, an error or text), while it plays.
    public let lastAction: String?
    /// Seconds of the turn shown (running: until `now`).
    public let elapsed: TimeInterval?
    /// Lines of the turn shown.
    public let lineCount: Int
    /// Lines per second at `now` (0 once it stopped printing).
    public let linesPerSecond: Double

    public var isPlaying: Bool {
        if case .playing = state { return true }
        return false
    }

    /// The card of `role` for the whole run (`round` nil: its last turn) or for one round.
    public static func make(
        _ role: AgentRole, detail: RunDetail, round: Int? = nil, now: Date = Date()
    ) -> RunAgentCard {
        let configured = role == .executor ? detail.record?.config.executor : detail.record?.config.reviewer
        let segment = detail.transcript.segments(round: round).last { $0.role == role }
        let agentId = segment?.agentId ?? configured ?? ""
        guard let segment else {
            return RunAgentCard(role: role, agentId: agentId, state: .waiting, lastAction: nil, elapsed: nil, lineCount: 0, linesPerSecond: 0)
        }
        let step = detail.rounds.first { $0.round == segment.round }.map { role == .executor ? $0.executor : $0.reviewer }
        let state: State = switch step {
        case .running?: segment.isRunning ? .playing(round: segment.round) : .cancelled(round: segment.round)
        case .approved?: .approved(round: segment.round)
        case .rejected?: .rejected(round: segment.round)
        case .failed?: .failed(round: segment.round)
        case .cancelled?: .cancelled(round: segment.round)
        case .succeeded?, .pending?, nil: segment.isRunning ? .playing(round: segment.round) : .finished(round: segment.round)
        }
        let playing = if case .playing = state { true } else { false }
        return RunAgentCard(
            role: role, agentId: agentId, state: state,
            lastAction: playing ? lastAction(segment.lines) : nil,
            elapsed: segment.elapsed(at: now), lineCount: segment.lines.count,
            linesPerSecond: playing ? segment.rate.rate(at: now) : 0
        )
    }

    /// The last non-empty line.
    static func lastAction(_ lines: [RunTranscript.Line]) -> String? {
        for line in lines.reversed() {
            let text = line.text.trimmingCharacters(in: .whitespaces)
            if !text.isEmpty { return text }
        }
        return nil
    }
}
