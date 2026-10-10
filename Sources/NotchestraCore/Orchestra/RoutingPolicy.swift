import Foundation

/// How the router picks agents, from `routing.json` (editable by the user). Missing keys take the
/// default, so a file with only `maxParallel` works.
///
/// Agents are listed by id in order of preference. Ids that are not in agents.json are skipped,
/// so the default lists name the model variants and then the base entries.
public struct RoutingPolicy: Codable, Sendable, Equatable {
    /// Candidates for tasks that match `kinds` and `complexity` (nil means any).
    public struct Rule: Codable, Sendable, Equatable {
        public var kinds: [TaskKind]?
        public var complexity: [Int]?
        public var agents: [String]

        public init(kinds: [TaskKind]? = nil, complexity: [Int]? = nil, agents: [String]) {
            self.kinds = kinds
            self.complexity = complexity
            self.agents = agents
        }

        public func matches(_ task: ScoreTask) -> Bool {
            (kinds?.contains(task.kind) ?? true) && (complexity?.contains(task.complexity) ?? true)
        }
    }

    /// Maestro (planning and final review), in order of preference.
    public var maestro: [String]
    /// Every matching rule adds its agents, in file order, so put the specific rules first.
    public var executors: [Rule]
    public var reviewers: [Rule]
    /// Strong agents for "resolve the merge conflict" tasks.
    public var conflictResolvers: [String]
    /// Tasks running at the same time.
    public var maxParallel: Int
    /// Tasks one agent runs at the same time, unless `agentLimits` says otherwise.
    public var maxPerAgent: Int
    public var agentLimits: [String: Int]
    /// Agents with a quota window at or above this percent are skipped.
    public var quotaLimitPercent: Double
    /// Use the maestro's suggestion when that agent is allowed as executor for the task.
    public var followMaestroSuggestions: Bool

    public init(
        maestro: [String], executors: [Rule], reviewers: [Rule], conflictResolvers: [String],
        maxParallel: Int = 3, maxPerAgent: Int = 2, agentLimits: [String: Int] = [:],
        quotaLimitPercent: Double = UsageSnapshot.warningPercent, followMaestroSuggestions: Bool = true
    ) {
        self.maestro = maestro
        self.executors = executors
        self.reviewers = reviewers
        self.conflictResolvers = conflictResolvers
        self.maxParallel = maxParallel
        self.maxPerAgent = maxPerAgent
        self.agentLimits = agentLimits
        self.quotaLimitPercent = quotaLimitPercent
        self.followMaestroSuggestions = followMaestroSuggestions
    }

    /// Writers do the work (Kiro and its variants, then Gemini). The Claude and Codex entries of the
    /// default agents.json cannot edit files (`--disallowedTools Edit,Write`, `--sandbox read-only`),
    /// so they review. The lists are allow lists in order of preference: the model profiles pick the
    /// cheapest one that is strong enough for the task (`Router`). Without profiles the first wins.
    public static let standard = RoutingPolicy(
        maestro: ["claude-opus", "claude", "kiro-opus", "gemini-pro", "kiro"],
        executors: [
            Rule(kinds: [.code, .refactor, .tests, .ui], agents: [
                "kiro-sonnet", "kiro-opus", "kiro-haiku", "kiro", "gemini-pro", "gemini-flash", "gemini",
            ]),
            Rule(kinds: [.docs, .research], agents: [
                "gemini-flash", "kiro-haiku", "kiro-sonnet", "kiro", "gemini-pro", "gemini", "kiro-opus",
            ]),
            Rule(agents: ["kiro", "gemini"]),
        ],
        reviewers: [
            Rule(agents: [
                "claude-sonnet", "claude-opus", "claude", "gemini-pro", "codex", "gemini", "claude-haiku", "gemini-flash",
            ]),
        ],
        conflictResolvers: ["kiro-opus", "kiro", "gemini-pro"]
    )

    public func limit(for agentId: String) -> Int {
        agentLimits[agentId] ?? maxPerAgent
    }

    public func executorCandidates(for task: ScoreTask) -> [String] {
        Self.unique(executors.filter { $0.matches(task) }.flatMap(\.agents))
    }

    public func reviewerCandidates(for task: ScoreTask) -> [String] {
        Self.unique(reviewers.filter { $0.matches(task) }.flatMap(\.agents))
    }

