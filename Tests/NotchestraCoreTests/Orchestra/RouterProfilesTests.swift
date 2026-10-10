import Foundation
import Testing
@testable import NotchestraCore

/// The router with model profiles: filter by level, cheapest capable, tie-breaks, demotion by the
/// record and the reviewer.
@Suite struct RouterProfilesTests {
    private static func agent(_ id: String, _ executable: String, family: String) -> AgentDefinition {
        AgentDefinition(id: id, name: id, executable: executable, arguments: ["{prompt}"], timeoutSeconds: 1, family: family)
    }

    let catalog = AgentCatalog(agents: [
        agent("opus", "kiro-cli", family: "anthropic"),
        agent("sonnet", "kiro-cli", family: "anthropic"),
        agent("haiku", "kiro-cli", family: "anthropic"),
        agent("flash", "agy", family: "google"),
        agent("unknown", "other-cli", family: "other"),
        agent("rev-strong", "claude", family: "anthropic"),
        agent("rev-cheap", "codex", family: "openai"),
        agent("rev-weak", "agy", family: "google"),
    ])

    /// Costs in dollars, input = output, so the unit cost is the number itself.
    static func profile(_ label: String, _ level: Int, cost: Double, speed: Double = 1, _ overrides: [TaskKind: Int] = [:]) -> ModelProfile {
        ModelProfile(label: label, levels: ModelProfile.levels(level, overrides), inputCost: cost, outputCost: cost, speed: speed)
    }

    let profiles = ModelProfiles(profiles: [
        "opus": profile("Opus", 3, cost: 15),
        "sonnet": profile("Sonnet", 2, cost: 3, [.code: 3]),
        "haiku": profile("Haiku", 1, cost: 1, [.docs: 2]),
        "flash": profile("Flash", 1, cost: 0.5, [.docs: 2]),
        "rev-strong": profile("Strong", 3, cost: 10),
        "rev-cheap": profile("Cheap", 3, cost: 2),
        "rev-weak": profile("Weak", 1, cost: 0.1),
    ])

    func policy(executors: [String] = ["opus", "sonnet", "haiku", "flash"], reviewers: [String] = ["rev-strong", "rev-cheap", "rev-weak"]) -> RoutingPolicy {
        RoutingPolicy(maestro: ["opus"], executors: [.init(agents: executors)], reviewers: [.init(agents: reviewers)], conflictResolvers: ["opus"])
    }

    func router(
        policy: RoutingPolicy? = nil, statuses: [String: AgentStatus] = [:], profiles: ModelProfiles? = nil,
        history: RoutingHistory = .empty
    ) -> Router {
        Router(policy: policy ?? self.policy(), catalog: catalog, statuses: statuses, profiles: profiles ?? self.profiles,
               history: history, now: Date(timeIntervalSince1970: 1_000_000))
    }

    func task(_ kind: TaskKind = .code, _ complexity: Int = 2, suggested: String? = nil) -> ScoreTask {
        ScoreTask(id: "t1", title: "t1", kind: kind, complexity: complexity, suggestedAgent: suggested)
    }

    // MARK: Level and cost

    @Test func picksTheCheapestAgentThatReachesTheLevel() throws {
        // Code 2: opus (3) and sonnet (3) reach it; haiku and flash (1) do not, however cheap.
        let decision = router().route(task(.code, 2))
        #expect(decision.executor == "sonnet")
        let choice = try #require(decision.reason.choice)
        #expect(choice.requiredLevel == 2 && choice.level == 3)
        #expect(choice.runnerUp == "opus" && choice.runnerUpLabel == "Opus")
        #expect(choice.saving == .times(5))
        #expect(decision.reason.description.hasPrefix("Sonnet. Handles complexity 2 and costs 5x less than Opus."))
        // Code 3 is still Sonnet (level 3 in code); refactor 3 needs Opus.
        #expect(router().route(task(.code, 3)).executor == "sonnet")
        #expect(router().route(task(.refactor, 3)).executor == "opus")
        // Docs 2: flash and haiku reach it; flash is cheaper.
        let docs = router().route(task(.docs, 2))
        #expect(docs.executor == "flash")
        #expect(docs.reason.choice?.saving == .times(2))
        // Docs 1: same.
        #expect(router().route(task(.docs, 1)).executor == "flash")
    }

