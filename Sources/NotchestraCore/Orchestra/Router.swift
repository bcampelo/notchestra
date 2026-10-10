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
/// routing.json is the allow list and the order of preference; the model profiles (`models.json`)
/// decide between the allowed agents. Rules, in order:
/// 1. The agent must be in agents.json, installed, not failing its last test and below the quota limit.
///    Agents that already have their limit of tasks that may run at the same time go to the end of the line.
/// 2. Executor: among the candidates whose level for the task's kind reaches its complexity (one
///    level less when its record in that bucket is bad, see `RoutingHistory`), the one with the
///    lowest estimated cost for the task (`CostEstimator`: tokens by kind and complexity, the real
///    average when the history has one, times the profile prices). On a
///    tie, the better record, then the faster, then the maestro's suggestion, then routing.json order.
///    Never a candidate below the level to save money: candidates without a profile come next, in
///    routing.json order, and only when nobody else is left the strongest candidate below the level.
/// 3. Reviewer: never the executor. The capable ones first, then another model family, then the cheapest.
///
/// Without profiles every candidate counts as "no profile", which is the routing.json order.
public struct Router: Sendable {
    public let policy: RoutingPolicy
    public let catalog: AgentCatalog
    public let statuses: [String: AgentStatus]
    public let profiles: ModelProfiles
    public let history: RoutingHistory
    public let now: Date

    public init(
        policy: RoutingPolicy, catalog: AgentCatalog, statuses: [String: AgentStatus] = [:],
        profiles: ModelProfiles = .none, history: RoutingHistory = .empty, now: Date = Date()
    ) {
        self.policy = policy
        self.catalog = catalog
        self.statuses = statuses
        self.profiles = profiles
        self.history = history
        self.now = now
    }

    /// Estimates task costs with the same catalog, profiles and history.
    public var estimator: CostEstimator {
        CostEstimator(catalog: catalog, profiles: profiles, history: history)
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
        let suggestion = candidates.first { $0.source == .maestro }?.id
        let pool = (free.isEmpty ? available : free).map { assess($0.id, for: task, role: .executor) }
        let ranked = rank(pool, for: task, suggestion: suggestion)
        let executor = ranked.first
        if let executor {
            reason.executorSource = executor.id == suggestion ? .maestro : .policy
            reason.overLimit = free.isEmpty
            if free.isEmpty { skipped.removeAll { $0.agentId == executor.id } }
            reason.choice = choice(for: executor, in: ranked, among: available.map { assess($0.id, for: task, role: .executor) },
                                   task: task, suggestion: suggestion)
        }

        let reviewer = pickReviewer(for: task, executor: executor?.id, excluding: excluding, skip: skip)
        if let reviewer {
            reason.reviewerSource = .policy
            reason.reviewerOtherFamily = executor.map { family($0.id) != family(reviewer.id) } ?? true
            if let profile = reviewer.profile, let level = reviewer.level {
                reason.reviewerChoice = .init(
                    label: profile.label, level: level, requiredLevel: task.complexity,
                    belowLevel: reviewer.tier(required: task.complexity) == .belowLevel
                )
            }
        }
        reason.skipped = skipped.filter { $0.agentId != executor?.id && $0.agentId != reviewer?.id }
        return Decision(executor: executor?.id, reviewer: reviewer?.id, reason: reason)
    }

    /// Reviewer for a task whose executor is already chosen (a conflict resolution, a user pick).
    public func reviewer(for task: ScoreTask, executor: String, excluding: Set<String> = []) -> String? {
        pickReviewer(for: task, executor: executor, excluding: excluding, skip: { _, _ in })?.id
    }

    private func pickReviewer(
        for task: ScoreTask, executor: String?, excluding: Set<String>,
        skip: (String, RoutingReason.SkipReason) -> Void
    ) -> Assessment? {
        var available: [Assessment] = []
        for id in policy.reviewerCandidates(for: task) {
            if id == executor { skip(id, .sameAsExecutor); continue }
            if excluding.contains(id) { skip(id, .excluded); continue }
            if let why = unavailability(of: id) { skip(id, why); continue }
            available.append(assess(id, for: task, role: .reviewer))
        }
        let ranked = rank(available, for: task, suggestion: nil)
        guard let executor else { return ranked.first }
        let executorFamily = family(executor)
        // Level first (a weak reviewer misses problems), then another family, then cost (`rank`).
        let required = task.complexity
        for tier in Assessment.Tier.allCases {
            let inTier = ranked.filter { $0.tier(required: required) == tier }
            if let other = inTier.first(where: { family($0.id) != executorFamily }) { return other }
            if let same = inTier.first { return same }
        }
        return nil
    }

    // MARK: Profiles

    /// A candidate seen through its profile and record for one task.
    struct Assessment {
        enum Tier: Int, CaseIterable, Comparable {
            case capable, noProfile, belowLevel
            static func < (a: Tier, b: Tier) -> Bool { a.rawValue < b.rawValue }
        }

        let id: String
        let profile: ModelProfile?
        /// Profile level for the task's kind, before and after the record.
        let baseLevel: Int?
        let level: Int?
        let cost: Double?
        let stats: RoutingHistory.Stats?
        let demoted: Bool