    /// Every agent listed as executor in any rule.
    public var allExecutors: Set<String> {
        Set(executors.flatMap(\.agents) + conflictResolvers)
    }

    private static func unique(_ ids: [String]) -> [String] {
        var seen = Set<String>()
        return ids.filter { seen.insert($0).inserted }
    }

    // MARK: Validation

    public var problems: [String] {
        var problems: [String] = []
        if maestro.isEmpty { problems.append("maestro is empty.") }
        if executors.allSatisfy(\.agents.isEmpty) { problems.append("executors has no agents.") }
        if reviewers.allSatisfy(\.agents.isEmpty) { problems.append("reviewers has no agents.") }
        if maxParallel < 1 { problems.append("maxParallel must be at least 1.") }
        if maxPerAgent < 1 { problems.append("maxPerAgent must be at least 1.") }
        for (id, value) in agentLimits.sorted(by: { $0.key < $1.key }) where value < 1 {
            problems.append("agentLimits.\(id) must be at least 1.")
        }
        if !(1...100).contains(quotaLimitPercent) { problems.append("quotaLimitPercent must be between 1 and 100.") }
        for (index, rule) in (executors + reviewers).enumerated() {
            for value in rule.complexity ?? [] where !(1...3).contains(value) {
                problems.append("Rule \(index + 1): complexity \(value) is not 1, 2 or 3.")
            }
        }
        return problems
    }

    /// Ids that are not in the catalog. Not an error (the router skips them), but worth a look.
    public func unknownAgents(in catalog: AgentCatalog) -> [String] {
        let known = Set(catalog.agents.map(\.id))
        let all = maestro + executors.flatMap(\.agents) + reviewers.flatMap(\.agents) + conflictResolvers
        return Self.unique(all.filter { !known.contains($0) })
    }

    // MARK: Disk

    public static var defaultURL: URL {
        NotchestraPaths.applicationSupport.appendingPathComponent("routing.json")
    }

    /// The default policy when the file does not exist; an error when it exists but is broken, so
    /// the user's edits are not silently ignored.
    public static func load(from url: URL = defaultURL) throws(ConfigError) -> RoutingPolicy {
        guard FileManager.default.fileExists(atPath: url.path) else { return .standard }
        let data = try ConfigFile.read(url)
        let policy: RoutingPolicy = try ConfigFile.decode(data, path: url.path)
        let problems = policy.problems
        guard problems.isEmpty else { throw .invalid(path: url.path, problems: problems) }
        return policy
    }

    /// Writes the default policy when there is no file yet, so the user has something to edit.
    @discardableResult
    public static func installDefaultIfNeeded(at url: URL = defaultURL) throws -> Bool {
        guard !FileManager.default.fileExists(atPath: url.path) else { return false }
        try JSONFiles.write(standard, to: url)
        return true
    }

    private enum CodingKeys: String, CodingKey {
        case maestro, executors, reviewers, conflictResolvers, maxParallel, maxPerAgent, agentLimits
        case quotaLimitPercent, followMaestroSuggestions
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Self.standard
        maestro = try c.decodeIfPresent([String].self, forKey: .maestro) ?? d.maestro
        executors = try c.decodeIfPresent([Rule].self, forKey: .executors) ?? d.executors
        reviewers = try c.decodeIfPresent([Rule].self, forKey: .reviewers) ?? d.reviewers
        conflictResolvers = try c.decodeIfPresent([String].self, forKey: .conflictResolvers) ?? d.conflictResolvers
        maxParallel = try c.decodeIfPresent(Int.self, forKey: .maxParallel) ?? d.maxParallel
        maxPerAgent = try c.decodeIfPresent(Int.self, forKey: .maxPerAgent) ?? d.maxPerAgent
        agentLimits = try c.decodeIfPresent([String: Int].self, forKey: .agentLimits) ?? d.agentLimits
        quotaLimitPercent = try c.decodeIfPresent(Double.self, forKey: .quotaLimitPercent) ?? d.quotaLimitPercent
        followMaestroSuggestions = try c.decodeIfPresent(Bool.self, forKey: .followMaestroSuggestions) ?? d.followMaestroSuggestions
    }
}