    @Test func neverDropsBelowTheLevelToSave() throws {
        // Only haiku and opus allowed, research 2: haiku is level 1, so opus even at 15x the price.
        let decision = router(policy: policy(executors: ["haiku", "opus"])).route(task(.research, 2))
        #expect(decision.executor == "opus")
        #expect(decision.reason.choice?.runnerUp == nil)
        #expect(decision.reason.description.contains("the only capable agent available"))
        // Opus not installed: nobody reaches level 2, so the strongest left, flagged.
        let weak = router(policy: policy(executors: ["haiku", "flash"]), statuses: ["opus": .init(isInstalled: false)])
            .route(task(.code, 3))
        #expect(weak.executor == "flash" || weak.executor == "haiku")
        #expect(weak.reason.choice?.belowLevel == true)
        // Between two below the level, the stronger one, then the cheaper.
        let mixed = ModelProfiles(profiles: profiles.profiles.merging(["haiku": Self.profile("Haiku", 2, cost: 1)]) { $1 })
        #expect(router(policy: policy(executors: ["flash", "haiku"]), profiles: mixed).route(task(.code, 3)).executor == "haiku")
    }

    @Test func agentsWithoutProfileComeAfterTheCapableOnesAndBeforeTheWeakOnes() {
        // "unknown" is first in routing.json but has no profile: sonnet (capable) wins.
        #expect(router(policy: policy(executors: ["unknown", "opus", "sonnet"])).route(task(.code, 2)).executor == "sonnet")
        // Only weak profiled agents besides it: the unknown one wins, in routing.json order.
        let decision = router(policy: policy(executors: ["haiku", "unknown"])).route(task(.code, 3))
        #expect(decision.executor == "unknown")
        #expect(decision.reason.choice == nil)
        #expect(decision.reason.executorSource == .policy)
        // Without any profile it is the routing.json order, as before.
        #expect(router(profiles: ModelProfiles.none).route(task(.code, 3)).executor == "opus")
    }

    @Test func routingJsonStaysTheAllowList() {
        // Sonnet is cheaper, but routing.json does not allow it for this task.
        #expect(router(policy: policy(executors: ["opus", "haiku"])).route(task(.code, 2)).executor == "opus")
        // Unavailable agents are still skipped, with the reason.
        let skipped = router(statuses: ["sonnet": .init(failedLastCheck: true)]).route(task(.code, 2))
        #expect(skipped.executor == "opus")
        #expect(skipped.reason.skipped.contains(.init(agentId: "sonnet", reason: .failedLastCheck)))
        // The limit per agent still sends a busy cheap agent to the end of the line.
        let busy = router().route(task(.code, 2), busy: ["sonnet": 2])
        #expect(busy.executor == "opus")
        #expect(busy.reason.skipped.contains(.init(agentId: "sonnet", reason: .atLimit(2))))
    }

    // MARK: Ties

    @Test func tieGoesToTheBetterRecordThenTheFasterThenTheMaestro() throws {
        let twins = ModelProfiles(profiles: [
            "opus": Self.profile("A", 3, cost: 5, speed: 1),
            "sonnet": Self.profile("B", 3, cost: 5, speed: 2),
        ])
        let p = policy(executors: ["opus", "sonnet"])
        // Same cost, no record: the faster.
        let fast = router(policy: p, profiles: twins).route(task(.code, 2))
        #expect(fast.executor == "sonnet")
        #expect(fast.reason.choice?.tieBreak == .speed)
        #expect(fast.reason.choice?.saving == .same)
        // A better record beats speed.
        var history = RoutingHistory()
        for _ in 0..<3 { history.add(agentId: "opus", kind: .code, complexity: 2, outcome: .approved, rounds: 1) }
        for outcome in [RunOutcome.approved, .approved, .maxRoundsReached] {
            history.add(agentId: "sonnet", kind: .code, complexity: 2, outcome: outcome, rounds: 2)
        }
        let record = router(policy: p, profiles: twins, history: history).route(task(.code, 2))
        #expect(record.executor == "opus")
        #expect(record.reason.choice?.tieBreak == .history)
        #expect(record.reason.description.contains("same cost as B, better record"))
        // Same speed too: the maestro's suggestion.
        let same = ModelProfiles(profiles: ["opus": Self.profile("A", 3, cost: 5), "sonnet": Self.profile("B", 3, cost: 5)])
        let suggested = router(policy: p, profiles: same).route(task(.code, 2, suggested: "sonnet"))
        #expect(suggested.executor == "sonnet")
        #expect(suggested.reason.executorSource == .maestro)
        #expect(suggested.reason.choice?.tieBreak == .maestro)
        // Nothing else: routing.json order.
        let order = router(policy: p, profiles: same).route(task(.code, 2))
        #expect(order.executor == "opus")
        #expect(order.reason.choice?.tieBreak == .order)
    }

