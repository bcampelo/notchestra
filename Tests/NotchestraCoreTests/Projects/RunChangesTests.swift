import Foundation
import Testing
@testable import NotchestraCore

@Suite struct RunChangesTests {
    private let runId = "20261007-120000-test"

    @Test func wholeRunAndEachRound() async throws {
        let f = try ReviewLoopFixture()
        _ = try await f.run(f.config(), f.catalog(reviewerEnv: ["FAKE_APPROVE_AT": "2"]))
        let record = try f.store.record(runId: runId)
        let git = GitInspector(directory: f.repo.url, runner: TestSupport.runner())

        #expect(await RunChanges.load(record: record, round: nil, inspector: git)
            == .files([ChangedFile(path: "fake-output.txt", status: .added, additions: 2, deletions: 0)]))
        #expect(await RunChanges.load(record: record, round: 2, inspector: git)
            == .files([ChangedFile(path: "fake-output.txt", status: .modified, additions: 1, deletions: 0)]))
        #expect(await RunChanges.load(record: record, round: 3, inspector: git) == .noCommit(round: 3))
    }

    @Test func runWithoutCheckpointHasNothingToShow() async throws {
        let f = try ReviewLoopFixture()
        let record = RunRecord(runId: runId, workflow: ReviewLoop.name, config: f.config(), startedAt: Date())
        let git = GitInspector(directory: f.repo.url, runner: TestSupport.runner())
        #expect(await RunChanges.load(record: record, round: nil, inspector: git) == .notStarted)
    }

    @Test func deletedBranchIsUnavailable() async throws {
        let f = try ReviewLoopFixture()
        let head = try f.shell("git rev-parse HEAD")
        let record = RunRecord(
            runId: runId, workflow: ReviewLoop.name, config: f.config(), startedAt: Date(),
            branch: "notchestra/missing", baseCommit: head
        )
        let git = GitInspector(directory: f.repo.url, runner: TestSupport.runner())
        guard case .unavailable = await RunChanges.load(record: record, round: nil, inspector: git) else {
            Issue.record("expected .unavailable")
            return
        }
    }

    @Test func diffOfAFileForTheRunAndForARound() async throws {
        let f = try ReviewLoopFixture()
        _ = try await f.run(f.config(), f.catalog(reviewerEnv: ["FAKE_APPROVE_AT": "2"]))
        let record = try f.store.record(runId: runId)
        let git = GitInspector(directory: f.repo.url, runner: TestSupport.runner())

        guard case .diff(let whole) = await RunChanges.diff(record: record, round: nil, path: "fake-output.txt", inspector: git) else {
            Issue.record("expected a diff for the whole run")
            return
        }
        #expect(whole.path == "fake-output.txt")
        #expect(whole.hunks.first?.lines.map(\.kind) == [.added, .added])
        #expect(whole.additions == 2 && whole.deletions == 0)

        guard case .diff(let second) = await RunChanges.diff(record: record, round: 2, path: "fake-output.txt", inspector: git) else {
            Issue.record("expected a diff for round 2")
            return
        }
        #expect(second.hunks.flatMap(\.lines).map(\.kind) == [.context, .added])
        #expect(second.hunks.flatMap(\.lines).last?.newNumber == 2)

        #expect(await RunChanges.diff(record: record, round: 3, path: "fake-output.txt", inspector: git) == .noCommit(round: 3))
    }

    @Test func diffOfAFileThatDidNotChangeIsEmpty() async throws {
        let f = try ReviewLoopFixture()
        _ = try await f.run(f.config(), f.catalog(reviewerEnv: ["FAKE_APPROVE_AT": "1"]))
        let record = try f.store.record(runId: runId)
        let git = GitInspector(directory: f.repo.url, runner: TestSupport.runner())
        #expect(await RunChanges.diff(record: record, round: 1, path: "README.md", inspector: git)
            == .diff(FileDiff(path: "README.md", isBinary: false, hunks: [])))
    }

    @Test func diffWithoutCheckpointOrBranch() async throws {
        let f = try ReviewLoopFixture()
        let git = GitInspector(directory: f.repo.url, runner: TestSupport.runner())
        let notStarted = RunRecord(runId: runId, workflow: ReviewLoop.name, config: f.config(), startedAt: Date())
        #expect(await RunChanges.diff(record: notStarted, round: nil, path: "a", inspector: git) == .notStarted)

        let missing = RunRecord(
            runId: runId, workflow: ReviewLoop.name, config: f.config(), startedAt: Date(),
            branch: "notchestra/missing", baseCommit: try f.shell("git rev-parse HEAD")
        )
        guard case .unavailable = await RunChanges.diff(record: missing, round: nil, path: "a", inspector: git) else {
            Issue.record("expected .unavailable")
            return
        }
    }

    @Test func totalsIgnoreBinaryFiles() {
        let files = [
            ChangedFile(path: "a", status: .modified, additions: 3, deletions: 1),
            ChangedFile(path: "b.png", status: .added, additions: nil, deletions: nil),
            ChangedFile(path: "c", status: .deleted, additions: 0, deletions: 7),
        ]
        #expect(RunChanges.totals(files) == .init(additions: 3, deletions: 8))
    }
}
