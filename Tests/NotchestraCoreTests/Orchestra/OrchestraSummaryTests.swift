import Foundation
import Testing
@testable import NotchestraCore

@Suite struct OrchestraSummaryTests {
    static let catalog = AgentCatalog(agents: [
        AgentDefinition(id: "claude-opus", name: "Claude · Opus", executable: "claude", arguments: [], timeoutSeconds: 10, model: "opus"),
        AgentDefinition(id: "claude-sonnet", name: "Claude · Sonnet", executable: "claude", arguments: [], timeoutSeconds: 10, model: "sonnet"),
        AgentDefinition(id: "claude-haiku", name: "Claude · Haiku", executable: "claude", arguments: [], timeoutSeconds: 10, model: "haiku"),
        AgentDefinition(id: "kiro-sonnet", name: "Kiro · Sonnet", executable: "kiro-cli", arguments: [], timeoutSeconds: 10, model: "sonnet"),
    ])

    static func call(_ agent: String, _ role: AgentRole?, input: Int, output: Int, cost: Double?) -> AgentCall {
        AgentCall(
            agentId: agent, role: role, round: 1,
            usage: TokenUsage(inputTokens: input, outputTokens: output, reportedCostUSD: cost),
            costUSD: cost, costSource: .reported
        )
    }

    /// An orchestra that ends approved: t1 measured (Claude), t2 not measured (Kiro), a rejected
    /// round with two issues, the tests passing and a final review that rejected once.
    static func finished(t2Executor: String = "kiro-sonnet", priced: Bool = true) -> OrchestraState {
        let estimator = CostEstimator(catalog: catalog, profiles: .standard)
        let plan = estimator.estimated(Score(request: "Add a dark mode\nwith a toggle", summary: "Two parts.", tasks: [
            ScoreTask(id: "t1", title: "Theme", executor: "claude-sonnet", reviewer: "claude-haiku"),
            ScoreTask(id: "t2", title: "Toggle | button", dependsOn: ["t1"], executor: t2Executor, reviewer: "claude-haiku"),
        ]))
        var s = OrchestraState()
        let start = Date(timeIntervalSince1970: 0)
        s.apply(.started(orchestraId: "o9", request: plan.request, directory: "/p"), at: start)
        s.apply(.planningStarted(agentId: "claude-opus"))
        s.apply(.maestroUsage(call("claude-opus", nil, input: 10_000, output: 1_000, cost: priced ? 0.225 : nil)))
        s.apply(.planReady(plan))
        s.apply(.planApproved(plan))
        s.apply(.integrationReady(branch: "notchestra/orq-o9", baseCommit: "abc", baseBranch: "main"))
        s.apply(.taskStarted(taskId: "t1", runId: "r1", executor: "claude-sonnet", reviewer: "claude-haiku", attempt: 1, purpose: .work))
        s.apply(.taskRun(taskId: "t1", event: .roundStarted(round: 1, maxRounds: 3)))
        s.apply(.taskRun(taskId: "t1", event: .agentUsage(call("claude-sonnet", .executor, input: 100_000, output: 10_000, cost: 0.45))))
        s.apply(.taskRun(taskId: "t1", event: .agentUsage(call("claude-haiku", .reviewer, input: 20_000, output: 2_000, cost: 0.03))))
        s.apply(.taskRun(taskId: "t1", event: .verdict(round: 1, Verdict(approved: false, summary: "Missing contrast", issues: [
            .init(severity: .high, description: "Low contrast", file: "a.css"), .init(severity: .low, description: "Typo"),
        ]))))
        s.apply(.taskRun(taskId: "t1", event: .roundStarted(round: 2, maxRounds: 3)))
        s.apply(.taskRun(taskId: "t1", event: .verdict(round: 2, Verdict(approved: true, summary: "Theme works.", issues: []))))
        s.apply(.taskMerged(taskId: "t1", commit: "c1"))
        s.apply(.taskStarted(taskId: "t2", runId: "r2", executor: t2Executor, reviewer: "claude-haiku", attempt: 1, purpose: .work))
        s.apply(.taskRun(taskId: "t2", event: .roundStarted(round: 1, maxRounds: 3)))
        s.apply(.taskRun(taskId: "t2", event: .agentUsage(AgentCall(agentId: t2Executor, role: .executor, round: 1, usage: nil))))
        s.apply(.taskRun(taskId: "t2", event: .verdict(round: 1, Verdict(approved: true, summary: "Toggle works.", issues: []))))
        s.apply(.taskMerged(taskId: "t2", commit: "c2"))
        s.apply(.testsStarted(command: TestCommand(arguments: ["swift", "test"]), wave: 0))
        #expect(s.phase == .testing(wave: 0))
        s.apply(.testOutput(line: "  Test run with 12 tests passed  ", stream: .stdout))
        #expect(s.testLines == ["Test run with 12 tests passed"])
        s.apply(.testsFinished(TestGateResult(
            status: .passed, command: TestCommand(arguments: ["swift", "test"]), exitCode: 0, durationSeconds: 42,
            outputTail: ["Test run with 12 tests passed"]
        )))
        s.apply(.finalReviewStarted(agentId: "claude-opus", wave: 0))
        s.apply(.finalVerdict(wave: 0, verdict: Verdict(approved: false, summary: "No toggle label", issues: [
            .init(severity: .medium, description: "Label", file: "b.swift"),
        ]), detail: nil))
        s.apply(.finalVerdict(wave: 1, verdict: Verdict(approved: true, summary: "Done.", issues: []), detail: nil))
        s.apply(.finished(.approved, detail: "ok"), at: start.addingTimeInterval(754))
        return s
    }

