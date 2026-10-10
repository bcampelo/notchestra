import Foundation

/// How each executor did on past orchestra tasks, by agent, task kind and complexity. Built from
/// the orchestras (kind and complexity of each task) and their runs (outcome and rounds).
///
/// With at least `minimumSamples` runs and less than `minimumApproval` approved, the agent counts
/// as one level lower for that bucket, so the router stops giving it tasks it does badly.
///
/// It also keeps the real tokens of the measured runs, by agent, role, kind and complexity, so the
/// cost estimate (`CostEstimator`) uses the real average instead of the defaults when there is one.
public struct RoutingHistory: Sendable, Equatable {
    public struct Bucket: Hashable, Sendable {
        public let agentId: String
        public let kind: TaskKind
        public let complexity: Int

        public init(agentId: String, kind: TaskKind, complexity: Int) {
            self.agentId = agentId
            self.kind = kind
            self.complexity = complexity
        }
    }

    public struct Stats: Sendable, Equatable {
        /// Runs that ended approved, not approved or with the executor failing.
        public var samples = 0
        /// Approved in any round.
        public var approved = 0
        /// Approved in round 1.
        public var approvedFirstRound = 0
        /// Rounds used by all the samples.
        public var rounds = 0
        /// Executor failed (exit code, timeout, not found).
        public var failures = 0

        public init(samples: Int = 0, approved: Int = 0, approvedFirstRound: Int = 0, rounds: Int = 0, failures: Int = 0) {
            self.samples = samples
            self.approved = approved
            self.approvedFirstRound = approvedFirstRound
            self.rounds = rounds
            self.failures = failures
        }

        public var approvalRate: Double { samples == 0 ? 0 : Double(approved) / Double(samples) }
        public var firstRoundRate: Double { samples == 0 ? 0 : Double(approvedFirstRound) / Double(samples) }
        public var averageRounds: Double { samples == 0 ? 0 : Double(rounds) / Double(samples) }
    }

    /// Real tokens of one role, per run, in one bucket.
    public struct TokenKey: Hashable, Sendable {
        public let agentId: String
        public let role: AgentRole
        public let kind: TaskKind
        public let complexity: Int

        public init(agentId: String, role: AgentRole, kind: TaskKind, complexity: Int) {
            self.agentId = agentId
            self.role = role
            self.kind = kind
            self.complexity = complexity
        }
    }

    public struct TokenStats: Sendable, Equatable {
        /// Runs whose calls of this role were all measured.
        public var samples = 0
        /// Effective input tokens and output tokens of all the samples.
        public var input: Double = 0
        public var output: Double = 0

        public init(samples: Int = 0, input: Double = 0, output: Double = 0) {
            self.samples = samples
            self.input = input
            self.output = output
        }

        /// Average per run.
        public var average: TokenEstimate {
            samples == 0 ? TokenEstimate(input: 0, output: 0)
                : TokenEstimate(input: input / Double(samples), output: output / Double(samples))
        }
    }

    public static let minimumSamples = 3
    public static let minimumApproval = 0.6

    public var buckets: [Bucket: Stats]
    public var tokens: [TokenKey: TokenStats]

    public init(buckets: [Bucket: Stats] = [:], tokens: [TokenKey: TokenStats] = [:]) {
        self.buckets = buckets
        self.tokens = tokens
    }

    public static let empty = RoutingHistory()

    public func stats(agentId: String, kind: TaskKind, complexity: Int) -> Stats? {
        buckets[Bucket(agentId: agentId, kind: kind, complexity: complexity)]
    }

    /// The stats when they demote the agent for this bucket, nil otherwise.
    public func demotion(agentId: String, kind: TaskKind, complexity: Int) -> Stats? {
        guard let stats = stats(agentId: agentId, kind: kind, complexity: complexity),
              stats.samples >= Self.minimumSamples, stats.approvalRate < Self.minimumApproval
        else { return nil }
        return stats
    }

