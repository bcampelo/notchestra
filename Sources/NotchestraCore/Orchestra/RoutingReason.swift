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

    /// What decided between the capable candidates when two cost the same.
    public enum TieBreak: String, Codable, Sendable {
        /// Better record on past tasks of this kind and complexity.
        case history
        /// Faster.
        case speed
        /// The maestro suggested it.
        case maestro
        /// First in routing.json.
        case order
    }

    /// A candidate that counts one level lower for this kind and complexity because of its record.
    public struct Demotion: Codable, Sendable, Equatable {
        public let agentId: String
        /// Profile label ("Haiku").
        public let label: String
        public let kind: TaskKind
        public let complexity: Int
        public let approved: Int
        public let samples: Int

        public init(agentId: String, label: String, kind: TaskKind, complexity: Int, approved: Int, samples: Int) {
            self.agentId = agentId
            self.label = label
            self.kind = kind
            self.complexity = complexity
            self.approved = approved
            self.samples = samples
        }
    }

    /// How the model profiles chose the executor (nil when the executor has no profile).
    public struct Choice: Codable, Sendable, Equatable {
        /// The task's complexity: the level the executor needs for the task's kind.
        public var requiredLevel: Int
        public var kind: TaskKind
        /// Profile label of the executor ("Sonnet") and its level after the history.
        public var label: String
        public var level: Int
        /// Estimated dollars of the task with this executor (`CostEstimator`). Plans routed
        /// before the estimate existed hold the price per million tokens of a typical mix; only
        /// the ratio to `runnerUpCost` is shown.
        public var unitCost: Double
        /// The next capable candidate, the one the executor won against.
        public var runnerUp: String?
        public var runnerUpLabel: String?
        public var runnerUpCost: Double?
        /// Set when the executor and the runner-up cost the same.
        public var tieBreak: TieBreak?
        /// No available candidate reaches `requiredLevel`; the executor is the strongest there is.
        public var belowLevel: Bool
        /// Candidates that were capable on paper but lost a level by their record.
        public var demoted: [Demotion]

        public init(
            requiredLevel: Int, kind: TaskKind, label: String, level: Int, unitCost: Double,
            runnerUp: String? = nil, runnerUpLabel: String? = nil, runnerUpCost: Double? = nil,
            tieBreak: TieBreak? = nil, belowLevel: Bool = false, demoted: [Demotion] = []
        ) {
            self.requiredLevel = requiredLevel
            self.kind = kind
            self.label = label
            self.level = level
            self.unitCost = unitCost
            self.runnerUp = runnerUp
            self.runnerUpLabel = runnerUpLabel
            self.runnerUpCost = runnerUpCost
            self.tieBreak = tieBreak
            self.belowLevel = belowLevel
            self.demoted = demoted
        }

        /// How much cheaper the executor is than the runner-up.
        public var saving: Saving? {
            guard let runnerUpCost, unitCost > 0, runnerUpCost > 0 else { return nil }
            let ratio = runnerUpCost / unitCost
            if ratio >= 1.95 { return .times(Int(ratio.rounded())) }
            let percent = Int(((1 - 1 / ratio) * 100).rounded())
            return percent >= 1 ? .percent(percent) : .same
        }
    }

    /// "5x less", "40% less" or the same cost.
    public enum Saving: Sendable, Equatable {
        case times(Int)
        case percent(Int)
        case same
    }

    /// How the profiles chose the reviewer (nil when the reviewer has no profile).
    public struct ReviewerChoice: Codable, Sendable, Equatable {
        public var label: String
        public var level: Int
        public var requiredLevel: Int
        /// No available reviewer reaches `requiredLevel`.
        public var belowLevel: Bool

        public init(label: String, level: Int, requiredLevel: Int, belowLevel: Bool = false) {
            self.label = label
            self.level = level
            self.requiredLevel = requiredLevel
            self.belowLevel = belowLevel
        }
    }

    public var executorSource: Source?
    public var reviewerSource: Source?
    /// The reviewer is of another model family than the executor.
    public var reviewerOtherFamily: Bool
    /// The executor was picked even though it is at its limit (every candidate was).
    public var overLimit: Bool
    public var skipped: [Skip]
    /// Level and cost of the choice, from the model profiles. Nil in plans routed without them.
    public var choice: Choice?
    public var reviewerChoice: ReviewerChoice?

    public init(
        executorSource: Source? = nil, reviewerSource: Source? = nil, reviewerOtherFamily: Bool = false,
        overLimit: Bool = false, skipped: [Skip] = [], choice: Choice? = nil, reviewerChoice: ReviewerChoice? = nil
    ) {
        self.executorSource = executorSource
        self.reviewerSource = reviewerSource
        self.reviewerOtherFamily = reviewerOtherFamily
        self.overLimit = overLimit
        self.skipped = skipped
        self.choice = choice
        self.reviewerChoice = reviewerChoice
    }
}

extension RoutingReason: CustomStringConvertible {
    public var description: String {
        var parts: [String] = []
        if let choice, executorSource != .user {
            parts.append(choice.text)
            if executorSource == .maestro { parts.append("The maestro suggested it too.") }
        } else {
            switch executorSource {
            case .maestro: parts.append("Executor suggested by the maestro.")
            case .policy: parts.append("Executor from routing.json for this kind and complexity.")
            case .user: parts.append("Executor chosen by you.")
            case nil: parts.append("No executor available.")
            }
        }
        for demotion in executorSource == .user ? [] : choice?.demoted ?? [] {
            parts.append(
                "\(demotion.label) passed over: approved \(demotion.approved) of \(demotion.samples) in \(demotion.kind.rawValue) level \(demotion.complexity)."
            )
        }
        switch reviewerSource {
        case .user: parts.append("Reviewer chosen by you.")
        case nil: parts.append("No reviewer available.")
        case .policy, .maestro:
            parts.append(reviewerOtherFamily ? "Reviewer from another model family." : "Reviewer from the same model family (no other was available).")
        }
        if let reviewer = reviewerChoice, reviewer.belowLevel, reviewerSource != .user {
            parts.append("No reviewer reaches level \(reviewer.requiredLevel); \(reviewer.label) is the strongest available.")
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

extension RoutingReason.Choice {
    /// "Sonnet. Handles complexity 2 and costs 5x less than Opus."
    var text: String {
        if belowLevel {
            return "\(label). No available agent reaches level \(requiredLevel) in \(kind.rawValue); this is the strongest."
        }
        let handles = "\(label). Handles complexity \(requiredLevel)"
        guard let runnerUpLabel else { return "\(handles); the only capable agent available." }
        switch saving {
        case .times(let times): return "\(handles) and costs \(times)x less than \(runnerUpLabel)."
        case .percent(let percent): return "\(handles) and costs \(percent)% less than \(runnerUpLabel)."
        case .same, nil:
            switch tieBreak {
            case .history: return "\(handles); same cost as \(runnerUpLabel), better record."
            case .speed: return "\(handles); same cost as \(runnerUpLabel), faster."
            case .maestro: return "\(handles); same cost as \(runnerUpLabel), suggested by the maestro."
            case .order, nil: return "\(handles); same cost as \(runnerUpLabel), first in routing.json."
            }
        }
    }
}
