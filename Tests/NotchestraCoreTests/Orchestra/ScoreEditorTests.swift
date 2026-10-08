import Foundation
import Testing
@testable import NotchestraCore

@Suite struct ScoreEditorTests {
    let catalog = AgentCatalog(agents: [
        AgentDefinition(id: "kiro", name: "Kiro", executable: "kiro-cli", arguments: ["{prompt}"], timeoutSeconds: 1, family: "kiro"),
        AgentDefinition(id: "gemini", name: "Gemini", executable: "agy", arguments: ["{prompt}"], timeoutSeconds: 1),
        AgentDefinition(id: "claude", name: "Claude", executable: "claude", arguments: ["{prompt}"], timeoutSeconds: 1),
    ])
    let policy = RoutingPolicy(
        maestro: ["claude"],
        executors: [.init(kinds: [.docs], agents: ["gemini"]), .init(agents: ["kiro", "gemini"])],
        reviewers: [.init(agents: ["claude", "gemini"])],
        conflictResolvers: ["kiro"], maxPerAgent: 5
    )

    private func editor() -> ScoreEditor {
        let router = Router(policy: policy, catalog: catalog)
        let score = router.route(Score(request: "r", tasks: [
            ScoreTask(id: "t1", title: "A", criteria: ["a"]),
            ScoreTask(id: "t2", title: "B", dependsOn: ["t1"]),
            ScoreTask(id: "t3", title: "C", dependsOn: ["t1", "t2"]),
        ]))
        return ScoreEditor(score: score, router: router)
    }

    @Test func routedPlanCanBeApproved() {
        let e = editor()
        #expect(e.blockers.isEmpty)
        #expect(e.approvedScore()?.tasks.map(\.executor) == ["kiro", "kiro", "kiro"])
        #expect(!e.isModified)
    }

    @Test func changingAgentsMarksThemAsTheUsers() {
        var e = editor()
        e.setExecutor("gemini", for: "t1")
        e.setReviewer("gemini", for: "t2")
        let t1 = e.score.task(id: "t1")!, t2 = e.score.task(id: "t2")!
        #expect(t1.executor == "gemini")
        #expect(t1.routing?.executorSource == .user)
        #expect(t1.routing?.reviewerOtherFamily == true) // gemini (google) vs claude (anthropic)
        #expect(t2.reviewer == "gemini")
        #expect(t2.routing?.reviewerSource == .user)
        #expect(e.isModified)
        // Same agent twice blocks.
        e.setReviewer("gemini", for: "t1")
        #expect(e.blockers == [.sameAgent(taskId: "t1")])
        #expect(e.approvedScore() == nil)
        e.setExecutor("ghost", for: "t3")
        #expect(e.blockers(for: "t3") == [.unknownAgent(taskId: "t3", agentId: "ghost")])
    }

    @Test func editingTextCriteriaAndDependencies() {
        var e = editor()
        e.setTitle("New title", for: "t1")
        e.setDescription("Body", for: "t1")
        e.setCriteria("- first\n\n  second  \n", for: "t1")
        e.setDependencies(["t1", "t1", "t3"], for: "t3")
        let t1 = e.score.task(id: "t1")!
        #expect(t1.title == "New title")
        #expect(t1.description == "Body")
        #expect(t1.criteria == ["first", "second"])
        #expect(e.score.task(id: "t3")!.dependsOn == ["t1"])
        // A cycle blocks every task in it.
        e.setDependencies(["t2"], for: "t1")
        #expect(e.blockers == [.score(.cycle(["t1", "t2", "t1"]))])
        #expect(e.blockers(for: "t2") == [.score(.cycle(["t1", "t2", "t1"]))])
        #expect(e.blockers(for: "t3").isEmpty)
        e.setTitle("  ", for: "t2")
        #expect(e.blockers(for: "t2").contains(.score(.emptyTitle(id: "t2"))))
        e.revert()
        #expect(!e.isModified)
    }

    @Test func kindChangeReroutesUnlessTheUserChoseTheAgent() {
        var e = editor()
        e.setKind(.docs, for: "t1")
        #expect(e.score.task(id: "t1")!.executor == "gemini")
        #expect(e.score.task(id: "t1")!.reviewer == "claude")
        e.setExecutor("kiro", for: "t2")
        e.setReviewer("gemini", for: "t3")
        e.setKind(.docs, for: "t2")
        e.setComplexity(9, for: "t3")
        #expect(e.score.task(id: "t2")!.executor == "kiro")
        #expect(e.score.task(id: "t3")!.complexity == 3)
        #expect(e.score.task(id: "t3")!.reviewer == "gemini")
        #expect(e.score.task(id: "t3")!.routing?.reviewerSource == .user)
    }

    @Test func removingAndAddingTasks() {
        var e = editor()
        e.removeTask("t2")
        #expect(e.score.tasks.map(\.id) == ["t1", "t3"])
        #expect(e.score.task(id: "t3")!.dependsOn == ["t1"])
        let id = e.addTask(after: "t1", kind: .tests)
        #expect(id == "t4")
        #expect(e.score.tasks.map(\.id) == ["t1", "t4", "t3"])
        // Routed right away, but the empty title blocks.
        #expect(e.score.task(id: "t4")!.executor == "kiro")
        #expect(e.blockers == [.score(.emptyTitle(id: "t4"))])
        e.setTitle("Tests", for: "t4")
        #expect(e.canApprove)
        #expect(e.addTask() == "t5")
        e.removeTask("t1")
        e.removeTask("t3")
        e.removeTask("t4")
        e.removeTask("t5")
        #expect(e.blockers.first == .score(.noTasks))
    }

    @Test func withoutRouterMissingAgentsBlock() {
        var e = ScoreEditor(score: Score(request: "r", tasks: [ScoreTask(id: "t1", title: "A")]))
        #expect(e.blockers == [.missingExecutor(taskId: "t1"), .missingReviewer(taskId: "t1")])
        e.setExecutor("x", for: "t1")
        e.setReviewer("y", for: "t1")
        #expect(e.canApprove)
    }
}
