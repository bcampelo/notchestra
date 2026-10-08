import Foundation

/// What the router knows about one agent right now.
public struct AgentStatus: Sendable, Equatable {
    /// Nil when not checked (counts as installed).
    public var isInstalled: Bool?
    public var failedLastCheck: Bool
    public var usage: UsageSnapshot?

    public init(isInstalled: Bool? = nil, failedLastCheck: Bool = false, usage: UsageSnapshot? = nil) {
        self.isInstalled = isInstalled
        self.failedLastCheck = failedLastCheck
        self.usage = usage
    }
}

/// Picks executor and reviewer of each task from the policy, skipping agents that cannot work now.
///
/// Rules, in order:
/// 1. The agent must be in agents.json, installed, not failing its last test and below the quota limit.
/// 2. Executor: the maestro's suggestion if the policy lists it as an executor, otherwise the first
///    candidate for the task's kind and complexity. Agents that already have their limit of tasks
///    that may run at the same time go to the end of the line.
/// 3. Reviewer: never the executor; first candidate of another model family, otherwise the first
///    candidate left.
public struct Router: Sendable {
    public let policy: RoutingPolicy
    public let catalog: AgentCatalog
    public let statuses: [String: AgentStatus]
    public let now: Date

    public init(policy: RoutingPolicy, catalog: AgentCatalog, statuses: [String: AgentStatus] = [:], now: Date = Date()) {
        self.policy = policy
        self.catalog = catalog
        self.statuses = statuses
        self.now = now
    }

    public struct Decision: Sendable, Equatable {
        public let executor: String?
        public let reviewer: String?
        public let reason: RoutingReason
    }

    /// Why the agent cannot be used now, or nil when it can.
    public func unavailability(of agentId: String) -> RoutingReason.SkipReason? {
        guard catalog.agents.contains(where: { $0.id == agentId }) else { return .notInCatalog }
        let status = statuses[agentId] ?? AgentStatus()
        if status.isInstalled == false { return .notInstalled }
        if status.failedLastCheck { return .failedLastCheck }
        if let usage = status.usage,
           let window = usage.windowsOverLimit(now: now, threshold: policy.quotaLimitPercent).first {
            return .overQuota(percent: Int(window.currentPercent(now: now).rounded()), window: window.span)
        }
        return nil
    }

    /// Routes one task. `busy` counts the tasks each agent already has that may run at the same
    /// time as this one. `excluding` removes agents (the one that just failed the task).
    public func route(_ task: ScoreTask, busy: [String: Int] = [:], excluding: Set<String> = []) -> Decision {
        var skipped: [RoutingReason.Skip] = []
        func skip(_ id: String, _ why: RoutingReason.SkipReason) {
            if !skipped.contains(where: { $0.agentId == id }) { skipped.append(.init(agentId: id, reason: why)) }
        }

        var reason = RoutingReason()
        var candidates: [(id: String, source: RoutingReason.Source)] = []
        if policy.followMaestroSuggestions, let suggested = task.suggestedAgent {
            if policy.allExecutors.contains(suggested) {
                candidates.append((suggested, .maestro))
            } else {
                skip(suggested, .notAnExecutor)
            }
        }
        for id in policy.executorCandidates(for: task) where !candidates.contains(where: { $0.id == id }) {
            candidates.append((id, .policy))
        }

        var available: [(id: String, source: RoutingReason.Source)] = []
        for candidate in candidates {
            if excluding.contains(candidate.id) { skip(candidate.id, .excluded); continue }
            if let why = unavailability(of: candidate.id) { skip(candidate.id, why); continue }
            available.append(candidate)
        }
        let free = available.filter { (busy[$0.id] ?? 0) < policy.limit(for: $0.id) }
        for candidate in available where !free.contains(where: { $0.id == candidate.id }) {
            skip(candidate.id, .atLimit(busy[candidate.id] ?? 0))
        }
        let executor = free.first ?? available.first
        if let executor {
            reason.executorSource = executor.source
            reason.overLimit = free.isEmpty
            if free.isEmpty { skipped.removeAll { $0.agentId == executor.id } }
        }

        let reviewer = pickReviewer(for: task, executor: executor?.id, excluding: excluding, skip: skip)
        if let reviewer {
            reason.reviewerSource = .policy
            reason.reviewerOtherFamily = executor.map { family($0.id) != family(reviewer) } ?? true
        }
        reason.skipped = skipped.filter { $0.agentId != executor?.id && $0.agentId != reviewer }
        return Decision(executor: executor?.id, reviewer: reviewer, reason: reason)
    }

    /// Reviewer for a task whose executor is already chosen (a conflict resolution, a user pick).
    public func reviewer(for task: ScoreTask, executor: String, excluding: Set<String> = []) -> String? {
        pickReviewer(for: task, executor: executor, excluding: excluding, skip: { _, _ in })
    }

    private func pickReviewer(
        for task: ScoreTask, executor: String?, excluding: Set<String>,
        skip: (String, RoutingReason.SkipReason) -> Void
    ) -> String? {
        var available: [String] = []
        for id in policy.reviewerCandidates(for: task) {
            if id == executor { skip(id, .sameAsExecutor); continue }
            if excluding.contains(id) { skip(id, .excluded); continue }
            if let why = unavailability(of: id) { skip(id, why); continue }
            available.append(id)
        }
        guard let executor else { return available.first }
        let executorFamily = family(executor)
        return available.first { family($0) != executorFamily } ?? available.first
    }

    /// Routes every task of the score. Tasks at the same depth may run together, so each one counts
    /// against the agent limits of the next ones at that depth. Tasks the user already assigned
    /// (`source == .user`) keep their agents.
    public func route(_ score: Score) -> Score {
        var routed = score
        let depths = score.depths
        var busyByDepth: [Int: [String: Int]] = [:]
        for index in routed.tasks.indices {
            let task = routed.tasks[index]
            let depth = depths[task.id] ?? 0
            if task.routing?.executorSource == .user, let executor = task.executor {
                busyByDepth[depth, default: [:]][executor, default: 0] += 1
                continue
            }
            let decision = route(task, busy: busyByDepth[depth] ?? [:])
            routed.tasks[index].executor = decision.executor
            routed.tasks[index].reviewer = decision.reviewer
            routed.tasks[index].routing = decision.reason
            if let executor = decision.executor {
                busyByDepth[depth, default: [:]][executor, default: 0] += 1
            }
        }
        return routed
    }

    /// First available maestro of the policy.
    public func maestro() -> String? {
        policy.maestro.first { unavailability(of: $0) == nil }
    }

    /// Agent for a "resolve the merge conflict" task, other than `excluding`.
    public func conflictResolver(excluding: Set<String> = []) -> String? {
        policy.conflictResolvers.first { !excluding.contains($0) && unavailability(of: $0) == nil }
    }

    private func family(_ id: String) -> String {
        catalog.agents.first { $0.id == id }.map(AgentFamily.of) ?? id
    }
}
