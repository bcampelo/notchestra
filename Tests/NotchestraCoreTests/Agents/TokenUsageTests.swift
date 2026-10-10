import Foundation
import Testing
@testable import NotchestraCore

/// Reading `usage` and `total_cost_usd` from the final event, and what a run records of it.
@Suite struct TokenUsageTests {
    private let claudeSpec = OutputSpec.streamJSON(textPath: "result", errorPath: "is_error", permissionDenialsPath: "permission_denials")
    private let agySpec = OutputSpec.streamJSON(textPath: "result.response", permissionDenialsPath: "result.denied_actions")

    private func fixture(_ name: String) throws -> String {
        try String(contentsOfFile: TestSupport.fixture("stream-json/\(name)"), encoding: .utf8)
    }

    // MARK: Parsing

    @Test func claudeCountsTheThreeInputsAndTakesTheReportedCost() throws {
        let usage = try #require(TokenUsage.parse(output: try fixture("claude-usage.jsonl"), spec: claudeSpec))
        // input_tokens 2 + cache_creation 32799 + cache_read 8503.
        #expect(usage.inputTokens == 41_304)
        #expect(usage.cachedInputTokens == 8_503)
        #expect(usage.outputTokens == 4)
        #expect(usage.reportedCostUSD == 0.13294060000000002)
        #expect(abs(usage.effectiveInputTokens - (32_801 + 850.3)) < 0.001)
    }

    @Test func agyCountsCacheReadsInsideTheInputAndHasNoPrice() throws {
        let usage = try #require(TokenUsage.parse(output: try fixture("agy-usage.jsonl"), spec: agySpec))
        #expect(usage.inputTokens == 11_808)
        #expect(usage.cachedInputTokens == 2_000)
        #expect(usage.outputTokens == 107)
        #expect(usage.reportedCostUSD == nil)
    }

