import Foundation
import Testing
@testable import NotchestraCore

@Suite struct MainWindowRouteTests {
    @Test func idleKeepsTheWindowAsItIs() {
        #expect(MainWindowRoute.islandClick(state: RunState()) == .current)
    }

    @Test func runningOrFinishedOpensTheRun() {
        var state = RunState()
        state.start()
        state.apply(.runStarted(runId: "r1", workflow: "review-loop"))
        #expect(MainWindowRoute.islandClick(state: state) == .run("r1"))
        state.apply(.runFinished(.approved))
        #expect(MainWindowRoute.islandClick(state: state) == .run("r1"))
    }

    @Test func startWithoutRunGoesToTheComposer() {
        var state = RunState()
        state.start()
        #expect(MainWindowRoute.islandClick(state: state) == .composer)
        state.fail("Repository has uncommitted changes")
        #expect(MainWindowRoute.islandClick(state: state) == .composer)
    }

    @Test func failureAfterStartOpensTheRun() {
        var state = RunState()
        state.start()
        state.apply(.runStarted(runId: "r2", workflow: "review-loop"))
        state.fail("git failed")
        #expect(MainWindowRoute.islandClick(state: state) == .run("r2"))
    }
}
