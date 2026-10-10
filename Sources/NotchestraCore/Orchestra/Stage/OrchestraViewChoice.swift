/// The two views of an orchestra, picked in its header: the stage (Palco, every agent working) and
/// the score (Partitura, the plan as a graph).
///
/// The stage opens while the orchestra runs; the score opens in the approval mode and at the end.
/// What the user picks holds until the orchestra moves to another of those moments.
public struct OrchestraViewChoice: Sendable, Equatable {
    public enum Mode: String, Sendable, Equatable, CaseIterable {
        case stage
        case score
    }

    /// Moments of an orchestra with their own default view.
    enum Moment: Sendable, Equatable {
        case execution, approval, end
    }

    private var picked: Mode?
    private var pickedIn: Moment?

    public init() {}

    /// The view opened by default for the state.
    public static func preferred(for state: OrchestraState) -> Mode {
        moment(of: state) == .execution ? .stage : .score
    }

    public func mode(for state: OrchestraState) -> Mode {
        if let picked, pickedIn == Self.moment(of: state) { return picked }
        return Self.preferred(for: state)
    }

    public mutating func pick(_ mode: Mode, in state: OrchestraState) {
        picked = mode
        pickedIn = Self.moment(of: state)
    }

    static func moment(of state: OrchestraState) -> Moment {
        switch state.phase {
        case .idle, .planning, .running, .testing, .reviewing: .execution
        case .awaitingApproval: .approval
        case .finished: .end
        }
    }
}
