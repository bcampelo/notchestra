import Foundation
import Testing
@testable import NotchestraCore

/// Estimated cost per task and plan, refined by the real tokens of the history, and the summary
/// with estimated and real per agent.
@Suite struct CostEstimatorTests {
    private static func agent(_ id: String, family: String = "x") -> AgentDefinition {
        AgentDefinition(id: id, name: id, executable: id, arguments: ["{prompt}"], timeoutSeconds: 1, family: family)
    }

    let catalog = AgentCatalog(agents: [
        agent("sonnet", family: "anthropic"), agent("opus", family: "anthropic"), agent("kiro", family: "anthropic"),
        agent("gemini", family: "google"), agent("bare"),
    ])

    let profiles = ModelProfiles(profiles: [
        "sonnet": ModelProfile(label: "Sonnet", levels: ModelProfile.levels(3), inputCost: 3, outputCost: 15),
        "opus": ModelProfile(label: "Opus", levels: ModelProfile.levels(3), inputCost: 15, outputCost: 75),
        "kiro": ModelProfile(label: "Kiro", levels: ModelProfile.levels(2), inputCost: 50, outputCost: 250, unit: .credits),
        "gemini": ModelProfile(label: "Gemini", levels: ModelProfile.levels(3), inputCost: 2, outputCost: 12),
    ], creditPriceUSD: 0.02)

    var estimator: CostEstimator { CostEstimator(catalog: catalog, profiles: profiles) }

    // MARK: Tokens

    @Test func defaultTokensGrowWithComplexityAndDependOnTheKind() {
        let one = TokenEstimate.standard(role: .executor, kind: .code, complexity: 1)
        let two = TokenEstimate.standard(role: .executor, kind: .code, complexity: 2)
        let three = TokenEstimate.standard(role: .executor, kind: .code, complexity: 3)
        #expect(one.input < two.input && two.input < three.input)
        #expect(one.output < two.output && two.output < three.output)
        #expect(two == TokenEstimate(input: 250_000, output: 15_000))
        // Docs weigh less than code, refactors more; the reviewer less than the executor.
        #expect(TokenEstimate.standard(role: .executor, kind: .docs, complexity: 2).input == 150_000)
        #expect(TokenEstimate.standard(role: .executor, kind: .refactor, complexity: 2).input > two.input)
        #expect(TokenEstimate.standard(role: .reviewer, kind: .code, complexity: 2).input < two.input)
        // Out of range is clamped.
        #expect(TokenEstimate.standard(role: .executor, kind: .code, complexity: 9) == three)
        #expect(TokenEstimate.standard(role: .executor, kind: .code, complexity: 0) == one)
    }

    @Test func historyAveragesReplaceTheDefaults() {
        var history = RoutingHistory()
        let measured = { (input: Int, output: Int) in
            CallTotals([AgentCall(agentId: "sonnet", role: .executor, round: 1, usage: TokenUsage(inputTokens: input, outputTokens: output))])
        }
        history.addTokens(agentId: "sonnet", role: .executor, kind: .code, complexity: 2, totals: measured(100_000, 4_000))
        history.addTokens(agentId: "sonnet", role: .executor, kind: .code, complexity: 2, totals: measured(300_000, 8_000))
        // A run with an unmeasured call does not count.
        history.addTokens(agentId: "sonnet", role: .executor, kind: .code, complexity: 2, totals: CallTotals([
            AgentCall(agentId: "sonnet", role: .executor, round: 1, usage: TokenUsage(inputTokens: 1, outputTokens: 1)),
            AgentCall(agentId: "sonnet", role: .executor, round: 2, usage: nil),
        ]))

        let (own, source) = history.tokenEstimate(agentId: "sonnet", role: .executor, kind: .code, complexity: 2)
        #expect(own == TokenEstimate(input: 200_000, output: 6_000))
        #expect(source == .history(samples: 2))
        // Another agent without its own history gets the average of the others in the same bucket.
        let (similar, similarSource) = history.tokenEstimate(agentId: "kiro", role: .executor, kind: .code, complexity: 2)
        #expect(similar == own && similarSource == .similar(samples: 2))
        // Another role, kind or complexity: the defaults.
        #expect(history.tokenEstimate(agentId: "sonnet", role: .reviewer, kind: .code, complexity: 2).1 == .standard)
        #expect(history.tokenEstimate(agentId: "sonnet", role: .executor, kind: .code, complexity: 3).1 == .standard)
    }

