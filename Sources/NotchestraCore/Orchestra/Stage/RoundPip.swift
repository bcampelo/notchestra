/// One round of a task on its tile: 14×4 pt, colored by how the round ended.
public enum RoundPip: Sendable, Equatable {
    case approved
    case rejected
    /// The round being played now.
    case current
    case upcoming
}
