import Foundation
import Testing
@testable import NotchestraCore

@Suite struct RouterTests {
    private static func agent(_ id: String, _ executable: String, family: String? = nil) -> AgentDefinition {
        AgentDefinition(id: id, name: id, executable: executable, arguments: ["{prompt}"], timeoutSeconds: 1, family: family)
    }

    let catalog = AgentCatalog(agents: [
        agent("kiro", "kiro-cli", family: "kiro"),
        agent("kiro-opus", "kiro-cli", family: "anthropic"),
        agent("gemini", "agy"),
        agent("claude", "claude"),
        agent("claude-opus", "claude"),
        agent("codex", "codex"),
    ])

    let policy = RoutingPolicy(
        maestro: ["claude-opus", "claude"],
        executors: [
            .init(kinds: [.code], complexity: [3], agents: ["kiro-opus", "kiro"]),
            .init(kinds: [.code, .tests], agents: ["kiro", "gemini"]),
            .init(kinds: [.docs], agents: ["gemini", "kiro"]),
        ],
        reviewers: [
            .init(complexity: [3], agents: ["claude-opus"]),
            .init(agents: ["claude", "gemini", "codex"]),
        ],
        conflictResolvers: ["kiro-opus", "kiro"],
        maxPerAgent: 1
    )

    private func router(_ statuses: [String: AgentStatus] = [:], policy: RoutingPolicy? = nil) -> Router {
        Router(policy: policy ?? self.policy, catalog: catalog, statuses: statuses, now: Date(timeIntervalSince1970: 1_000_000))
    }

    private func task(_ kind: TaskKind = .code, _ complexity: Int = 2, agent: String? = nil, id: String = "t1", deps: [String] = []) -> ScoreTask {
        ScoreTask(id: id, title: id, dependsOn: deps, kind: kind, complexity: complexity, suggestedAgent: agent)
    }

    @Test func picksByKindAndComplexity() {
        let hard = router().route(task(.code, 3))
        #expect(hard.executor == "kiro-opus")
        #expect(hard.reason.executorSource == .policy)
        #expect(router().route(task(.code, 2)).executor == "kiro")
        #expect(router().route(task(.docs, 1)).executor == "gemini")
        // No rule for research: no executor.
        let none = router().route(task(.research, 1))
        #expect(none.executor == nil)
        #expect(none.reason.executorSource == nil)
        #expect(none.reason.description.contains("No executor available."))
    }

    @Test func reviewerIsNeverTheExecutorAndPrefersAnotherFamily() {
        // gemini executes docs; reviewer list is claude, gemini, codex -> claude (anthropic != google).
        let docs = router().route(task(.docs, 1))
        #expect(docs.reviewer == "claude")
        #expect(docs.reason.reviewerOtherFamily)
        // kiro-opus is anthropic: claude-opus (rule for complexity 3) is the same family, so the
        // reviewer moves on to gemini.
        let hard = router().route(task(.code, 3))
        #expect(hard.executor == "kiro-opus")
        #expect(hard.reviewer == "gemini")
        #expect(hard.reason.reviewerOtherFamily)
        // Only same-family reviewers left: still a different agent, flagged.
        let only = router(["gemini": .init(isInstalled: false), "codex": .init(isInstalled: false), "claude": .init(isInstalled: false)])
            .route(task(.code, 3))
        #expect(only.reviewer == "claude-opus")
        #expect(!only.reason.reviewerOtherFamily)
        // Executor gemini; reviewers claude out, gemini is the executor -> codex.
        let skipSame = router(["claude": .init(isInstalled: false)]).route(task(.docs, 1))
        #expect(skipSame.reviewer == "codex")
        #expect(skipSame.reason.skipped == [.init(agentId: "claude", reason: .notInstalled)])
    }