    @Test func historyReadsTheTokensOfFinishedTaskRuns() {
        let task = ScoreTask(id: "t1", title: "t1", kind: .tests, complexity: 1)
        var orchestra = OrchestraRecord(
            orchestraId: "o1", config: OrchestraConfig(request: "r", workingDirectory: "/p"), startedAt: Date(timeIntervalSince1970: 0)
        )
        orchestra.score = Score(request: "r", tasks: [task])
        orchestra.tasks = ["t1": .init(status: .merged, runIds: ["r1", "r2", "r3"], commit: nil, detail: nil)]
        func run(_ id: String, outcome: RunOutcome?, calls: [AgentCall]?) -> RunRecord {
            RunRecord(
                runId: id, workflow: "review-loop",
                config: ReviewLoopConfig(executor: "sonnet", reviewer: "gemini", workingDirectory: "/w/o1/t1", task: "t"),
                startedAt: Date(timeIntervalSince1970: 0), finishedAt: outcome == nil ? nil : Date(timeIntervalSince1970: 1),
                outcome: outcome, rounds: 1, calls: calls
            )
        }
        let calls = [
            AgentCall(agentId: "sonnet", role: .executor, round: 1, usage: TokenUsage(inputTokens: 40_000, outputTokens: 2_000)),
            AgentCall(agentId: "gemini", role: .reviewer, round: 1, usage: TokenUsage(inputTokens: 10_000, outputTokens: 500)),
        ]
        let history = RoutingHistory.build(orchestras: [orchestra], runs: [
            run("r1", outcome: .approved, calls: calls),
            run("r2", outcome: .cancelled, calls: calls),
            run("r3", outcome: nil, calls: calls),
        ])
        let executor = history.tokens[.init(agentId: "sonnet", role: .executor, kind: .tests, complexity: 1)]
        #expect(executor == .init(samples: 1, input: 40_000, output: 2_000), "cancelled and open runs are left out")
        let reviewer = history.tokens[.init(agentId: "gemini", role: .reviewer, kind: .tests, complexity: 1)]
        #expect(reviewer == .init(samples: 1, input: 10_000, output: 500))
    }

    // MARK: Prices

    @Test func estimateIsTokensTimesTheProfile() throws {
        let task = ScoreTask(id: "t1", title: "t", kind: .code, complexity: 2, executor: "kiro", reviewer: "sonnet")
        let estimate = try #require(estimator.estimate(task))
        // Kiro: 250k at 50 credits + 15k at 250 credits, at $0.02.
        let kiro = (250_000 * 50.0 + 15_000 * 250.0) / 1_000_000 * 0.02
        // Sonnet reviewing: 100k at $3 + 4k at $15.
        let sonnet = (100_000 * 3.0 + 4_000 * 15.0) / 1_000_000
        #expect(abs((estimate.executor?.costUSD ?? 0) - kiro) < 1e-12)
        #expect(abs((estimate.reviewer?.costUSD ?? 0) - sonnet) < 1e-12)
        #expect(abs((estimate.costUSD ?? 0) - (kiro + sonnet)) < 1e-12)
        #expect(estimate.isComplete)
        #expect(estimate.executor?.source == .standard)

        // An agent without a profile has tokens but no price; the total is what has a price.
        let bare = try #require(estimator.estimate(ScoreTask(id: "t2", title: "t", executor: "bare", reviewer: "sonnet")))
        #expect(bare.executor?.costUSD == nil && bare.executor?.tokens.input == 250_000)
        #expect(!bare.isComplete && bare.costUSD == bare.reviewer?.costUSD)
        // Without agents there is nothing to estimate.
        #expect(estimator.estimate(ScoreTask(id: "t3", title: "t")) == nil)
    }

    @Test func realTokensChangeTheEstimate() throws {
        var history = RoutingHistory()
        history.addTokens(agentId: "sonnet", role: .executor, kind: .code, complexity: 2, totals: CallTotals([
            AgentCall(agentId: "sonnet", role: .executor, round: 1, usage: TokenUsage(inputTokens: 1_000_000, outputTokens: 0)),
        ]))
        let refined = CostEstimator(catalog: catalog, profiles: profiles, history: history)
        let task = ScoreTask(id: "t1", title: "t", kind: .code, complexity: 2, executor: "sonnet", reviewer: "gemini")
        let part = try #require(refined.estimate(task)?.executor)
        #expect(part.source == .history(samples: 1))
        #expect(part.costUSD == 3)
    }

    // MARK: Router and editor

