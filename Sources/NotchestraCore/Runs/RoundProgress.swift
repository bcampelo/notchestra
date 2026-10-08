/// What happened in one round, for the timeline: executor and reviewer states, verdict and warnings.
public struct RoundProgress: Sendable, Equatable, Identifiable {
    public enum Step: Sendable, Equatable {
        /// Not started (yet, or never because the run ended before).
        case pending
        case running
        /// Finished without error. For the reviewer: answered, verdict not seen yet.
        case succeeded
        case failed
        case approved
        case rejected
        case cancelled
    }

    public let round: Int
    public internal(set) var executor: Step = .pending
    public internal(set) var reviewer: Step = .pending
    public internal(set) var verdict: Verdict?
    public internal(set) var warnings: [RunWarning] = []

    public var id: Int { round }

    public init(round: Int) {
        self.round = round
    }

    func step(_ role: AgentRole) -> Step {
        role == .executor ? executor : reviewer
    }

    mutating func set(_ role: AgentRole, _ step: Step) {
        if role == .executor { executor = step } else { reviewer = step }
    }
}
