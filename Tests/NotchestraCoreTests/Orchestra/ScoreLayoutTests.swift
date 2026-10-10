import Foundation
import Testing
@testable import NotchestraCore

@Suite struct ScoreLayoutTests {
    private func task(_ id: String, _ deps: [String] = []) -> ScoreTask {
        ScoreTask(id: id, title: id, dependsOn: deps)
    }

    @Test func columnsFollowDepthAndRowsFollowPlanOrder() {
        let layout = ScoreLayout(score: Score(request: "r", tasks: [
            task("t1"), task("t2"), task("t3", ["t1", "t2"]), task("t4", ["t1"]), task("t5", ["t3"]),
        ]))
        #expect(layout.columns == [["t1", "t2"], ["t3", "t4"], ["t5"]])
        #expect(layout.positions["t4"] == .init(column: 1, row: 1))
        #expect(layout.positions["t5"] == .init(column: 2, row: 0))
        #expect(layout.rows == 2)
        #expect(layout.edges == [
            .init(from: "t1", to: "t3"), .init(from: "t2", to: "t3"), .init(from: "t1", to: "t4"), .init(from: "t3", to: "t5"),
        ])
    }

    @Test func cyclesAndUnknownDependenciesDoNotBreakIt() {
        let layout = ScoreLayout(score: Score(request: "r", tasks: [
            task("a", ["b"]), task("b", ["a"]), task("c", ["ghost"]), task("d", ["d"]),
        ]))
        #expect(layout.columns == [["c", "d"], ["a", "b"]])
        #expect(layout.edges == [.init(from: "b", to: "a"), .init(from: "a", to: "b")])
        #expect(ScoreLayout(score: Score(request: "r", tasks: [])).columns.isEmpty)
    }
}

@Suite struct OrchestraDraftTests {
    let composer = RunComposer(directory: "/tmp/p", task: "Build it")

    private func project(_ state: ProjectReadiness.State, notchestra: Bool = false) -> ProjectReadiness {
        ProjectReadiness(path: NotchestraPaths.resolve("/tmp/p").path, state: state, isNotchestraRepository: notchestra)
    }

    @Test func dirtyFolderOnlyWarns() {
        let draft = OrchestraDraft()
        let dirty = project(.dirty(files: ["a", "b"]), notchestra: true)
        #expect(draft.blockers(composer: composer, project: dirty, maestro: "claude-opus", routingError: nil, orchestraInProgress: false).isEmpty)
        #expect(draft.warnings(composer: composer, project: dirty) == [.notchestraRepository, .uncommittedChangesLeftOut(count: 2)])
        let config = draft.makeConfig(composer: composer, project: dirty, maestro: "claude-opus", routingError: nil, orchestraInProgress: false)
        #expect(config?.request == "Build it")
        #expect(config?.maestro == "claude-opus")
        #expect(config?.maxParallel == 3)
        #expect(config?.autoApprove == false)
        #expect(config?.runTests == true)
        #expect(config?.testCommand == nil)

        let typed = OrchestraDraft(runTests: false, testCommand: "  make check \n")
        let custom = typed.makeConfig(composer: composer, project: dirty, maestro: "claude-opus", routingError: nil, orchestraInProgress: false)
        #expect(custom?.runTests == false)
        #expect(custom?.testCommand == "make check")
    }

    @Test func blockers() {
        let draft = OrchestraDraft(maxParallel: 99, maxRounds: 0)
        #expect(draft.maxParallel == 6)
        #expect(draft.maxRounds == 1)
        #expect(draft.blockers(composer: RunComposer(), project: nil, maestro: nil, routingError: nil, orchestraInProgress: true)
            == [.orchestraInProgress, .missingDirectory, .missingRequest, .noMaestro])
        #expect(draft.blockers(composer: composer, project: nil, maestro: "m", routingError: nil, orchestraInProgress: false) == [.checkingProject])
        #expect(draft.blockers(composer: composer, project: project(.noCommits), maestro: "m", routingError: nil, orchestraInProgress: false)
            == [.project(.noCommits)])
        #expect(draft.blockers(composer: composer, project: project(.clean), maestro: nil, routingError: "bad", orchestraInProgress: false)
            == [.invalidRouting("bad")])
        #expect(draft.makeConfig(composer: composer, project: project(.clean), maestro: nil, routingError: nil, orchestraInProgress: false) == nil)
    }
}

