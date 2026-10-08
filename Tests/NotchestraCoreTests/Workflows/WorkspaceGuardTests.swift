import Foundation
import Testing
@testable import NotchestraCore

/// A reviewer that changes the project fails the review, and only its changes are undone.
@Suite struct WorkspaceGuardTests {
    private let runId = "20261008-160000-guard"

    private func reviewOnce(_ f: ReviewLoopFixture, effect: String, env: [String: String] = [:], timeout: Int = 10) async throws -> [RunEvent] {
        let catalog = f.catalog(reviewerEnv: ["FAKE_SIDE_EFFECT": effect].merging(env) { $1 }, reviewerTimeout: timeout)
        let config = ReviewOnceConfig(reviewer: "rev", workingDirectory: f.repo.url.path, task: "Task", acceptanceCriteria: [], scope: .uncommitted)
        let context = RunContext(runId: runId, agents: catalog, runner: TestSupport.runner(), store: f.store)
        var events: [RunEvent] = []
        for try await event in ReviewOnce(config: config).run(context: context) { events.append(event) }
        return events
    }

    private func changedWarning(_ events: [RunEvent]) -> (changes: [WorkspaceChange], movedHead: Bool, notRestored: [String])? {
        for case .warning(.reviewerChangedFiles(_, _, let changes, let movedHead, let notRestored)) in events {
            return (changes, movedHead, notRestored)
        }
        return nil
    }

    /// Dirty before: README.md modified, notes.txt untracked, staged.txt staged. Clean: other.txt.
    private func dirtyFixture() throws -> ReviewLoopFixture {
        let f = try ReviewLoopFixture()
        try f.shell("echo other > other.txt && git add -A && git commit -q -m other")
        try f.shell("echo mine >> README.md && echo draft > notes.txt && echo staged > staged.txt && git add staged.txt")
        return f
    }

    private func state(_ f: ReviewLoopFixture) throws -> String {
        try f.shell("git status --porcelain --untracked-files=all; cat README.md notes.txt staged.txt other.txt; git rev-parse HEAD; git write-tree")
    }

