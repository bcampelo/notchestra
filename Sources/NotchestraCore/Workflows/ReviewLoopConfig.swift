import Foundation

/// Settings of a review-loop run. Loaded from JSON (`examples/review-loop.json`) or built by the CLI.
public struct ReviewLoopConfig: Codable, Sendable, Equatable {
    public static let defaultMaxRounds = 5

    public let executor: String
    public let reviewer: String
    public let maxRounds: Int
    public let workingDirectory: String
    public let task: String
    public let acceptanceCriteria: [String]
    public let gitCheckpoints: Bool
    /// Branch for the checkpoints. Nil uses `notchestra/<runId>`. When the repository is already on
    /// this branch (an orchestra task worktree), the loop stays on it instead of creating it.
    public let branch: String?
    /// Round 1 starts with the reviewer, on what is already in the folder (a task handed back after
    /// someone took it over). A rejection goes to the executor in round 2, as usual.
    public let reviewFirst: Bool
    /// Commit the reviewer diffs against. Nil uses HEAD when the run starts.
    public let baseCommit: String?

    public init(
        executor: String,
        reviewer: String,
        maxRounds: Int = ReviewLoopConfig.defaultMaxRounds,
        workingDirectory: String,
        task: String,
        acceptanceCriteria: [String] = [],
        gitCheckpoints: Bool = true,
        branch: String? = nil,
        reviewFirst: Bool = false,
        baseCommit: String? = nil
    ) {
        self.executor = executor
        self.reviewer = reviewer
        self.maxRounds = maxRounds
        self.workingDirectory = workingDirectory
        self.task = task
        self.acceptanceCriteria = acceptanceCriteria
        self.gitCheckpoints = gitCheckpoints
        self.branch = branch
        self.reviewFirst = reviewFirst
        self.baseCommit = baseCommit
    }

    private enum CodingKeys: String, CodingKey {
        case executor, reviewer, maxRounds, workingDirectory, task, acceptanceCriteria, gitCheckpoints, branch
        case reviewFirst, baseCommit
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(executor, forKey: .executor)
        try c.encode(reviewer, forKey: .reviewer)
        try c.encode(maxRounds, forKey: .maxRounds)
        try c.encode(workingDirectory, forKey: .workingDirectory)
        try c.encode(task, forKey: .task)
        try c.encode(acceptanceCriteria, forKey: .acceptanceCriteria)
        try c.encode(gitCheckpoints, forKey: .gitCheckpoints)
        try c.encodeIfPresent(branch, forKey: .branch)
        // Only when set, so run.json of a normal run stays as it was.
        if reviewFirst { try c.encode(reviewFirst, forKey: .reviewFirst) }
        try c.encodeIfPresent(baseCommit, forKey: .baseCommit)
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        executor = try c.decode(String.self, forKey: .executor)
        reviewer = try c.decode(String.self, forKey: .reviewer)
        maxRounds = try c.decodeIfPresent(Int.self, forKey: .maxRounds) ?? Self.defaultMaxRounds
        workingDirectory = try c.decode(String.self, forKey: .workingDirectory)
        task = try c.decode(String.self, forKey: .task)
        acceptanceCriteria = try c.decodeIfPresent([String].self, forKey: .acceptanceCriteria) ?? []
        gitCheckpoints = try c.decodeIfPresent(Bool.self, forKey: .gitCheckpoints) ?? true
        branch = try c.decodeIfPresent(String.self, forKey: .branch)
        reviewFirst = try c.decodeIfPresent(Bool.self, forKey: .reviewFirst) ?? false
        baseCommit = try c.decodeIfPresent(String.self, forKey: .baseCommit)
    }

    public static func load(from url: URL) throws(ConfigError) -> ReviewLoopConfig {
        let data = try ConfigFile.read(url)
        let config: ReviewLoopConfig = try ConfigFile.decode(data, path: url.path)
        let problems = config.validate()
        guard problems.isEmpty else { throw .invalid(path: url.path, problems: problems) }
        return config
    }

    /// Human readable problems; empty when valid. Does not check the agents or the disk.
    public func validate() -> [String] {
        var problems: [String] = []
        if executor.trimmingCharacters(in: .whitespaces).isEmpty { problems.append("executor is empty.") }
        if reviewer.trimmingCharacters(in: .whitespaces).isEmpty { problems.append("reviewer is empty.") }
        if maxRounds < 1 { problems.append("maxRounds must be at least 1.") }
        if workingDirectory.trimmingCharacters(in: .whitespaces).isEmpty { problems.append("workingDirectory is empty.") }
        if task.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { problems.append("task is empty.") }
        return problems
    }

    /// Copy with a different working directory (used to store the resolved absolute path).
    func with(workingDirectory: String) -> ReviewLoopConfig {
        ReviewLoopConfig(
            executor: executor, reviewer: reviewer, maxRounds: maxRounds, workingDirectory: workingDirectory,
            task: task, acceptanceCriteria: acceptanceCriteria, gitCheckpoints: gitCheckpoints, branch: branch,
            reviewFirst: reviewFirst, baseCommit: baseCommit
        )
    }
}
