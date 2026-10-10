import Foundation

/// Settings of one orchestra.
public struct OrchestraConfig: Codable, Sendable, Equatable {
    public static let defaultMaxRounds = 3
    public static let defaultMaxWaves = 2

    public var request: String
    public var workingDirectory: String
    /// Tasks at the same time. Nil uses `RoutingPolicy.maxParallel`.
    public var maxParallel: Int?
    /// Review-loop rounds per task.
    public var maxRounds: Int
    /// Answers every decision without asking: approves the plan, retries a failed task once with
    /// another agent and then skips it, keeps the result of the final review. Channel `auto`.
    public var autoApprove: Bool
    /// Maestro agent id. Nil uses the first available one from `RoutingPolicy.maestro`.
    public var maestro: String?
    /// The maestro reviews the whole integration diff at the end.
    public var finalReview: Bool
    /// Correction waves after a rejected final review.
    public var maxWaves: Int
    /// A plan already made and approved in the conversation with the maestro ("Conversar com o
    /// maestro"). The orchestra skips the planning call, routes it again (agents the user chose stay)
    /// and records the approval as answered in the window.
    public var plan: Score?
    /// Runs the project's tests on the integration branch before the final review (`TestGate`).
    public var runTests: Bool
    /// The test command typed for this project (`AppSettings.testCommands`, `--test-command`). Nil
    /// detects it from the project's files.
    public var testCommand: String?

    public init(
        request: String, workingDirectory: String, maxParallel: Int? = nil,
        maxRounds: Int = OrchestraConfig.defaultMaxRounds, autoApprove: Bool = false, maestro: String? = nil,
        finalReview: Bool = true, maxWaves: Int = OrchestraConfig.defaultMaxWaves, plan: Score? = nil,
        runTests: Bool = true, testCommand: String? = nil
    ) {
        self.request = request
        self.workingDirectory = workingDirectory
        self.maxParallel = maxParallel
        self.maxRounds = maxRounds
        self.autoApprove = autoApprove
        self.maestro = maestro
        self.finalReview = finalReview
        self.maxWaves = maxWaves
        self.plan = plan
        self.runTests = runTests
        self.testCommand = testCommand
    }

    private enum CodingKeys: String, CodingKey {
        case request, workingDirectory, maxParallel, maxRounds, autoApprove, maestro, finalReview, maxWaves, plan
        case runTests, testCommand
    }

    /// Orchestras saved before the test gate have no `runTests`: they count as on.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        request = try c.decode(String.self, forKey: .request)
        workingDirectory = try c.decode(String.self, forKey: .workingDirectory)
        maxParallel = try c.decodeIfPresent(Int.self, forKey: .maxParallel)
        maxRounds = try c.decode(Int.self, forKey: .maxRounds)
        autoApprove = try c.decode(Bool.self, forKey: .autoApprove)
        maestro = try c.decodeIfPresent(String.self, forKey: .maestro)
        finalReview = try c.decode(Bool.self, forKey: .finalReview)
        maxWaves = try c.decode(Int.self, forKey: .maxWaves)
        plan = try c.decodeIfPresent(Score.self, forKey: .plan)
        runTests = try c.decodeIfPresent(Bool.self, forKey: .runTests) ?? true
        testCommand = try c.decodeIfPresent(String.self, forKey: .testCommand)
    }

    public var problems: [String] {
        var problems: [String] = []
        if request.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { problems.append("request is empty.") }
        if workingDirectory.trimmingCharacters(in: .whitespaces).isEmpty { problems.append("workingDirectory is empty.") }
        if let maxParallel, maxParallel < 1 { problems.append("maxParallel must be at least 1.") }
        if maxRounds < 1 { problems.append("maxRounds must be at least 1.") }
        if maxWaves < 0 { problems.append("maxWaves must be 0 or more.") }
        return problems
    }
}