    /// Adds one finished run. Cancelled runs and runs where the reviewer, not the executor, failed
    /// say nothing about the executor and are left out.
    public mutating func add(agentId: String, kind: TaskKind, complexity: Int, outcome: RunOutcome, rounds: Int) {
        let counted: (approved: Bool, failed: Bool)
        switch outcome {
        case .approved: counted = (true, false)
        case .maxRoundsReached: counted = (false, false)
        case .executorFailed: counted = (false, true)
        case .reviewerFailed, .invalidVerdict, .cancelled: return
        }
        let bucket = Bucket(agentId: agentId, kind: kind, complexity: complexity)
        var stats = buckets[bucket] ?? Stats()
        stats.samples += 1
        stats.rounds += max(rounds, 1)
        if counted.approved { stats.approved += 1 }
        if counted.approved && rounds <= 1 { stats.approvedFirstRound += 1 }
        if counted.failed { stats.failures += 1 }
        buckets[bucket] = stats
    }

    /// Adds the real tokens of one role in one run. Only runs where every call of the role was
    /// measured count: a run with unmeasured calls would pull the average down.
    public mutating func addTokens(agentId: String, role: AgentRole, kind: TaskKind, complexity: Int, totals: CallTotals) {
        guard totals.calls > 0, totals.unmeasuredCalls == 0 else { return }
        let key = TokenKey(agentId: agentId, role: role, kind: kind, complexity: complexity)
        var stats = tokens[key] ?? TokenStats()
        stats.samples += 1
        stats.input += totals.effectiveInputTokens
        stats.output += Double(totals.outputTokens)
        tokens[key] = stats
    }

    /// Tokens to expect from `agentId` in `role` on a task of this kind and complexity: its own
    /// average, then the average of the other agents in the same role, then the defaults.
    public func tokenEstimate(agentId: String, role: AgentRole, kind: TaskKind, complexity: Int) -> (TokenEstimate, TokenEstimate.Source) {
        if let own = tokens[TokenKey(agentId: agentId, role: role, kind: kind, complexity: complexity)], own.samples > 0 {
            return (own.average, .history(samples: own.samples))
        }
        var others = TokenStats()
        for (key, stats) in tokens where key.role == role && key.kind == kind && key.complexity == complexity {
            others.samples += stats.samples
            others.input += stats.input
            others.output += stats.output
        }
        if others.samples > 0 { return (others.average, .similar(samples: others.samples)) }
        return (TokenEstimate.standard(role: role, kind: kind, complexity: complexity), .standard)
    }

    /// From the orchestras and the runs of their tasks. Runs that resolve a merge conflict (their
    /// worktree ends in `-fix`) are a different job and are left out, as are open runs.
    public static func build(orchestras: [OrchestraRecord], runs: [RunRecord]) -> RoutingHistory {
        let byId = Dictionary(runs.map { ($0.runId, $0) }, uniquingKeysWith: { first, _ in first })
        var history = RoutingHistory()
        for orchestra in orchestras {
            for task in orchestra.score?.tasks ?? [] {
                for runId in orchestra.tasks[task.id]?.runIds ?? [] {
                    guard let run = byId[runId], let outcome = run.outcome,
                          !run.config.workingDirectory.hasSuffix("-fix")
                    else { continue }
                    history.add(
                        agentId: run.config.executor, kind: task.kind, complexity: task.complexity,
                        outcome: outcome, rounds: run.rounds
                    )
                    guard outcome != .cancelled else { continue }
                    let calls = run.calls ?? []
                    for role in [AgentRole.executor, .reviewer] {
                        let ofRole = calls.filter { $0.role == role }
                        for agentId in Set(ofRole.map(\.agentId)) {
                            history.addTokens(
                                agentId: agentId, role: role, kind: task.kind, complexity: task.complexity,
                                totals: CallTotals(ofRole.filter { $0.agentId == agentId })
                            )
                        }
                    }
                }
            }
        }
        return history
    }

    /// Reads `orchestras/` and `runs/`. Unreadable records are skipped.
    public static func load(orchestras: OrchestraStore = OrchestraStore(), runs: RunStore = RunStore()) -> RoutingHistory {
        let records = orchestras.list()
        var needed = Set<String>()
        for record in records { for summary in record.tasks.values { needed.formUnion(summary.runIds) } }
        let found = needed.compactMap { try? runs.record(runId: $0) }
        return build(orchestras: records, runs: found)
    }
}
