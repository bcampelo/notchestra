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
