/// Tokens one agent is expected to use on a whole task (every round), for the estimate shown
/// before the plan is approved. `input` counts effective input tokens (cached ones at their share
/// of the price, see `TokenUsage.effectiveInputTokens`), so it multiplies the profile prices directly.
public struct TokenEstimate: Codable, Sendable, Equatable {
    public var input: Double
    public var output: Double

    public init(input: Double, output: Double) {
        self.input = input
        self.output = output
    }

    /// Where the numbers came from.
    public enum Source: Codable, Sendable, Equatable {
        /// The built-in defaults by kind and complexity.
        case standard
        /// The average of this agent on tasks of the same kind and complexity.
        case history(samples: Int)
        /// The average of other agents on tasks of the same kind and complexity (this one has none).
        case similar(samples: Int)
    }

    // MARK: Defaults

    /// Executor tokens by complexity: 1 mechanical and local, 2 logic in a few files, 3 design or a
    /// spread change. Agents read much more than they write (files, tool results, the conversation
    /// again on every turn), and a task usually takes more than one round.
    static let executorByComplexity: [TokenEstimate] = [
        TokenEstimate(input: 80_000, output: 5_000),
        TokenEstimate(input: 250_000, output: 15_000),
        TokenEstimate(input: 600_000, output: 35_000),
    ]

    /// Reviewer tokens by complexity: reads the diff and runs checks, writes a verdict.
    static let reviewerByComplexity: [TokenEstimate] = [
        TokenEstimate(input: 40_000, output: 2_000),
        TokenEstimate(input: 100_000, output: 4_000),
        TokenEstimate(input: 200_000, output: 8_000),
    ]

    /// How much a kind of task weighs against code of the same complexity.
    public static let kindFactor: [TaskKind: Double] = [
        .code: 1, .tests: 1, .ui: 1.1, .docs: 0.6, .research: 0.8, .refactor: 1.3,
    ]

    /// The built-in estimate for one role on a task of `kind` and `complexity` (clamped to 1...3).
    public static func standard(role: AgentRole, kind: TaskKind, complexity: Int) -> TokenEstimate {
        let table = role == .executor ? executorByComplexity : reviewerByComplexity
        let base = table[min(max(complexity, 1), 3) - 1]
        let factor = kindFactor[kind] ?? 1
        return TokenEstimate(input: base.input * factor, output: base.output * factor)
    }
}