@Suite struct OrchestraIslandTests {
    private func orchestra(_ build: (inout OrchestraState) -> Void) -> OrchestraState {
        var state = OrchestraState()
        state.apply(.started(orchestraId: "o", request: "r", directory: "/p"))
        build(&state)
        return state
    }

    private let plan = Score(request: "r", tasks: [
        ScoreTask(id: "t1", title: "A", executor: "kiro", reviewer: "claude"),
        ScoreTask(id: "t2", title: "B", executor: "gemini", reviewer: "claude"),
        ScoreTask(id: "t3", title: "C", dependsOn: ["t1"], executor: "kiro", reviewer: "claude"),
    ])

    @Test func decisionsWinThenRunThenOrchestra() {
        let waiting = orchestra {
            $0.apply(.planReady(plan))
            $0.apply(.approvalRequested(OrchestraApprovals.plan(orchestraId: "o", score: plan)))
        }
        #expect(waiting.islandApprovalTitle == "Plano pronto · 3 tarefas")
        #expect(IslandMode.resolve(runMode: .compact, orchestra: waiting, isHovering: false, orchestraResultDismissed: false) == .orchestraApproval)

        let running = orchestra {
            $0.apply(.planApproved(plan))
            $0.apply(.taskStarted(taskId: "t1", runId: "r1", executor: "kiro", reviewer: "claude", attempt: 1, purpose: .work))
            $0.apply(.taskStarted(taskId: "t2", runId: "r2", executor: "gemini", reviewer: "claude", attempt: 1, purpose: .work))
            $0.apply(.taskRun(taskId: "t2", event: .agentStarted(agentId: "claude", role: .reviewer)))
        }
        let names = ["kiro": "Kiro", "claude": "Claude", "gemini": "Gemini"]
        #expect(running.islandLine { names[$0] ?? $0 } == "Orquestra 0/3 · Kiro T1 · Claude revisando T2")
        #expect(running.islandHeadline == "Orquestra 0/3")
        #expect(running.islandAgents { names[$0] ?? $0 } == "Kiro T1 · Claude revisando T2")
        #expect(running.workingLabel(for: "t1") { names[$0] ?? $0 } == "Kiro T1")
        // Back to the executor between agents: the reviewer finished, the next round has not started.
        var between = running
        between.apply(.taskRun(taskId: "t2", event: .agentFinished(agentId: "claude", exitCode: 0, duration: .seconds(1))))
        #expect(between.workingLabel(for: "t2") { names[$0] ?? $0 } == "Gemini T2")
        #expect(IslandMode.resolve(runMode: .expanded, orchestra: running, isHovering: true, orchestraResultDismissed: false) == .expanded)
        #expect(IslandMode.resolve(runMode: .hidden, orchestra: running, isHovering: false, orchestraResultDismissed: false) == .orchestraCompact)
        #expect(IslandMode.resolve(runMode: .limits, orchestra: running, isHovering: true, orchestraResultDismissed: false) == .orchestraExpanded)

        var done = running
        done.apply(.finished(.completed, detail: nil))
        #expect(IslandMode.resolve(runMode: .hidden, orchestra: done, isHovering: false, orchestraResultDismissed: false) == .orchestraResult)
        #expect(IslandMode.resolve(runMode: .hidden, orchestra: done, isHovering: false, orchestraResultDismissed: true) == .hidden)
        #expect(IslandMode.resolve(runMode: .result, orchestra: nil, isHovering: false, orchestraResultDismissed: false) == .result)

        var failed = running
        failed.apply(.approvalRequested(OrchestraApprovals.taskFailed(orchestraId: "o", task: plan.tasks[0], detail: "d", canRetry: true)))
        #expect(failed.islandApprovalTitle == "T1 precisa de decisão")
    }
}
