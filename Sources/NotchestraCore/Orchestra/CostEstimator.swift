/// Estimates the cost of tasks: tokens by role, kind and complexity (the real average from the
/// history when there is one, the defaults otherwise) times the agent's profile prices.
public struct CostEstimator: Sendable {
    public let catalog: AgentCatalog
    public let profiles: ModelProfiles
    public let history: RoutingHistory

    public init(catalog: AgentCatalog, profiles: ModelProfiles, history: RoutingHistory = .empty) {
        self.catalog = catalog
        self.profiles = profiles
        self.history = history
    }

    public func part(agentId: String, role: AgentRole, kind: TaskKind, complexity: Int) -> TaskEstimate.Part {
        let (tokens, source) = history.tokenEstimate(agentId: agentId, role: role, kind: kind, complexity: complexity)
        let price = catalog.agents.first { $0.id == agentId }
            .flatMap(profiles.profile(for:))
            .map { profiles.cost($0, input: tokens.input, output: tokens.output) }
        return TaskEstimate.Part(agentId: agentId, role: role, tokens: tokens, source: source, costUSD: price)
    }

    /// Dollars `agentId` is expected to cost in `role` on a task of this kind and complexity.
    public func cost(agentId: String, role: AgentRole, kind: TaskKind, complexity: Int) -> Double? {
        part(agentId: agentId, role: role, kind: kind, complexity: complexity).costUSD
    }

    /// The estimate of a task with its current executor and reviewer. Nil when it has neither.
    public func estimate(_ task: ScoreTask) -> TaskEstimate? {
        let executor = task.executor.map { part(agentId: $0, role: .executor, kind: task.kind, complexity: task.complexity) }
        let reviewer = task.reviewer.map { part(agentId: $0, role: .reviewer, kind: task.kind, complexity: task.complexity) }
        guard executor != nil || reviewer != nil else { return nil }
        return TaskEstimate(executor: executor, reviewer: reviewer)
    }

    /// The score with the estimate of every task brought up to date.
    public func estimated(_ score: Score) -> Score {
        var score = score
        for index in score.tasks.indices {
            score.tasks[index].estimate = estimate(score.tasks[index])
        }
        return score
    }
}