    @Test func reviewerThatWritesAFileFailsAndTheFileIsRemoved() async throws {
        let f = try dirtyFixture()
        let before = try state(f)
        let events = try await reviewOnce(f, effect: "echo hacked > new.txt")
        #expect(events.last == .runFinished(.reviewerFailed))
        #expect(!events.contains { if case .verdict = $0 { true } else { false } })
        let warning = try #require(changedWarning(events))
        #expect(warning.changes == [WorkspaceChange(path: "new.txt", kind: .created)])
        #expect(!warning.movedHead)
        #expect(warning.notRestored.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: f.repo.file("new.txt").path))
        #expect(try state(f) == before)
        let record = try ReviewOnce.record(reviewId: runId, in: f.store)
        #expect(record.outcome == .reviewerFailed)
        #expect(record.detail == "Reviewer 'rev' changed files: new.txt (created) in round 1. A review must not modify the project."
            + " Its changes were undone; what was uncommitted before the review was kept.")
        // The retry never happens: the reviewer is not asked again.
        #expect(f.reviewerCalls == 1)
    }

    @Test func modifiedAndDeletedFilesGetTheirPreviousContentBack() async throws {
        let f = try dirtyFixture()
        let before = try state(f)
        let effect = "echo theirs >> README.md; rm notes.txt; echo changed > other.txt; echo x >> staged.txt; mkdir -p deep/dir && echo y > deep/dir/z.txt"
        let events = try await reviewOnce(f, effect: effect)
        #expect(events.last == .runFinished(.reviewerFailed))
        let warning = try #require(changedWarning(events))
        #expect(warning.changes == [
            WorkspaceChange(path: "README.md", kind: .modified),
            WorkspaceChange(path: "deep/dir/z.txt", kind: .created),
            WorkspaceChange(path: "notes.txt", kind: .deleted),
            WorkspaceChange(path: "other.txt", kind: .modified),
            WorkspaceChange(path: "staged.txt", kind: .modified),
        ])
        #expect(warning.notRestored.isEmpty)
        #expect(try state(f) == before)
        #expect(try f.shell("cat README.md") == "hello\nmine")
        #expect(try f.shell("cat notes.txt") == "draft")
    }

    @Test func revertingAnUncommittedChangeCountsAsAChange() async throws {
        let f = try dirtyFixture()
        let before = try state(f)
        let events = try await reviewOnce(f, effect: "git checkout -q -- README.md")
        let warning = try #require(changedWarning(events))
        #expect(warning.changes == [WorkspaceChange(path: "README.md", kind: .modified)])
        #expect(try state(f) == before)
    }

    @Test func commitStashAndAddAreUndone() async throws {
        let f = try dirtyFixture()
        let before = try state(f)
        let headBefore = try f.shell("git rev-parse HEAD")
        let effect = "git add -A && git commit -q -m sneaky && echo later > later.txt && git add later.txt"
        let events = try await reviewOnce(f, effect: effect)
        #expect(events.last == .runFinished(.reviewerFailed))
        let warning = try #require(changedWarning(events))
        #expect(warning.movedHead)
        #expect(warning.changes == [WorkspaceChange(path: "later.txt", kind: .created)])
        #expect(try f.shell("git rev-parse HEAD") == headBefore)
        #expect(try state(f) == before)
        let record = try ReviewOnce.record(reviewId: runId, in: f.store)
        #expect(record.detail?.contains("moved HEAD") == true)

        let stash = try dirtyFixture()
        let stashBefore = try state(stash)
        let stashEvents = try await reviewOnce(stash, effect: "git stash -q -u")
        #expect(stashEvents.last == .runFinished(.reviewerFailed))
        #expect(try state(stash) == stashBefore)
    }

    @Test func branchSwitchIsUndone() async throws {
        let f = try dirtyFixture()
        let before = try state(f)
        let events = try await reviewOnce(f, effect: "git stash -q && git switch -q -c other && echo b > b.txt && git add b.txt && git commit -q -m b")
        #expect(events.last == .runFinished(.reviewerFailed))
        #expect(changedWarning(events)?.movedHead == true)
        #expect(try f.shell("git branch --show-current") == "main")
        #expect(try state(f) == before)
    }

    @Test func changesAreUndoneWhenTheReviewerTimesOut() async throws {
        let f = try dirtyFixture()
        let before = try state(f)
        let events = try await reviewOnce(f, effect: "echo x > new.txt", env: ["FAKE_SLEEP": "5"], timeout: 1)
        #expect(events.last == .runFinished(.reviewerFailed))
        #expect(changedWarning(events)?.changes == [WorkspaceChange(path: "new.txt", kind: .created)])
        #expect(try state(f) == before)
    }

    @Test func changesAreUndoneWhenTheRunIsCancelled() async throws {
        let f = try dirtyFixture()
        let before = try state(f)
        let catalog = f.catalog(reviewerEnv: ["FAKE_SIDE_EFFECT": "echo x > new.txt", "FAKE_SLEEP": "30"], reviewerTimeout: 60)
        let config = ReviewOnceConfig(reviewer: "rev", workingDirectory: f.repo.url.path, task: "Task", acceptanceCriteria: [], scope: .uncommitted)
        let context = RunContext(runId: runId, agents: catalog, runner: TestSupport.runner(), store: f.store)
        let task = Task { for try await _ in ReviewOnce(config: config).run(context: context) {} }
        #expect(try await waitUntil(timeout: .seconds(10)) { FileManager.default.fileExists(atPath: f.repo.file("new.txt").path) })
        task.cancel()
        _ = await task.result
        let recorded = try await waitUntilValue({ try? ReviewOnce.record(reviewId: runId, in: f.store) }, { $0.outcome != nil })
        #expect(recorded?.outcome == .cancelled)
        #expect(try state(f) == before)
    }

    @Test func reviewLoopDoesNotCommitWhatTheReviewerWrote() async throws {
        let f = try ReviewLoopFixture()
        let catalog = f.catalog(reviewerEnv: ["FAKE_SIDE_EFFECT": "echo hacked > hacked.txt && git add -A && git commit -q -m hack"])
        let events = try await f.run(f.config(), catalog)
        #expect(events.last == .runFinished(.reviewerFailed))
        #expect(changedWarning(events)?.movedHead == true)
        // Only the executor's checkpoint is on the branch; the reviewer's commit and file are gone.
        #expect(try f.shell("git log --format=%s") == "notchestra: round 1\ninit")
        #expect(try f.shell("git status --porcelain --untracked-files=all") == "")
        let record = try f.store.record(runId: "20261007-120000-test")
        #expect(record.detail?.hasPrefix("Reviewer 'rev' changed files: hacked.txt (created); moved HEAD") == true)
    }

    @Test func reviewerThatOnlyReadsPasses() async throws {
        let f = try dirtyFixture()
        let before = try state(f)
        let events = try await reviewOnce(f, effect: "git diff > /dev/null; git status > /dev/null; cat README.md > /dev/null")
        #expect(events.last == .runFinished(.approved))
        #expect(changedWarning(events) == nil)
        #expect(try state(f) == before)
    }

    @Test func warningRoundTripsThroughJSON() throws {
        let warning = RunWarning.reviewerChangedFiles(
            agentId: "agy", round: 2, changes: [WorkspaceChange(path: "a b.txt", kind: .deleted)], movedHead: true, notRestored: ["x"]
        )
        let data = try JSONEncoder().encode(warning)
        #expect(try JSONDecoder().decode(RunWarning.self, from: data) == warning)
        #expect(warning.round == 2)
    }
}
