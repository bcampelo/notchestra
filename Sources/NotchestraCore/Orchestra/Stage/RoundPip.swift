/// One round of a task on its tile, or of a run in the list: 14×4 pt, colored by how the round ended.
public enum RoundPip: Sendable, Equatable {
    case approved
    case rejected
    /// The round being played now.
    case current
    /// The round ended without a verdict: cancelled or interrupted (`idle` grey).
    case stopped
    case upcoming
}

extension RoundPip {
    /// Pips of a run in the list (`Janela.dc.html`): one per round up to `maxRounds`. A run only goes
    /// on after a rejection, so every round before the last one was rejected. The last one follows the
    /// status: approved, current while it runs, stopped when cancelled or interrupted, rejected
    /// otherwise (rejected at the limit, or an agent failed).
    public static func run(status: RunHistory.Status, rounds: Int, maxRounds: Int) -> [RoundPip] {
        let total = max(maxRounds, rounds)
        guard total > 0 else { return [] }
        return (1...total).map { round in
            if round > rounds { return .upcoming }
            if round < rounds { return .rejected }
            switch status {
            case .running: return .current
            case .interrupted, .finished(.cancelled): return .stopped
            case .finished(.approved): return .approved
            case .finished, .failed: return .rejected
            }
        }
    }
}
