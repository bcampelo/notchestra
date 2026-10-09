/// The "Rodadas" card of the run detail (`Janela.dc.html`): two segments per round up to the limit,
/// executor then reviewer. A segment takes the agent's channel color while it works and after it
/// finished well; the reviewer's turns green or red with the verdict.
public struct RoundTimeline: Sendable, Equatable {
    public enum Segment: Sendable, Equatable {
        /// Not played (yet).
        case empty
        /// In the agent's channel color. `glows` while it plays now.
        case channel(glows: Bool)
        case approved
        case rejected
        /// The agent failed (exit code, timeout, invalid verdict).
        case failed
        /// Cancelled while it played.
        case stopped
    }

    public struct Round: Sendable, Equatable, Identifiable {
        public let number: Int
        public let executor: Segment
        public let reviewer: Segment
        /// The round being played now (amber `R2`).
        public let isCurrent: Bool
        /// Not started: no segment is drawn and it cannot be picked.
        public var isPlayed: Bool { executor != .empty || reviewer != .empty }
        public var id: Int { number }
    }

    public let rounds: [Round]

    public init(rounds: [Round]) {
        self.rounds = rounds
    }

    public init(progress: [RoundProgress], maxRounds: Int, isActive: Bool) {
        let current = isActive ? progress.last?.round : nil
        let total = max(maxRounds, progress.last?.round ?? 0)
        rounds = total > 0 ? (1...total).map { number in
            guard let round = progress.first(where: { $0.round == number }) else {
                return Round(number: number, executor: .empty, reviewer: .empty, isCurrent: false)
            }
            return Round(
                number: number, executor: Self.segment(round.executor), reviewer: Self.segment(round.reviewer),
                isCurrent: number == current
            )
        } : []
    }

    static func segment(_ step: RoundProgress.Step) -> Segment {
        switch step {
        case .pending: .empty
        case .running: .channel(glows: true)
        case .succeeded: .channel(glows: false)
        case .approved: .approved
        case .rejected: .rejected
        case .failed: .failed
        case .cancelled: .stopped
        }
    }
}