    @Test func jsonAnswersAreReadToo() {
        let json = #"{"type":"result","result":"ok","usage":{"input_tokens":100,"output_tokens":20},"total_cost_usd":0.5}"#
        #expect(TokenUsage.parse(output: json, spec: .json(textPath: "result"))
            == TokenUsage(inputTokens: 100, outputTokens: 20, reportedCostUSD: 0.5))
    }

    @Test func nothingIsInventedWhenTheCLIReportsNothing() throws {
        // Text agents (Kiro, Codex) never have usage.
        #expect(TokenUsage.parse(output: "Done. Changed 2 files.", spec: .text) == nil)
        // A result without usage (the older fixture has only the cost), a stream without result,
        // broken JSON and a usage without token counts.
        #expect(TokenUsage.parse(output: try fixture("claude-review.jsonl"), spec: claudeSpec) == nil)
        #expect(TokenUsage.parse(output: try fixture("claude-no-result.jsonl"), spec: claudeSpec) == nil)
        #expect(TokenUsage.parse(output: "{not json", spec: .json(textPath: "result")) == nil)
        #expect(TokenUsage.from(resultEvent: ["usage": ["service_tier": "standard"]]) == nil)
        // Booleans and negative numbers are not counts.
        #expect(TokenUsage.from(resultEvent: ["usage": ["input_tokens": true, "output_tokens": -3]]) == nil)
    }

    @Test func usagesAdd() {
        let a = TokenUsage(inputTokens: 100, cachedInputTokens: 50, outputTokens: 10, reportedCostUSD: 0.2)
        let b = TokenUsage(inputTokens: 10, outputTokens: 1)
        #expect(a + b == TokenUsage(inputTokens: 110, cachedInputTokens: 50, outputTokens: 11, reportedCostUSD: 0.2))
        // Cached can never be more than the input.
        #expect(TokenUsage(inputTokens: 10, cachedInputTokens: 50, outputTokens: 0).cachedInputTokens == 10)
    }

    // MARK: Calls

    @Test func aCallUsesTheReportedCostThenTheProfileThenNothing() {
        let profiles = ModelProfiles(profiles: [
            "gemini": ModelProfile(label: "G", levels: ModelProfile.levels(3), inputCost: 2, outputCost: 10),
            "kiro": ModelProfile(label: "K", levels: ModelProfile.levels(2), inputCost: 50, outputCost: 250, unit: .credits),
        ], creditPriceUSD: 0.02)
        let agent = { (id: String) in AgentDefinition(id: id, name: id, executable: id, arguments: [], timeoutSeconds: 1) }

        let reported = AgentCall.measured(
            agent: agent("claude"), role: .reviewer, round: 1,
            usage: TokenUsage(inputTokens: 1_000_000, outputTokens: 0, reportedCostUSD: 0.13), profiles: profiles
        )
        #expect(reported.costUSD == 0.13 && reported.costSource == .reported)

        let priced = AgentCall.measured(
            agent: agent("gemini"), role: .reviewer, round: 1,
            usage: TokenUsage(inputTokens: 1_000_000, cachedInputTokens: 500_000, outputTokens: 100_000), profiles: profiles
        )
        // 500k uncached + 50k effective cached = 550k at $2, 100k at $10.
        #expect(abs((priced.costUSD ?? 0) - (1.1 + 1.0)) < 1e-9)
        #expect(priced.costSource == .profile)

        let credits = AgentCall.measured(
            agent: agent("kiro"), role: .executor, round: 1,
            usage: TokenUsage(inputTokens: 1_000_000, outputTokens: 0), profiles: profiles
        )
        #expect(abs((credits.costUSD ?? 0) - 1.0) < 1e-9, "50 credits at $0.02")

        let unknown = AgentCall.measured(
            agent: agent("other"), role: .executor, round: 1, usage: TokenUsage(inputTokens: 10, outputTokens: 1), profiles: profiles
        )
        #expect(unknown.isMeasured && unknown.costUSD == nil && unknown.costSource == nil)

        let none = AgentCall.measured(agent: agent("kiro"), role: .executor, round: 1, usage: nil, profiles: profiles)
        #expect(!none.isMeasured && none.costUSD == nil)
    }

    @Test func totalsSayWhatWasNotMeasured() {
        let measured = AgentCall(agentId: "c", role: .reviewer, round: 1, usage: TokenUsage(inputTokens: 100, outputTokens: 10), costUSD: 0.5, costSource: .reported)
        let unpriced = AgentCall(agentId: "g", role: .reviewer, round: 2, usage: TokenUsage(inputTokens: 100, outputTokens: 10))
        let unmeasured = AgentCall(agentId: "k", role: .executor, round: 1, usage: nil)

        let none = CallTotals([unmeasured, unmeasured])
        #expect(!none.isMeasured && none.costUSD == nil && none.unmeasuredCalls == 2)

        let all = CallTotals([measured, unpriced, unmeasured])
        #expect(all.calls == 3 && all.measuredCalls == 2 && all.unmeasuredCalls == 1 && all.unpricedCalls == 1)
        #expect(all.costUSD == 0.5)
        #expect(all.isPartial)
        #expect(all.inputTokens == 200 && all.outputTokens == 20)
        #expect(CallTotals([measured]) + CallTotals([unmeasured]) == CallTotals([measured, unmeasured]))
        #expect(!CallTotals([measured]).isPartial)
    }

    // MARK: Runs

    @Test func theRunnerReadsTheUsage() async throws {
        let dir = try TempDir()
        let agent = TestSupport.agent(
            script: "fake-stream-json.sh", output: claudeSpec,
            env: ["FAKE_EVENTS": TestSupport.fixture("stream-json/claude-usage.jsonl")]
        )
        let result = try await TestSupport.runner().run(agent, prompt: "review", workingDirectory: dir.url)
        #expect(result.usage?.inputTokens == 41_304)
        #expect(result.usage?.reportedCostUSD == 0.13294060000000002)
        let text = TestSupport.agent(script: "fake-executor.sh")
        #expect(try await TestSupport.runner().run(text, prompt: "x", workingDirectory: dir.url).usage == nil)
    }

    @Test func aRunRecordsEveryCallWithWhatItUsed() async throws {
        let f = try ReviewLoopFixture()
        // Approved in round 1: the text executor (not measured) and the stream-json reviewer (with usage).
        let catalog = f.catalog(
            reviewerScript: "fake-stream-json.sh",
            reviewerEnv: ["FAKE_EVENTS": TestSupport.fixture("stream-json/claude-usage.jsonl")],
            reviewerOutput: claudeSpec
        )
        let events = try await f.run(f.config(), catalog)
        #expect(events.last == .runFinished(.approved))

        // One usage event per call, right before the agent finishes.
        let usages = events.compactMap { event -> AgentCall? in if case .agentUsage(let call) = event { call } else { nil } }
        #expect(usages.map(\.agentId) == ["exec", "rev"])
        #expect(usages[0].usage == nil, "the text executor is not measured")
        #expect(usages[1].usage?.inputTokens == 41_304 && usages[1].costSource == .reported)
        let usageIndex = try #require(events.firstIndex { if case .agentUsage(let c) = $0 { c.agentId == "rev" } else { false } })
        let next = events[usageIndex + 1]
        #expect({ if case .agentFinished("rev", 0, _) = next { true } else { false } }())

        // run.json keeps the calls; the detail rebuilt from disk has them too.
        let record = try f.store.record(runId: "20261007-120000-test")
        #expect(record.calls == usages)
        #expect(record.usage.measuredCalls == 1 && record.usage.unmeasuredCalls == 1)
        #expect(record.usage.costUSD == 0.13294060000000002)
        let detail = try f.store.detail(runId: "20261007-120000-test")
        #expect(detail.calls == usages)
        #expect(detail.usage == record.usage)
    }

    @Test func agyTokensArePricedWithTheProfile() async throws {
        let f = try ReviewLoopFixture()
        let catalog = f.catalog(
            reviewerScript: "fake-stream-json.sh",
            reviewerEnv: ["FAKE_EVENTS": TestSupport.fixture("stream-json/agy-usage.jsonl")],
            reviewerOutput: agySpec
        )
        let profiles = ModelProfiles(profiles: [
            "rev": ModelProfile(label: "Gemini", levels: ModelProfile.levels(3), inputCost: 2, outputCost: 12),
        ])
        let context = RunContext(runId: "20261007-120000-agy", agents: catalog, runner: TestSupport.runner(), store: f.store, profiles: profiles)
        for try await _ in ReviewLoop(config: f.config()).run(context: context) {}
        let call = try #require(f.store.record(runId: "20261007-120000-agy").calls?.last)
        // (11808 - 2000) + 200 effective input at $2, 107 output at $12.
        let expected = (10_008 * 2.0 + 107 * 12.0) / 1_000_000
        #expect(call.costSource == .profile)
        #expect(abs((call.costUSD ?? 0) - expected) < 1e-12)
    }

    @Test func oldEventsAndRecordsWithoutCallsStillDecode() throws {
        let call = AgentCall(agentId: "c", role: nil, round: 0, usage: TokenUsage(inputTokens: 3, outputTokens: 1), costUSD: 0.1, costSource: .reported)
        let data = try JSONEncoder().encode(RunEvent.agentUsage(call))
        #expect(try JSONDecoder().decode(RunEvent.self, from: data) == .agentUsage(call))
        let config = ReviewLoopConfig(executor: "a", reviewer: "b", workingDirectory: "/p", task: "t")
        let old = RunRecord(runId: "r", workflow: "review-loop", config: config, startedAt: Date(timeIntervalSince1970: 0))
        let decoded = try RunStore.decoder().decode(RunRecord.self, from: RunStore.encoder(pretty: false).encode(old))
        #expect(decoded.calls == nil)
        #expect(decoded.usage == CallTotals())
    }
}