    @Test func theMaestroSuggestionDoesNotBeatACheaperCapableAgent() {
        let decision = router().route(task(.code, 2, suggested: "opus"))
        #expect(decision.executor == "sonnet")
        #expect(decision.reason.executorSource == .policy)
    }

    // MARK: History

    @Test func aBadRecordCountsAsOneLevelLower() throws {
        var history = RoutingHistory()
        for outcome in [RunOutcome.approved, .approved, .maxRoundsReached, .maxRoundsReached, .executorFailed] {
            history.add(agentId: "sonnet", kind: .code, complexity: 2, outcome: outcome, rounds: 3)
        }
        #expect(history.demotion(agentId: "sonnet", kind: .code, complexity: 2)?.approved == 2)
        // Sonnet is level 3 in code; one less is still 2, enough for complexity 2.
        #expect(router(history: history).route(task(.code, 2)).executor == "sonnet")
        // For complexity 3 it would be the bucket (code, 3), which has no record: still Sonnet.
        #expect(router(history: history).route(task(.code, 3)).executor == "sonnet")
        // A record in (code, 3) drops it to 2 there: Opus takes the task and the reason says why.
        var hard = RoutingHistory()
        for outcome in [RunOutcome.approved, .approved, .maxRoundsReached, .maxRoundsReached, .executorFailed] {
            hard.add(agentId: "sonnet", kind: .code, complexity: 3, outcome: outcome, rounds: 3)
        }
        let decision = router(history: hard).route(task(.code, 3))
        #expect(decision.executor == "opus")
        let demoted = try #require(decision.reason.choice?.demoted.first)
        #expect(demoted == .init(agentId: "sonnet", label: "Sonnet", kind: .code, complexity: 3, approved: 2, samples: 5))
        #expect(decision.reason.description.contains("Sonnet passed over: approved 2 of 5 in code level 3."))
        // Docs: other buckets are untouched.
        #expect(router(history: hard).route(task(.docs, 2)).executor == "flash")
    }

    @Test func historyNeedsThreeSamplesAndCountsOnlyTheExecutorsFault() {
        var history = RoutingHistory()
        history.add(agentId: "a", kind: .code, complexity: 2, outcome: .maxRoundsReached, rounds: 3)
        history.add(agentId: "a", kind: .code, complexity: 2, outcome: .executorFailed, rounds: 1)
        // The reviewer failing or a cancel says nothing about the executor.
        history.add(agentId: "a", kind: .code, complexity: 2, outcome: .reviewerFailed, rounds: 1)
        history.add(agentId: "a", kind: .code, complexity: 2, outcome: .cancelled, rounds: 1)
        history.add(agentId: "a", kind: .code, complexity: 2, outcome: .invalidVerdict, rounds: 1)
        let stats = history.stats(agentId: "a", kind: .code, complexity: 2)
        #expect(stats == .init(samples: 2, approved: 0, approvedFirstRound: 0, rounds: 4, failures: 1))
        #expect(history.demotion(agentId: "a", kind: .code, complexity: 2) == nil)
        history.add(agentId: "a", kind: .code, complexity: 2, outcome: .approved, rounds: 1)
        #expect(history.demotion(agentId: "a", kind: .code, complexity: 2)?.samples == 3)
        // 60% approved is enough.
        var fine = RoutingHistory()
        for outcome in [RunOutcome.approved, .approved, .approved, .maxRoundsReached, .executorFailed] {
            fine.add(agentId: "b", kind: .ui, complexity: 1, outcome: outcome, rounds: 2)
        }
        #expect(fine.demotion(agentId: "b", kind: .ui, complexity: 1) == nil)
        #expect(fine.stats(agentId: "b", kind: .ui, complexity: 1)?.approvedFirstRound == 0)
    }

