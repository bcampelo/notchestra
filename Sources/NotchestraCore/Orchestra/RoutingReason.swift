/// Why the router picked a task's agents. Structured, so the app can say it in Portuguese; the
/// `description` is the English text for the CLI.
public struct RoutingReason: Codable, Sendable, Equatable {
    public enum Source: String, Codable, Sendable {
        /// The maestro suggested this agent and the policy allows it.
        case maestro
        /// First available agent of the policy for the task's kind and complexity.
        case policy
        /// Chosen by the user while editing the plan.
        case user
    }

    /// Why an agent was passed over.
    public enum SkipReason: Codable, Sendable, Equatable {
        case notInCatalog
        case notInstalled
        case failedLastCheck
        case overQuota(percent: Int, window: UsageWindow.Span)
        /// Already has this many tasks that may run at the same time.
        case atLimit(Int)
        case sameAsExecutor
        /// Suggested by the maestro, but not an executor in the policy.
        case notAnExecutor
        /// Excluded by the caller (for example, the agent that just failed the task).
        case excluded
    }

    public struct Skip: Codable, Sendable, Equatable {
        public let agentId: String
        public let reason: SkipReason

        public init(agentId: String, reason: SkipReason) {
            self.agentId = agentId
            self.reason = reason
        }
    }

    public var executorSource: Source?
    public var reviewerSource: Source?
    /// The reviewer is of another model family than the executor.
    public var reviewerOtherFamily: Bool
    /// The executor was picked even though it is at its limit (every candidate was).
    public var overLimit: Bool
    public var skipped: [Skip]

    public init(
        executorSource: Source? = nil, reviewerSource: Source? = nil, reviewerOtherFamily: Bool = false,
        overLimit: Bool = false, skipped: [Skip] = []
    ) {
        self.executorSource = executorSource
        self.reviewerSource = reviewerSource
        self.reviewerOtherFamily = reviewerOtherFamily
        self.overLimit = overLimit
        self.skipped = skipped
    }
}

extension RoutingReason: CustomStringConvertible {
    public var description: String {
        var parts: [String] = []
        switch executorSource {
        case .maestro: parts.append("Executor suggested by the maestro.")
        case .policy: parts.append("Executor from routing.json for this kind and complexity.")
        case .user: parts.append("Executor chosen by you.")
        case nil: parts.append("No executor available.")
        }
        switch reviewerSource {
        case .user: parts.append("Reviewer chosen by you.")
        case nil: parts.append("No reviewer available.")
        case .policy, .maestro:
            parts.append(reviewerOtherFamily ? "Reviewer from another model family." : "Reviewer from the same model family (no other was available).")
        }
        if overLimit { parts.append("Every executor was at its limit; this task waits for a free slot.") }
        if !skipped.isEmpty {
            parts.append("Skipped: " + skipped.map { "\($0.agentId) (\($0.reason.text))" }.joined(separator: ", ") + ".")
        }
        return parts.joined(separator: " ")
    }
}

extension RoutingReason.SkipReason {
    var text: String {
        switch self {
        case .notInCatalog: "not in agents.json"
        case .notInstalled: "not installed"
        case .failedLastCheck: "failed its last test"
        case .overQuota(let percent, let window): "\(percent)% of its \(window.rawValue) quota used"
        case .atLimit(let count): "already has \(count) task(s) at the same time"
        case .sameAsExecutor: "same as the executor"
        case .notAnExecutor: "not an executor in routing.json"
        case .excluded: "excluded"
        }
    }
}