    @Test func routerComparesTheEstimatedCostAndFillsTheEstimate() throws {
        let policy = RoutingPolicy(
            maestro: ["opus"], executors: [.init(agents: ["opus", "sonnet"])], reviewers: [.init(agents: ["gemini"])],
            conflictResolvers: ["opus"]
        )
        let task = ScoreTask(id: "t1", title: "t", kind: .code, complexity: 3)
        let router = Router(policy: policy, catalog: catalog, profiles: profiles)
        #expect(router.route(task).executor == "sonnet")

        // With history, Opus finishes this kind of task with a tenth of Sonnet's tokens, so it is
        // estimated cheaper and wins.
        var history = RoutingHistory()
        let calls = { (id: String, input: Int) in
            CallTotals([AgentCall(agentId: id, role: .executor, round: 1, usage: TokenUsage(inputTokens: input, outputTokens: 0))])
        }
        history.addTokens(agentId: "opus", role: .executor, kind: .code, complexity: 3, totals: calls("opus", 50_000))
        history.addTokens(agentId: "sonnet", role: .executor, kind: .code, complexity: 3, totals: calls("sonnet", 1_000_000))
        let refined = Router(policy: policy, catalog: catalog, profiles: profiles, history: history)
        let decision = refined.route(task)
        #expect(decision.executor == "opus")
        #expect(decision.reason.choice?.unitCost == 0.75)
        #expect(decision.reason.choice?.runnerUpCost == 3)

        // Routing a score leaves the estimate in every task.
        let routed = refined.route(Score(request: "r", tasks: [task, ScoreTask(id: "t2", title: "t", kind: .docs, complexity: 1)]))
        for routedTask in routed.tasks {
            #expect(routedTask.estimate == refined.estimator.estimate(routedTask))
            #expect(routedTask.estimate?.executor?.agentId == routedTask.executor)
            #expect(routedTask.estimate?.reviewer?.agentId == routedTask.reviewer)
        }
    }

    @Test func editingThePlanKeepsTheEstimateUpToDate() throws {
        let policy = RoutingPolicy(
            maestro: ["opus"], executors: [.init(agents: ["sonnet", "opus"])], reviewers: [.init(agents: ["gemini", "sonnet"])],
            conflictResolvers: ["opus"]
        )
        let router = Router(policy: policy, catalog: catalog, profiles: profiles)
        let score = router.route(Score(request: "r", tasks: [ScoreTask(id: "t1", title: "t", kind: .code, complexity: 2)]))
        var editor = ScoreEditor(score: score, router: router)
        #expect(!editor.isModified)
        let before = try #require(editor.score.tasks[0].estimate?.costUSD)

        editor.setExecutor("opus", for: "t1")
        #expect(editor.score.tasks[0].estimate?.executor?.agentId == "opus")
        #expect((editor.score.tasks[0].estimate?.costUSD ?? 0) > before)

        editor.setComplexity(1, for: "t1")
        #expect(editor.score.tasks[0].estimate == router.estimator.estimate(editor.score.tasks[0]))
        editor.setReviewer("sonnet", for: "t1")
        #expect(editor.score.tasks[0].estimate?.reviewer?.agentId == "sonnet")
        let added = editor.addTask()
        #expect(editor.score.tasks.first { $0.id == added }?.estimate != nil)
    }

    // MARK: Summary

