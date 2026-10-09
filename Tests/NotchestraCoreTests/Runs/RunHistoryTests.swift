import Foundation
import Testing
@testable import NotchestraCore

@Suite struct RunHistoryTests {
    private func record(_ id: String, _ dir: String, minutes: Double, finished: Bool = true) -> RunRecord {
        let start = Date(timeIntervalSince1970: minutes * 60)
        return RunRecord(
            runId: id, workflow: "review-loop",
            config: ReviewLoopConfig(executor: "a", reviewer: "b", workingDirectory: dir, task: "t"),
            startedAt: start, finishedAt: finished ? start.addingTimeInterval(10) : nil,
            outcome: finished ? .approved : nil
        )
    }

    @Test func groupsByProjectWithTheMostRecentProjectFirst() {
        let groups = RunHistory.groupByProject([
            record("1", "/p/alpha", minutes: 1),
            record("2", "/p/beta", minutes: 2),
            record("3", "/p/alpha", minutes: 3),
            record("4", "/other/alpha", minutes: 0),
        ])
        #expect(groups.map(\.path) == ["/p/alpha", "/p/beta", "/other/alpha"])
        #expect(groups.map(\.name) == ["alpha", "beta", "alpha"])
        #expect(groups[0].runs.map(\.runId) == ["3", "1"])
    }

    @Test func openRunsAreTheOnesWithoutFinishedAt() {
        let open = RunHistory.open([
            record("1", "/p/a", minutes: 1, finished: false),
            record("2", "/p/a", minutes: 2),
            record("3", "/p/b", minutes: 3, finished: false),
        ])
        #expect(open.map(\.runId) == ["3", "1"])
    }

    @Test func projectNameIsTheFolderName() {
        #expect(record("1", "/Users/x/Projetos/notchestra-teste", minutes: 0).projectName == "notchestra-teste")
    }

    @Test func statusOfOpenAndClosedRuns() {
        let open = record("1", "/p", minutes: 0, finished: false)
        let start = open.startedAt
        #expect(RunHistory.status(of: open, lastActivity: start.addingTimeInterval(60), now: start.addingTimeInterval(120)) == .running)
        #expect(RunHistory.status(of: open, lastActivity: nil, now: start.addingTimeInterval(RunHistory.staleAfter + 1)) == .interrupted)
        #expect(RunHistory.status(of: record("2", "/p", minutes: 0), lastActivity: nil) == .finished(.approved))

        var broken = open
        broken.finishedAt = start.addingTimeInterval(5)
        #expect(RunHistory.status(of: broken, lastActivity: nil) == .failed)
    }

    @Test func lastActivityIsTheNewestFileWrite() throws {
        let dir = try TempDir()
        let store = RunStore(root: dir.url)
        #expect(store.lastActivity(runId: "none") == nil)
        try store.save(record("a", "/p", minutes: 0, finished: false))
        let activity = try #require(store.lastActivity(runId: "a"))
        #expect(abs(activity.timeIntervalSinceNow) < 60)
    }

    @Test func orchestraTasksCountInTheirProjectNotTheirWorktree() {
        var t1 = record("1", "/support/worktrees/o1/t1", minutes: 2)
        t1.orchestra = RunOrigin(orchestraId: "o1", taskId: "t1", projectPath: "/p/teste")
        var t2 = record("2", "/support/worktrees/o1/t2", minutes: 3)
        t2.orchestra = RunOrigin(orchestraId: "o1", taskId: "t2", projectPath: "/p/teste")
        let groups = RunHistory.groupByProject([record("0", "/p/teste", minutes: 1), t1, t2])
        #expect(groups.map(\.path) == ["/p/teste"])
        #expect(groups[0].name == "teste")
        #expect(groups[0].runs.map(\.runId) == ["2", "1", "0"])
    }
}
