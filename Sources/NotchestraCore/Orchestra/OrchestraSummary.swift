import Foundation

/// The card at the end of an orchestra: tasks, time, estimated and real cost, problems the
/// reviewers caught, the tests, and what the same work would have cost with only the priciest
/// model used. Shared by the app (summary card), the CLI and the pull request body.
public struct OrchestraSummary: Sendable, Equatable {
    /// \"Só com Opus custaria US$ 4,10\".
    public struct PriciestComparison: Sendable, Equatable {
        /// The priciest agent used (by `ModelProfiles.unitCost`).
        public var agentId: String
        /// \"Opus\", the profile's label.
        public var label: String
        /// Every task and maestro call at that agent's prices.
        public var priciestUSD: Double
        /// What the orchestra cost: the real price of measured calls, the estimate of the rest.
        public var actualUSD: Double
        /// Some parts were not measured (Kiro, Codex): their tokens and price are the estimates.
        public var usesEstimates: Bool

        /// 0.62 for \"62% menos\". 0 when the orchestra already cost as much (only the priciest model).
        public var saving: Double {
            guard priciestUSD > 0 else { return 0 }
            return max(0, 1 - actualUSD / priciestUSD)
        }

        /// Less than half a percent: not worth showing as a gain.
        public var isMeaningful: Bool { saving >= 0.005 }
    }

    public var request: String
    public var outcome: OrchestraOutcome?
    public var merged: Int
    public var skipped: Int
    /// Tasks of the plan and of the waves.
    public var total: Int
    public var waves: Int
    public var durationSeconds: Double
    public var estimatedUSD: Double?
    public var real: CallTotals
    /// Issues raised by the task reviewers in rounds they rejected.
    public var caughtByReviewers: Int
    /// Rounds the task reviewers rejected.
    public var rejectedRounds: Int
    /// Issues of the final reviews that rejected.
    public var caughtByFinalReview: Int
    public var tests: TestGateResult?
    public var priciest: PriciestComparison?
    /// Agents that played (executors and reviewers of the tasks, then the maestro), in plan order.
    public var agents: [String]

    public var caughtTotal: Int { caughtByReviewers + caughtByFinalReview }

    public static func make(
        state: OrchestraState, catalog: AgentCatalog, profiles: ModelProfiles, now: Date = Date()
    ) -> OrchestraSummary {
        let tasks = state.orderedTasks
        let progress = tasks.map { state.progress(of: $0.id) }
        let costs = state.costSummary
        var agents: [String] = []
        for task in tasks {
            for id in [task.executor, task.reviewer].compactMap({ $0 }) where !agents.contains(id) { agents.append(id) }
        }
        if let maestro = state.maestro, !agents.contains(maestro) { agents.append(maestro) }
        let finalIssues = state.finalVerdicts.values.filter { !$0.approved }.map { max(1, $0.issues.count) }.reduce(0, +)
        return OrchestraSummary(
            request: state.request, outcome: state.outcome,
            merged: progress.filter { $0.status == .merged }.count,
            skipped: progress.filter { $0.status == .skipped }.count,
            total: tasks.count, waves: tasks.map { state.progress(of: $0.id).wave }.max() ?? 0,
            durationSeconds: state.elapsed(now: now), estimatedUSD: costs.estimatedUSD, real: costs.real,
            caughtByReviewers: progress.map(\.caughtIssues).reduce(0, +),
            rejectedRounds: progress.map(\.rejectedRounds).reduce(0, +),
            caughtByFinalReview: finalIssues, tests: state.lastTestResult,
            priciest: comparison(state: state, catalog: catalog, profiles: profiles, agents: agents),
            agents: agents
        )
    }

    /// Every part of the work priced at the priciest agent used. A part is one role of one task
    /// (its measured tokens when every call of that role was measured, the plan's estimate
    /// otherwise) or one measured maestro call. Nil without any profile or any part.
    static func comparison(
        state: OrchestraState, catalog: AgentCatalog, profiles: ModelProfiles, agents: [String]
    ) -> PriciestComparison? {
        func profile(_ id: String) -> ModelProfile? {
            catalog.agents.first { $0.id == id }.flatMap(profiles.profile(for:))
        }
        let priced = agents.compactMap { id in profile(id).map { (id, $0) } }
        guard let (priciestId, priciestProfile) = priced.max(by: { profiles.unitCost($0.1) < profiles.unitCost($1.1) })
        else { return nil }

        var priciest = 0.0
        var actual = 0.0
        var usesEstimates = false
        var parts = 0
        for task in state.orderedTasks {
            let calls = state.progress(of: task.id).calls
            for role in [AgentRole.executor, .reviewer] {
                let mine = calls.filter { $0.role == role }
                let estimate = role == .executor ? task.estimate?.executor : task.estimate?.reviewer
                if !mine.isEmpty, mine.allSatisfy(\.isMeasured) {
                    let totals = CallTotals(mine)
                    priciest += profiles.cost(priciestProfile, input: totals.effectiveInputTokens, output: Double(totals.outputTokens))
                    if let cost = totals.costUSD, totals.unpricedCalls == 0 {
                        actual += cost
                    } else if let agent = mine.first?.agentId, let own = profile(agent) {
                        actual += profiles.cost(own, input: totals.effectiveInputTokens, output: Double(totals.outputTokens))
                    } else {
                        continue
                    }
                    parts += 1
                } else if let estimate, let cost = estimate.costUSD {
                    priciest += profiles.cost(priciestProfile, input: estimate.tokens.input, output: estimate.tokens.output)
                    actual += cost
                    usesEstimates = true
                    parts += 1
                }
            }
        }
        for call in state.maestroCalls {
            guard let usage = call.usage else { continue }
            let output = Double(usage.outputTokens)
            priciest += profiles.cost(priciestProfile, input: usage.effectiveInputTokens, output: output)
            if let cost = call.costUSD {
                actual += cost
            } else if let own = profile(call.agentId) {
                actual += profiles.cost(own, input: usage.effectiveInputTokens, output: output)
            }
            parts += 1
        }
        guard parts > 0 else { return nil }
        return PriciestComparison(
            agentId: priciestId, label: priciestProfile.label, priciestUSD: priciest, actualUSD: actual,
            usesEstimates: usesEstimates
        )
    }
}