    @Test func skipsMissingFailedAndOverQuotaAgents() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        let full = UsageSnapshot(agentId: "kiro", windows: [
            UsageWindow(id: "w", span: .week, usedPercent: 91, resetsAt: now.addingTimeInterval(3600)),
        ], source: .kiroUsageCommand, readAt: now)
        // Every matching rule adds candidates: kiro-opus and kiro (complexity 3), then gemini.
        let decision = router(["kiro": .init(usage: full), "kiro-opus": .init(isInstalled: false)]).route(task(.code, 3))
        #expect(decision.executor == "gemini")
        #expect(decision.reason.skipped.contains(.init(agentId: "kiro-opus", reason: .notInstalled)))
        #expect(decision.reason.skipped.contains(.init(agentId: "kiro", reason: .overQuota(percent: 91, window: .week))))
        #expect(decision.reason.description.contains("kiro (91% of its week quota used)"))

        let failed = router(["kiro": .init(failedLastCheck: true)]).route(task(.code, 2))
        #expect(failed.executor == "gemini")
        #expect(failed.reason.skipped.contains(.init(agentId: "kiro", reason: .failedLastCheck)))

        // A window that already reset does not count.
        let reset = UsageSnapshot(agentId: "kiro", windows: [
            UsageWindow(id: "w", span: .fiveHours, usedPercent: 99, resetsAt: now.addingTimeInterval(-1)),
        ], source: .kiroUsageCommand, readAt: now.addingTimeInterval(-7200))
        #expect(router(["kiro": .init(usage: reset)]).route(task(.code, 2)).executor == "kiro")

