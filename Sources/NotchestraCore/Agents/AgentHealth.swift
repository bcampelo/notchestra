/// One summary of an agent for the agents list: whether it can be found and what the last test said.
public enum AgentHealth: Sendable, Equatable {
    /// The executable is still being looked up.
    case checking
    case notFound
    /// Found, not tested yet.
    case installed
    case testing
    /// Found and answered the last test.
    case responded
    /// Found, but the last test failed (session expired, timeout…).
    case failed

    /// A test result counts more than the lookup: a test that says "not found" wins over an old lookup.
    public static func resolve(availability: AgentAvailability?, check: AgentCheck.Result?, isTesting: Bool) -> AgentHealth {
        if isTesting { return .testing }
        switch check {
        case .responded: return .responded
        case .notFound: return .notFound
        case .failed, .emptyAnswer, .timedOut, .couldNotStart: return .failed
        case nil: break
        }
        switch availability {
        case nil: return .checking
        case .notFound: return .notFound
        case .installed: return .installed
        }
    }
}