    @Test func historyIsBuiltFromOrchestrasAndTheirRuns() throws {
        let now = Date(timeIntervalSince1970: 1_000_000)
        func run(_ id: String, executor: String, _ outcome: RunOutcome?, rounds: Int, directory: String = "/w/o1/t1") -> RunRecord {
            RunRecord(
                runId: id, workflow: ReviewLoop.name,
                config: ReviewLoopConfig(executor: executor, reviewer: "rev", workingDirectory: directory, task: "x"),
                startedAt: now, outcome: outcome, rounds: rounds
            )
        }
        var record = OrchestraRecord(
            orchestraId: "o1", config: OrchestraConfig(request: "r", workingDirectory: "/p"), startedAt: now
        )
        record.score = Score(request: "r", summary: "", tasks: [
            ScoreTask(id: "t1", title: "a", kind: .ui, complexity: 3),
            ScoreTask(id: "t2", title: "b", kind: .docs, complexity: 1),
        ])
        record.tasks = [
            "t1": .init(status: .merged, runIds: ["r1", "r2", "r3", "r4"]),
            "t2": .init(status: .merged, runIds: ["r5"]),
        ]
        let runs = [
            run("r1", executor: "haiku", .maxRoundsReached, rounds: 3),
            run("r2", executor: "sonnet", .approved, rounds: 1),
            // A conflict fix is another job.
            run("r3", executor: "opus", .approved, rounds: 1, directory: "/w/o1/t1-fix"),
            // Still open.
            run("r4", executor: "sonnet", nil, rounds: 1),
            run("r5", executor: "flash", .approved, rounds: 2),
        ]
        let history = RoutingHistory.build(orchestras: [record], runs: runs)
        #expect(history.buckets.count == 3)
        #expect(history.stats(agentId: "haiku", kind: .ui, complexity: 3) == .init(samples: 1, rounds: 3))
        #expect(history.stats(agentId: "sonnet", kind: .ui, complexity: 3) == .init(samples: 1, approved: 1, approvedFirstRound: 1, rounds: 1))
        #expect(history.stats(agentId: "flash", kind: .docs, complexity: 1) == .init(samples: 1, approved: 1, rounds: 2))
        #expect(history.stats(agentId: "opus", kind: .ui, complexity: 3) == nil)
    }

    @Test func historyLoadsFromTheStores() throws {
        let dir = try TempDir()
        let runs = RunStore(root: dir.file("runs"))
        let orchestras = OrchestraStore(root: dir.file("orchestras"))
        let now = Date(timeIntervalSince1970: 1_000_000)
        var record = OrchestraRecord(orchestraId: "o1", config: OrchestraConfig(request: "r", workingDirectory: "/p"), startedAt: now)
        record.score = Score(request: "r", summary: "", tasks: [ScoreTask(id: "t1", title: "a", kind: .code, complexity: 2)])
        record.tasks = ["t1": .init(status: .merged, runIds: ["20261009-100000-aaaa"])]
        try orchestras.save(record)
        try runs.save(RunRecord(
            runId: "20261009-100000-aaaa", workflow: ReviewLoop.name,
            config: ReviewLoopConfig(executor: "sonnet", reviewer: "rev", workingDirectory: "/w/o1/t1", task: "x"),
            startedAt: now, finishedAt: now, outcome: .approved, rounds: 2
        ))
        let history = RoutingHistory.load(orchestras: orchestras, runs: runs)
        #expect(history.stats(agentId: "sonnet", kind: .code, complexity: 2) == .init(samples: 1, approved: 1, rounds: 2))
    }

