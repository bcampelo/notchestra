/// What a task is expected to cost before the plan is approved: tokens of the executor and of the
/// reviewer for the whole task, priced with their profiles. Stored in the task (`ScoreTask.estimate`)
/// so the plan, the record and the final summary show the same number.
public struct TaskEstimate: Codable, Sendable, Equatable {
    public struct Part: Codable, Sendable, Equatable {
        public var agentId: String
        public var role: AgentRole
        public var tokens: TokenEstimate
        public var source: TokenEstimate.Source
        /// Nil when the agent has no profile (no price to multiply by).
        public var costUSD: Double?

        public init(agentId: String, role: AgentRole, tokens: TokenEstimate, source: TokenEstimate.Source, costUSD: Double?) {
            self.agentId = agentId
            self.role = role
            self.tokens = tokens
            self.source = source
            self.costUSD = costUSD
        }
    }

    public var executor: Part?
    public var reviewer: Part?

    public init(executor: Part? = nil, reviewer: Part? = nil) {
        self.executor = executor
        self.reviewer = reviewer
    }

    public var parts: [Part] { [executor, reviewer].compactMap { $0 } }

    /// Dollars of the parts that have a price. Nil when none has.
    public var costUSD: Double? {
        let prices = parts.compactMap(\.costUSD)
        return prices.isEmpty ? nil : prices.reduce(0, +)
    }

    /// Every part has a price.
    public var isComplete: Bool { !parts.isEmpty && parts.allSatisfy { $0.costUSD != nil } }
}