        // Ids missing from agents.json are skipped.
        var withGhost = policy
        withGhost.executors.insert(.init(kinds: [.code], agents: ["ghost"]), at: 0)
        let ghost = router(policy: withGhost).route(task(.code, 2))
        #expect(ghost.executor == "kiro")
        #expect(ghost.reason.skipped.contains(.init(agentId: "ghost", reason: .notInCatalog)))
    }

    @Test func followsTheMaestroOnlyForExecutors() {
        let suggested = router().route(task(.code, 2, agent: "gemini"))
        #expect(suggested.executor == "gemini")
        #expect(suggested.reason.executorSource == .maestro)
        // claude is read-only in this policy (not an executor).
        let notAllowed = router().route(task(.code, 2, agent: "claude"))
        #expect(notAllowed.executor == "kiro")
        #expect(notAllowed.reason.skipped.contains(.init(agentId: "claude", reason: .notAnExecutor)) || notAllowed.reviewer == "claude")
        // Unavailable suggestion falls back to the policy.
        let down = router(["gemini": .init(isInstalled: false)]).route(task(.code, 2, agent: "gemini"))
        #expect(down.executor == "kiro")
        #expect(down.reason.executorSource == .policy)
        // Turned off in the policy.
        var off = policy
        off.followMaestroSuggestions = false
        #expect(router(policy: off).route(task(.code, 2, agent: "gemini")).executor == "kiro")
    }

    @Test func respectsTheLimitPerAgentWithinOneDepth() {
        let score = Score(request: "r", tasks: [
            task(.code, 2, id: "a"), task(.code, 2, id: "b"), task(.code, 2, id: "c"),
            task(.code, 2, id: "d", deps: ["a"]),
        ])
        let routed = router().route(score)
        #expect(routed.tasks.map(\.executor) == ["kiro", "gemini", "kiro", "kiro"])
        // c: both at their limit of 1 -> first candidate, flagged.
        #expect(routed.tasks[2].routing?.overLimit == true)
        #expect(routed.tasks[1].routing?.skipped.contains(.init(agentId: "kiro", reason: .atLimit(1))) == true)
        // d is at depth 1: kiro is free again.
        #expect(routed.tasks[3].routing?.overLimit == false)
        // Per-agent override.
        var roomy = policy
        roomy.agentLimits = ["kiro": 3]
        #expect(router(policy: roomy).route(score).tasks.map(\.executor) == ["kiro", "kiro", "kiro", "kiro"])
    }

    @Test func keepsTasksTheUserAssignedAndExcludesOnRequest() {
        var score = Score(request: "r", tasks: [task(.code, 2, id: "a"), task(.code, 2, id: "b")])
        score.tasks[0].executor = "gemini"
        score.tasks[0].reviewer = "codex"
        score.tasks[0].routing = RoutingReason(executorSource: .user, reviewerSource: .user)
        let routed = router().route(score)
        #expect(routed.tasks[0].executor == "gemini")
        #expect(routed.tasks[0].reviewer == "codex")
        #expect(routed.tasks[1].executor == "kiro")

        let retry = router().route(task(.code, 2), excluding: ["kiro"])
        #expect(retry.executor == "gemini")
        #expect(retry.reason.skipped.contains(.init(agentId: "kiro", reason: .excluded)))
    }

    @Test func picksMaestroAndConflictResolver() {
        #expect(router().maestro() == "claude-opus")
        #expect(router(["claude-opus": .init(failedLastCheck: true)]).maestro() == "claude")
        #expect(router().conflictResolver() == "kiro-opus")
        #expect(router().conflictResolver(excluding: ["kiro-opus"]) == "kiro")
    }

    @Test func policyLoadsDefaultsValidatesAndInstalls() throws {
        let tmp = try TempDir()
        let url = tmp.file("routing.json")
        #expect(try RoutingPolicy.load(from: url) == .standard)
        #expect(try RoutingPolicy.installDefaultIfNeeded(at: url))
        #expect(try !RoutingPolicy.installDefaultIfNeeded(at: url))
        #expect(try RoutingPolicy.load(from: url) == .standard)

        try Data(#"{"maxParallel": 5, "agentLimits": {"kiro": 1}}"#.utf8).write(to: url)
        let partial = try RoutingPolicy.load(from: url)
        #expect(partial.maxParallel == 5)
        #expect(partial.limit(for: "kiro") == 1)
        #expect(partial.limit(for: "gemini") == RoutingPolicy.standard.maxPerAgent)
        #expect(partial.executors == RoutingPolicy.standard.executors)

        try Data(#"{"maxParallel": 0, "quotaLimitPercent": 150}"#.utf8).write(to: url)
        #expect(throws: ConfigError.invalid(path: url.path, problems: [
            "maxParallel must be at least 1.", "quotaLimitPercent must be between 1 and 100.",
        ])) { try RoutingPolicy.load(from: url) }
        try Data("{".utf8).write(to: url)
        #expect(throws: ConfigError.self) { try RoutingPolicy.load(from: url) }
    }

    @Test func standardPolicyWorksWithTheExampleAgents() throws {
        let catalog = try AgentCatalog.load(from: TestSupport.repoRoot.appendingPathComponent("examples/agents.json"))
        #expect(RoutingPolicy.standard.problems.isEmpty)
        #expect(RoutingPolicy.standard.unknownAgents(in: catalog).isEmpty)
        let router = Router(policy: .standard, catalog: catalog)
        #expect(router.maestro() == "claude-opus")
        for kind in TaskKind.allCases {
            for complexity in 1...3 {
                let decision = router.route(ScoreTask(id: "t", title: "t", kind: kind, complexity: complexity))
                let executor = try #require(decision.executor)
                // Executors must be able to write: never the read-only claude or codex entries.
                #expect(!executor.hasPrefix("claude") && executor != "codex")
                #expect(decision.reviewer != nil && decision.reviewer != executor)
                #expect(decision.reason.reviewerOtherFamily)
            }
        }
        // Old agents.json without the variants still routes to the base entries.
        let old = AgentCatalog(agents: catalog.agents.filter { ["kiro", "claude", "codex", "gemini"].contains($0.id) })
        let fallback = Router(policy: .standard, catalog: old).route(ScoreTask(id: "t", title: "t", complexity: 3))
        #expect(fallback.executor == "kiro")
        #expect(fallback.reviewer == "codex" || fallback.reviewer == "claude" || fallback.reviewer == "gemini")
    }
}