    // MARK: Reviewer

    @Test func reviewerByLevelThenAnotherFamilyThenCost() throws {
        // Executor sonnet (anthropic). rev-cheap (openai, level 3, $2) beats rev-strong (same family)
        // and rev-weak (cheapest, but level 1).
        let decision = router().route(task(.code, 2))
        #expect(decision.reviewer == "rev-cheap")
        #expect(decision.reason.reviewerOtherFamily)
        #expect(decision.reason.reviewerChoice == .init(label: "Cheap", level: 3, requiredLevel: 2))
        // Code 1: flash (google) executes; rev-weak reaches the level and is cheaper, but it is
        // google too, so rev-cheap.
        let small = router().route(task(.code, 1))
        #expect(small.executor == "flash")
        #expect(small.reviewer == "rev-cheap")
        // With a Kiro executor rev-weak is of another family, capable and cheapest.
        #expect(router(policy: policy(executors: ["haiku"])).route(task(.code, 1)).reviewer == "rev-weak")
        // rev-cheap out: rev-weak is of another family but below the level, so the capable
        // same-family reviewer wins.
        let noCheap = router(statuses: ["rev-cheap": .init(isInstalled: false)]).route(task(.code, 2))
        #expect(noCheap.reviewer == "rev-strong")
        #expect(!noCheap.reason.reviewerOtherFamily)
        // Only a weak reviewer left: it reviews, flagged.
        let weak = router(statuses: ["rev-cheap": .init(isInstalled: false), "rev-strong": .init(isInstalled: false)])
            .route(task(.code, 2))
        #expect(weak.reviewer == "rev-weak")
        #expect(weak.reason.reviewerChoice?.belowLevel == true)
        #expect(weak.reason.description.contains("No reviewer reaches level 2; Weak is the strongest available."))
        // Never the executor.
        let p = policy(executors: ["opus"], reviewers: ["opus", "rev-cheap"])
        let selfReview = router(policy: p).route(task(.code, 2))
        #expect(selfReview.reviewer == "rev-cheap")
        #expect(selfReview.reason.skipped.contains(.init(agentId: "opus", reason: .sameAsExecutor)) == false)
    }

    // MARK: Reasons

    @Test func savingIsTimesOrPercent() {
        func saving(_ cost: Double, _ other: Double) -> RoutingReason.Saving? {
            RoutingReason.Choice(requiredLevel: 2, kind: .code, label: "A", level: 2, unitCost: cost, runnerUpCost: other).saving
        }
        #expect(saving(3, 15) == .times(5))
        #expect(saving(2, 4) == .times(2))
        #expect(saving(2.34, 3.96) == .percent(41))
        #expect(saving(5, 5) == .same)
        #expect(saving(5, 5.01) == .same)
        #expect(RoutingReason.Choice(requiredLevel: 2, kind: .code, label: "A", level: 2, unitCost: 1).saving == nil)
    }

    @Test func choiceIsDroppedWhenTheUserPicksTheAgent() throws {
        let score = Score(request: "r", summary: "", tasks: [task(.code, 2)])
        var editor = ScoreEditor(score: router().route(score), router: router())
        #expect(editor.score.tasks[0].routing?.choice != nil)
        editor.setExecutor("opus", for: "t1")
        #expect(editor.score.tasks[0].routing?.choice == nil)
        #expect(editor.score.tasks[0].routing?.description.hasPrefix("Executor chosen by you.") == true)
    }

    @Test func reasonsDecodeFromPlansSavedBeforeTheProfiles() throws {
        let old = #"{"executorSource": "policy", "reviewerSource": "policy", "reviewerOtherFamily": true, "overLimit": false, "skipped": []}"#
        let reason = try JSONDecoder().decode(RoutingReason.self, from: Data(old.utf8))
        #expect(reason.choice == nil && reason.reviewerChoice == nil)
        let routed = router().route(task(.code, 2)).reason
        let copy = try JSONDecoder().decode(RoutingReason.self, from: JSONEncoder().encode(routed))
        #expect(copy == routed)
    }
}