    @Test func countsTasksTimeCostAndProblemsCaught() {
        let state = Self.finished()
        let summary = OrchestraSummary.make(state: state, catalog: Self.catalog, profiles: .standard)
        #expect(summary.merged == 2 && summary.total == 2 && summary.skipped == 0)
        #expect(summary.durationSeconds == 754)
        #expect(summary.outcome == .approved)
        #expect(summary.caughtByReviewers == 2)
        #expect(summary.rejectedRounds == 1)
        #expect(summary.caughtByFinalReview == 1)
        #expect(summary.caughtTotal == 3)
        #expect(summary.tests?.status == .passed)
        #expect(summary.real.calls == 4 && summary.real.measuredCalls == 3)
        #expect(summary.estimatedUSD != nil)
        #expect(summary.agents == ["claude-sonnet", "claude-haiku", "kiro-sonnet", "claude-opus"])
        #expect(state.baseBranch == "main")
    }

    @Test func pricesEverythingAtThePriciestModelUsed() throws {
        // Claude only, so Opus is the priciest and Kiro credits do not enter the numbers.
        let state = Self.finished(t2Executor: "claude-sonnet")
        let summary = OrchestraSummary.make(state: state, catalog: Self.catalog, profiles: .standard)
        let priciest = try #require(summary.priciest)
        #expect(priciest.agentId == "claude-opus")
        #expect(priciest.label == "Opus")
        // t2's executor call was not measured, so its part is the estimate.
        #expect(priciest.usesEstimates)

        // At Opus prices: t1 measured (2.25 + 0.45), the maestro measured (0.225), t2 from its estimates.
        let t2Reviewer = try #require(state.score?.task(id: "t2")?.estimate?.reviewer)
        let opus = try #require(ModelProfiles.standard.profiles["claude-opus"])
        let t2Executor = try #require(state.score?.task(id: "t2")?.estimate?.executor)
        let expected = 2.25 + 0.45 + 0.225
            + ModelProfiles.standard.cost(opus, input: t2Reviewer.tokens.input, output: t2Reviewer.tokens.output)
            + ModelProfiles.standard.cost(opus, input: t2Executor.tokens.input, output: t2Executor.tokens.output)
        #expect(abs(priciest.priciestUSD - expected) < 0.0001)
        let actual = 0.45 + 0.03 + 0.225 + (t2Reviewer.costUSD ?? 0) + (t2Executor.costUSD ?? 0)
        #expect(abs(priciest.actualUSD - actual) < 0.0001)
        #expect(priciest.saving > 0.5)
        #expect(priciest.isMeaningful)
    }

    @Test func onlyThePriciestModelIsNoGainAndNoProfileIsNoComparison() {
        var state = OrchestraState()
        state.apply(.started(orchestraId: "o", request: "x", directory: "/p"))
        state.apply(.planningStarted(agentId: "claude-opus"))
        state.apply(.maestroUsage(Self.call("claude-opus", nil, input: 10_000, output: 1_000, cost: 0.225)))
        let only = OrchestraSummary.make(state: state, catalog: Self.catalog, profiles: .standard).priciest
        #expect(only?.saving == 0)
        #expect(only?.isMeaningful == false)
        #expect(OrchestraSummary.make(state: state, catalog: Self.catalog, profiles: .none).priciest == nil)
    }

    @Test func oldStatesAndRecordsStillDecode() throws {
        // A config saved before the test gate has no runTests: on.
        let json = #"{"request":"x","workingDirectory":"/p","maxRounds":3,"autoApprove":false,"finalReview":true,"maxWaves":2}"#
        let config = try JSONDecoder().decode(OrchestraConfig.self, from: Data(json.utf8))
        #expect(config.runTests && config.testCommand == nil)
        // integrationReady without baseBranch.
        let event = #"{"integrationReady":{"branch":"b","baseCommit":"c"}}"#
        let decoded = try JSONDecoder().decode(OrchestraEvent.self, from: Data(event.utf8))
        #expect(decoded == .integrationReady(branch: "b", baseCommit: "c", baseBranch: nil))
    }
}
