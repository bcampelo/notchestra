import Foundation
import Testing
@testable import NotchestraCore

@Suite struct GitInspectorTests {
    private let runId = "20261007-120000-test"

    @Test func statusOfACleanRepository() async throws {
        let f = try ReviewLoopFixture()
        let status = await GitInspector(directory: f.repo.url, runner: TestSupport.runner()).status()
        #expect(status.isRepository)
        #expect(status.isClean)
        #expect(status.hasCommits)
        #expect(status.branch == "main")
        #expect(status.root == f.repo.url.path)
    }

    @Test func statusOfADirtyRepositoryListsFiles() async throws {
        let f = try ReviewLoopFixture()
        try f.shell("echo x > untracked.txt && echo changed >> README.md")
        let status = await GitInspector(directory: f.repo.url, runner: TestSupport.runner()).status()
        #expect(!status.isClean)
        #expect(Set(status.dirtyFiles) == ["README.md", "untracked.txt"])
    }

    @Test func statusOutsideARepository() async throws {
        let dir = try TempDir()
        let status = await GitInspector(directory: dir.url, runner: TestSupport.runner()).status()
        #expect(status == .notARepository)
        #expect(!status.isClean)
    }

    @Test func filesChangedByARunAndByEachRound() async throws {
        let f = try ReviewLoopFixture()
        _ = try await f.run(f.config(), f.catalog(reviewerEnv: ["FAKE_APPROVE_AT": "2"]))
        let record = try f.store.record(runId: runId)
        let base = try #require(record.baseCommit)
        let branch = try #require(record.branch)
        let git = GitInspector(directory: f.repo.url, runner: TestSupport.runner())

        let files = try await git.changedFiles(from: base, to: branch)
        #expect(files == [ChangedFile(path: "fake-output.txt", status: .added, additions: 2, deletions: 0)])

        let commits = try await git.roundCommits(base: base, branch: branch)
        #expect(Set(commits.keys) == [1, 2])

        let round2 = try #require(GitInspector.range(round: 2, base: base, branch: branch, commits: commits))
        #expect(round2.from == commits[1] && round2.to == commits[2])
        let round2Files = try await git.changedFiles(from: round2.from, to: round2.to)
        #expect(round2Files == [ChangedFile(path: "fake-output.txt", status: .modified, additions: 1, deletions: 0)])

        let diff = try await git.diff(from: round2.from, to: round2.to, path: "fake-output.txt")
        #expect(diff.hunks.flatMap(\.lines).filter { $0.kind == .added }.map(\.text) == ["line 2"])
    }

    @Test func rangeOfTheWholeRunAndOfAMissingRound() {
        let commits = [1: "c1"]
        #expect(GitInspector.range(round: nil, base: "b", branch: "br", commits: commits)! == ("b", "br"))
        #expect(GitInspector.range(round: 1, base: "b", branch: "br", commits: commits)! == ("b", "c1"))
        #expect(GitInspector.range(round: 2, base: "b", branch: "br", commits: commits) == nil)
    }

    @Test func parsesRoundCommitSubjects() {
        let log = "aaa notchestra: round 2\nbbb some manual commit\nccc notchestra: round 1\n"
        #expect(GitInspector.parseRoundCommits(log) == [2: "aaa", 1: "ccc"])
    }

    @Test func detectsTheNotchestraRepository() throws {
        #expect(ProjectCheck.isNotchestraRepository(TestSupport.repoRoot))
        let other = try TempDir()
        #expect(!ProjectCheck.isNotchestraRepository(other.url))
        try FileManager.default.createDirectory(at: other.file("Sources/NotchestraCore"), withIntermediateDirectories: true)
        try #"let package = Package(name: "Other")"#.write(to: other.file("Package.swift"), atomically: true, encoding: .utf8)
        #expect(!ProjectCheck.isNotchestraRepository(other.url))
    }
}
