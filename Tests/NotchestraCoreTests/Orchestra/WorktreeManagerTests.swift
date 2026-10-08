import Foundation
import Testing
@testable import NotchestraCore

@Suite struct WorktreeManagerTests {
    let fixture: ReviewLoopFixture
    let manager: WorktreeManager

    init() throws {
        fixture = try ReviewLoopFixture()
        manager = WorktreeManager(
            repository: fixture.repo.url, orchestraId: "o1",
            root: fixture.scratch.url.appendingPathComponent("worktrees/o1"), runner: TestSupport.runner()
        )
    }

    private func sh(_ command: String, in directory: URL) throws -> String {
        try fixture.shell("cd '\(directory.path)' && \(command)")
    }

    private func commit(_ file: String, _ content: String, in directory: URL) throws {
        _ = try sh("printf '\(content)\\n' > \(file) && git add -A && git commit -qm 'edit \(file)'", in: directory)
    }

    @Test func preparesTheIntegrationBranchWithoutTouchingTheProject() async throws {
        let head = try fixture.shell("git rev-parse HEAD")
        #expect(try await manager.prepare() == head)
        #expect(await manager.integrationBranch == "notchestra/orq-o1")
        #expect(try fixture.shell("git rev-parse notchestra/orq-o1") == head)
        #expect(try fixture.shell("git branch --show-current") == "main")
        #expect(try fixture.shell("git status --porcelain").isEmpty)
        let integration = await manager.integrationDirectory
        #expect(try sh("git branch --show-current", in: integration) == "notchestra/orq-o1")
        await #expect(throws: WorktreeManager.WorktreeError.branchExists("notchestra/orq-o1")) {
            try await WorktreeManager(repository: fixture.repo.url, orchestraId: "o1",
                                      root: fixture.scratch.url.appendingPathComponent("other"), runner: TestSupport.runner()).prepare()
        }
    }

    @Test func refusesFoldersWithoutGitOrCommits() async throws {
        let empty = try TempDir()
        await #expect(throws: WorktreeManager.WorktreeError.notAGitRepository(empty.url.path)) {
            try await WorktreeManager(repository: empty.url, orchestraId: "x", root: empty.file("w"), runner: TestSupport.runner()).prepare()
        }
        let fresh = try ReviewLoopFixture(git: false)
        try fresh.shell("git init -q")
        await #expect(throws: WorktreeManager.WorktreeError.noCommits(fresh.repo.url.path)) {
            try await WorktreeManager(repository: fresh.repo.url, orchestraId: "x", root: fresh.scratch.file("w"), runner: TestSupport.runner()).prepare()
        }
        await #expect(throws: WorktreeManager.WorktreeError.notPrepared) { try await manager.createTaskWorktree("t1") }
    }

    @Test func taskWorktreesStartFromTheIntegrationAndMergeInOrder() async throws {
        try await manager.prepare()
        let t1 = try await manager.createTaskWorktree("t1")
        let t2 = try await manager.createTaskWorktree("t2")
        #expect(try sh("git branch --show-current", in: t1) == "notchestra/orq-o1-t1")
        try commit("a.txt", "a", in: t1)
        try commit("b.txt", "b", in: t2)

        guard case .merged = try await manager.merge("t1", title: "Add a") else { Issue.record("t1 not merged"); return }
        guard case .merged = try await manager.merge("t2", title: "Add b") else { Issue.record("t2 not merged"); return }
        #expect(try await manager.changedFiles() == ["a.txt", "b.txt"])
        let log = try fixture.shell("git log --first-parent --format=%s notchestra/orq-o1")
        #expect(log == "notchestra: merge t2 · Add b\nnotchestra: merge t1 · Add a\ninit")

        // A task that starts now sees both merged dependencies.
        let t3 = try await manager.createTaskWorktree("t3")
        #expect(FileManager.default.fileExists(atPath: t3.appendingPathComponent("a.txt").path))
        #expect(FileManager.default.fileExists(atPath: t3.appendingPathComponent("b.txt").path))
        #expect(try await manager.merge("t3", title: "Nothing") == .nothingToMerge)
        #expect(try await manager.integrationDiff().contains("+a"))
        // The project checkout was never touched.
        #expect(try fixture.shell("git branch --show-current") == "main")
        #expect(!FileManager.default.fileExists(atPath: fixture.repo.file("a.txt").path))
    }

    @Test func conflictIsDetectedAbortedAndResolvedInAFixWorktree() async throws {
        try await manager.prepare()
        let t1 = try await manager.createTaskWorktree("t1")
        let t2 = try await manager.createTaskWorktree("t2")
        try commit("README.md", "from t1", in: t1)
        try commit("README.md", "from t2", in: t2)
        guard case .merged = try await manager.merge("t1", title: "One") else { Issue.record("t1"); return }
        let before = try await manager.integrationHead()
        #expect(try await manager.merge("t2", title: "Two") == .conflict(files: ["README.md"]))
        #expect(try await manager.integrationHead() == before)
        let integration = await manager.integrationDirectory
        #expect(try sh("git status --porcelain", in: integration).isEmpty)

        let (fix, files) = try await manager.createConflictWorktree("t2")
        #expect(files == ["README.md"])
        #expect(try sh("git branch --show-current", in: fix) == "notchestra/orq-o1-t2-fix")
        #expect(try sh("git status --porcelain", in: fix).isEmpty)
        #expect(try String(contentsOf: fix.appendingPathComponent("README.md"), encoding: .utf8).contains("<<<<<<<"))
        try commit("README.md", "from t1 and t2", in: fix)
        guard case .merged(let commit) = try await manager.mergeResolved("t2", title: "Two") else { Issue.record("fix"); return }
        #expect(try await manager.integrationHead() == commit)
        #expect(try sh("cat README.md", in: integration) == "from t1 and t2")
        // The task branch is an ancestor of the integration now.
        _ = try fixture.shell("git merge-base --is-ancestor notchestra/orq-o1-t2 notchestra/orq-o1")
    }

    @Test func retryReplacesTheWorktreeAndCleanupKeepsBranches() async throws {
        try await manager.prepare()
        let t1 = try await manager.createTaskWorktree("t1")
        try commit("a.txt", "first try", in: t1)
        let again = try await manager.createTaskWorktree("t1")
        #expect(again == t1)
        #expect(!FileManager.default.fileExists(atPath: again.appendingPathComponent("a.txt").path))
        #expect(await manager.worktrees.keys.sorted() == ["t1"])

        try await manager.removeTaskWorktree("t1")
        #expect(!FileManager.default.fileExists(atPath: t1.path))
        _ = try await manager.createTaskWorktree("t2")
        try await manager.cleanup()
        #expect(await manager.worktrees.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: manager.root.path))
        #expect(try fixture.shell("git worktree list").split(separator: "\n").count == 1)
        let branches = try fixture.shell("git branch --format='%(refname:short)'").split(separator: "\n").map(String.init)
        #expect(Set(branches) == ["main", "notchestra/orq-o1", "notchestra/orq-o1-t1", "notchestra/orq-o1-t2"])
    }

    @Test func parallelCallsAreSerialized() async throws {
        let manager = self.manager
        try await manager.prepare()
        let ids = (1...5).map { "t\($0)" }
        try await withThrowingTaskGroup(of: Void.self) { group in
            for id in ids { group.addTask { _ = try await manager.createTaskWorktree(id) } }
            try await group.waitForAll()
        }
        #expect(await manager.worktrees.keys.sorted() == ids)
        for id in ids { try commit("\(id).txt", id, in: await manager.worktrees[id]!) }
        try await withThrowingTaskGroup(of: WorktreeManager.MergeResult.self) { group in
            for id in ids { group.addTask { try await manager.merge(id, title: id) } }
            for try await result in group {
                guard case .merged = result else { Issue.record("\(result)"); return }
            }
        }
        #expect(try await manager.changedFiles().sorted() == ids.map { "\($0).txt" })
    }

    @Test func reviewLoopRunsOnTheTaskBranchInsideItsWorktree() async throws {
        try await manager.prepare()
        let t1 = try await manager.createTaskWorktree("t1")
        let config = ReviewLoopConfig(
            executor: "exec", reviewer: "rev", maxRounds: 2, workingDirectory: t1.path, task: "Add a line",
            branch: manager.taskBranch("t1")
        )
        var events: [RunEvent] = []
        for try await event in ReviewLoop(config: config).run(context: fixture.context(fixture.catalog())) {
            events.append(event)
        }
        #expect(events.last == .runFinished(.approved))
        #expect(try sh("git branch --show-current", in: t1) == "notchestra/orq-o1-t1")
        #expect(try fixture.store.record(runId: "20261007-120000-test").branch == "notchestra/orq-o1-t1")
        guard case .merged = try await manager.merge("t1", title: "Add a line") else { Issue.record("merge"); return }
        #expect(try await manager.changedFiles() == ["fake-output.txt"])
    }
}
