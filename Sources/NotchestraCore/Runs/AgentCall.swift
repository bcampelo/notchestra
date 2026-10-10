import Foundation

/// One call of an agent inside a run (or of the maestro inside an orchestra), with what it used.
/// Stored in `run.json` (`RunRecord.calls`) and, for orchestras, per task and for the maestro.
///
/// `usage` is nil when the CLI reports nothing per call (Kiro, Codex, a call cut by a timeout):
/// the call shows as "não medido", without a number.
public struct AgentCall: Codable, Sendable, Equatable {
    public enum CostSource: String, Codable, Sendable {
        /// The CLI said the price (`total_cost_usd` of Claude).
        case reported
        /// Tokens the CLI reported, priced with the agent's profile (`models.json`).
        case profile
    }

    public let agentId: String
    /// Nil for the maestro (planning and final review).
    public let role: AgentRole?
    /// Round of the run; 0 for the maestro's plan, N+1 for the final review after wave N.
    public let round: Int
    public let usage: TokenUsage?
    /// Dollars, when the CLI reported them or the tokens could be priced.
    public let costUSD: Double?
    public let costSource: CostSource?

    public init(
        agentId: String, role: AgentRole?, round: Int, usage: TokenUsage?,
        costUSD: Double? = nil, costSource: CostSource? = nil
    ) {
        self.agentId = agentId
        self.role = role
        self.round = round
        self.usage = usage
        self.costUSD = costUSD
        self.costSource = costUSD == nil ? nil : costSource
    }

    /// The call with its price: what the CLI reported, otherwise the tokens priced with the
    /// agent's profile, otherwise none.
    public static func measured(
        agent: AgentDefinition, role: AgentRole?, round: Int, usage: TokenUsage?, profiles: ModelProfiles
    ) -> AgentCall {
        guard let usage else { return AgentCall(agentId: agent.id, role: role, round: round, usage: nil) }
        if let reported = usage.reportedCostUSD {
            return AgentCall(agentId: agent.id, role: role, round: round, usage: usage, costUSD: reported, costSource: .reported)
        }
        let price = profiles.profile(for: agent).map {
            profiles.cost($0, input: usage.effectiveInputTokens, output: Double(usage.outputTokens))
        }
        return AgentCall(agentId: agent.id, role: role, round: round, usage: usage, costUSD: price, costSource: .profile)
    }

    /// The CLI reported tokens for this call.
    public var isMeasured: Bool { usage != nil }
}