        func tier(required: Int) -> Tier {
            guard let level else { return .noProfile }
            return level >= required ? .capable : .belowLevel
        }
    }

    /// The executor's record moves its level; the reviewer has none. Both are compared by the
    /// estimated cost of the task in their role.
    func assess(_ id: String, for task: ScoreTask, role: AgentRole) -> Assessment {
        guard let agent = catalog.agents.first(where: { $0.id == id }), let profile = profiles.profile(for: agent) else {
            return Assessment(id: id, profile: nil, baseLevel: nil, level: nil, cost: nil, stats: nil, demoted: false)
        }
        let useHistory = role == .executor
        let base = profile.level(for: task.kind)
        let stats = useHistory ? history.stats(agentId: id, kind: task.kind, complexity: task.complexity) : nil
        let demoted = useHistory && history.demotion(agentId: id, kind: task.kind, complexity: task.complexity) != nil
        return Assessment(
            id: id, profile: profile, baseLevel: base, level: demoted ? base - 1 : base,
            cost: estimator.cost(agentId: id, role: role, kind: task.kind, complexity: task.complexity),
            stats: stats, demoted: demoted
        )
    }

    /// Costs within half a percent count as the same.
    private static func sameCost(_ a: Double, _ b: Double) -> Bool {
        abs(a - b) <= max(a, b) * 0.005
    }

    /// Where `a` and `b` differ, in the order the router compares capable candidates. Nil when
    /// only the routing.json order separates them.
    private func firstDifference(_ a: Assessment, _ b: Assessment, suggestion: String?) -> (RoutingReason.TieBreak?, Bool)? {
        if let ca = a.cost, let cb = b.cost, !Self.sameCost(ca, cb) { return (nil, ca < cb) }
        if let sa = a.stats, let sb = b.stats,
           sa.samples >= RoutingHistory.minimumSamples, sb.samples >= RoutingHistory.minimumSamples {
            if sa.approvalRate != sb.approvalRate { return (.history, sa.approvalRate > sb.approvalRate) }
            if sa.firstRoundRate != sb.firstRoundRate { return (.history, sa.firstRoundRate > sb.firstRoundRate) }
        }
        let speedA = a.profile?.speed ?? 0, speedB = b.profile?.speed ?? 0
        if speedA != speedB { return (.speed, speedA > speedB) }
        if let suggestion, (a.id == suggestion) != (b.id == suggestion) { return (.maestro, a.id == suggestion) }
        return nil
    }

    /// Capable candidates by cost and the tie-breaks, then those without a profile in routing.json
    /// order, then those below the level, strongest first. Stable: equal ones keep their order.
    func rank(_ pool: [Assessment], for task: ScoreTask, suggestion: String?) -> [Assessment] {
        let required = task.complexity
        let indexed = Array(pool.enumerated())
        return indexed.sorted { lhs, rhs in
            let (a, b) = (lhs.element, rhs.element)
            let (ta, tb) = (a.tier(required: required), b.tier(required: required))
            if ta != tb { return ta < tb }
            switch ta {
            case .capable:
                if let (_, aFirst) = firstDifference(a, b, suggestion: suggestion) { return aFirst }
            case .belowLevel:
                if a.level != b.level { return (a.level ?? 0) > (b.level ?? 0) }
                if let (_, aFirst) = firstDifference(a, b, suggestion: suggestion) { return aFirst }
            case .noProfile:
                break
            }
            return lhs.offset < rhs.offset
        }.map(\.element)
    }

    private func choice(
        for executor: Assessment, in ranked: [Assessment], among available: [Assessment],
        task: ScoreTask, suggestion: String?
    ) -> RoutingReason.Choice? {
        guard let profile = executor.profile, let level = executor.level, let cost = executor.cost else { return nil }
        let required = task.complexity
        var choice = RoutingReason.Choice(
            requiredLevel: required, kind: task.kind, label: profile.label, level: level, unitCost: cost,
            belowLevel: executor.tier(required: required) == .belowLevel
        )
        if !choice.belowLevel, let runnerUp = ranked.dropFirst().first(where: { $0.tier(required: required) == .capable }) {
            choice.runnerUp = runnerUp.id
            choice.runnerUpLabel = runnerUp.profile?.label
            choice.runnerUpCost = runnerUp.cost
            if let other = runnerUp.cost, Self.sameCost(cost, other) {
                choice.tieBreak = firstDifference(executor, runnerUp, suggestion: suggestion)?.0 ?? .order
            }
        }
        // Capable on paper, below the level by their record.
        choice.demoted = available.compactMap { candidate in
            guard candidate.id != executor.id, candidate.demoted, let base = candidate.baseLevel, base >= required, (candidate.level ?? 0) < required,
                  let stats = candidate.stats else { return nil }
            return RoutingReason.Demotion(
                agentId: candidate.id, label: candidate.profile?.label ?? candidate.id, kind: task.kind,
                complexity: task.complexity, approved: stats.approved, samples: stats.samples
            )
        }
        return choice
    }

    /// Routes every task of the score. Tasks at the same depth may run together, so each one counts
    /// against the agent limits of the next ones at that depth. Tasks the user already assigned
    /// (`source == .user`) keep their agents. Every task gets its cost estimate.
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
        return estimator.estimated(routed)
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