    @Test func summaryHasEstimatedAndRealPerAgentAndTask() throws {
        var t1 = ScoreTask(id: "t1", title: "a", executor: "kiro", reviewer: "sonnet")
        var t2 = ScoreTask(id: "t2", title: "b", executor: "gemini", reviewer: "sonnet")
        t1.estimate = estimator.estimate(t1)
        t2.estimate = estimator.estimate(t2)
        let score = Score(request: "r", tasks: [t1, t2])

        let plan = CostSummary.estimate(of: score)
        #expect(plan.agents.map(\.agentId) == ["kiro", "sonnet", "gemini"])
        #expect(plan.agents.allSatisfy { !$0.real.isMeasured })
        let sonnet = try #require(plan.agent("sonnet")?.estimatedUSD)
        #expect(abs(sonnet - 2 * (t1.estimate?.reviewer?.costUSD ?? 0)) < 1e-12, "the reviewer of both tasks")
        #expect(abs((plan.estimatedUSD ?? 0) - ((t1.estimate?.costUSD ?? 0) + (t2.estimate?.costUSD ?? 0))) < 1e-12)
        #expect(CostSummary.unpricedTasks(in: score).isEmpty)

        let usage = TokenUsage(inputTokens: 1_000, outputTokens: 100)
        let summary = CostSummary.make(
            score: score,
            taskCalls: [
                "t1": [
                    AgentCall(agentId: "kiro", role: .executor, round: 1, usage: nil),
                    AgentCall(agentId: "sonnet", role: .reviewer, round: 1, usage: usage, costUSD: 0.2, costSource: .reported),
                ],
                "t2": [AgentCall(agentId: "gemini", role: .executor, round: 1, usage: usage, costUSD: 0.05, costSource: .profile)],
            ],
            maestroCalls: [AgentCall(agentId: "opus", role: nil, round: 0, usage: usage, costUSD: 0.4, costSource: .reported)]
        )
        #expect(summary.agents.map(\.agentId) == ["kiro", "sonnet", "gemini", "opus"])
        #expect(summary.agent("kiro")?.real.isMeasured == false, "Kiro stays not measured")
        #expect(summary.agent("kiro")?.estimatedUSD == t1.estimate?.executor?.costUSD)
        #expect(summary.agent("sonnet")?.real.costUSD == 0.2)
        #expect(summary.agent("opus")?.estimatedUSD == nil && summary.agent("opus")?.real.costUSD == 0.4)
        #expect(summary.maestro.costUSD == 0.4)
        #expect(summary.task("t1")?.real.unmeasuredCalls == 1 && summary.task("t1")?.real.costUSD == 0.2)
        #expect(summary.task("t2")?.estimatedUSD == t2.estimate?.costUSD)
        #expect(abs((summary.real.costUSD ?? 0) - 0.65) < 1e-12)
        #expect(summary.real.unmeasuredCalls == 1)
    }

    @Test func stateAndRecordKeepTheCallsOfTasksAndMaestro() throws {
        var task = ScoreTask(id: "t1", title: "a", executor: "kiro", reviewer: "sonnet")
        task.estimate = estimator.estimate(task)
        let usage = TokenUsage(inputTokens: 1_000, outputTokens: 100)
        let review = AgentCall(agentId: "sonnet", role: .reviewer, round: 1, usage: usage, costUSD: 0.2, costSource: .reported)
        let plan = AgentCall(agentId: "opus", role: nil, round: 0, usage: usage, costUSD: 0.4, costSource: .reported)
        let events: [OrchestraEvent] = [
            .started(orchestraId: "o1", request: "r", directory: "/p"),
            .planningStarted(agentId: "opus"),
            .maestroUsage(plan),
            .planReady(Score(request: "r", tasks: [task])),
            .planApproved(Score(request: "r", tasks: [task])),
            .taskStarted(taskId: "t1", runId: "run1", executor: "kiro", reviewer: "sonnet", attempt: 1, purpose: .work),
            .taskRun(taskId: "t1", event: .agentUsage(AgentCall(agentId: "kiro", role: .executor, round: 1, usage: nil))),
            .taskRun(taskId: "t1", event: .agentUsage(review)),
            .taskMerged(taskId: "t1", commit: "abc"),
            .finished(.completed, detail: nil),
        ]
        var state = OrchestraState()
        for event in events { state.apply(event) }
        #expect(state.maestroCalls == [plan])
        #expect(state.progress(of: "t1").calls.count == 2)
        #expect(state.costSummary.agent("sonnet")?.real.costUSD == 0.2)

        // Stored: the recorder writes the calls and the summary to orchestra.json.
        let dir = try TempDir()
        let store = OrchestraStore(root: dir.url)
        let recorder = OrchestraRecorder(
            store: store, record: OrchestraRecord(orchestraId: "o1", config: OrchestraConfig(request: "r", workingDirectory: "/p"), startedAt: Date())
        )
        for event in events { recorder.record(event) }
        let record = try store.record(id: "o1")
        #expect(record.maestroCalls == [plan])
        #expect(record.tasks["t1"]?.calls?.count == 2)
        #expect(record.costs == state.costSummary)
        #expect(record.score?.tasks.first?.estimate == task.estimate)
        // The summary at the end: estimated and real per agent.
        let costs = try #require(record.costs)
        #expect(costs.agents.map(\.agentId) == ["kiro", "sonnet", "opus"])
        #expect(costs.agent("kiro")?.estimatedUSD != nil && costs.agent("kiro")?.real.isMeasured == false)
        // Replayed from events.jsonl: same.
        #expect(try store.state(id: "o1").costSummary == costs)
    }
}
