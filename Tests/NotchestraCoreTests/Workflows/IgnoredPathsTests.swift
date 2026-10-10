import Foundation
import Testing
@testable import NotchestraCore

/// Tool folders (`.claude-flow/`) are not checked by the guard and not committed by the checkpoints.
@Suite struct IgnoredPathsTests {
    // MARK: Matching

    @Test func folderEntriesMatchAtAnyDepth() {
        let ignored = IgnoredPaths([".claude-flow/"])
        #expect(ignored.contains(".claude-flow/x"))
        #expect(ignored.contains(".claude-flow/"))
        #expect(ignored.contains(".claude-flow"))
        #expect(ignored.contains("app/.claude-flow/sessions/a.json"))
        #expect(!ignored.contains("claude-flow/x"))
        #expect(!ignored.contains("x.claude-flow/y"))
        #expect(!ignored.contains("README.md"))
    }

    @Test func fileEntriesMatchTheNameAnywhere() {
        let ignored = IgnoredPaths([".DS_Store", "tmp/cache"])
        #expect(ignored.contains(".DS_Store"))
        #expect(ignored.contains("a/b/.DS_Store"))
        #expect(!ignored.contains("a.DS_Store"))
        #expect(ignored.contains("tmp/cache"))
        #expect(ignored.contains("tmp/cache/file"))
        #expect(ignored.contains("x/tmp/cache"))
    }

    @Test func standardHasTheToolFolderAndTheLockFiles() {
        let ignored = IgnoredPaths.standard
        #expect(ignored.entries == [".claude-flow/", "Package.resolved", "package-lock.json", "yarn.lock", "pnpm-lock.yaml", "Podfile.lock"])
        #expect(ignored.folders == [".claude-flow/"])
        #expect(ignored.files.count == 5)
        #expect(ignored.isToolFolder(".claude-flow/x") && !ignored.isFile(".claude-flow/x"))
        #expect(ignored.isFile("Package.resolved") && !ignored.isToolFolder("Package.resolved"))
        #expect(ignored.isFile("App/Notchestra.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved"))
        #expect(ignored.isFile("web/package-lock.json"))
        #expect(!ignored.isFile("package.json"))
        // Only the tool folders are left out of the commits and the dirty check.
        #expect(ignored.removing(from: ["Package.resolved", ".claude-flow/", "a.txt"]) == ["Package.resolved", "a.txt"])
        #expect(ignored.excludePathspecs == [":(top,exclude,glob)**/.claude-flow", ":(top,exclude,glob)**/.claude-flow/**"])
    }

    @Test func entriesAreCleanedUp() {
        let ignored = IgnoredPaths(text: "  ./.claude-flow/ \n\n/.cache//\n*.pyc\n.claude-flow/\n")
        #expect(ignored.entries == [".claude-flow/", ".cache/"])
        #expect(ignored.text == ".claude-flow/\n.cache/")
    }

    @Test func settingsKeepTheListAndDefaultToTheStandardOne() throws {
        let dir = try TempDir()
        let url = dir.file("settings.json")
        #expect(AppSettings.load(from: url).ignoredPaths == .standard)
        try #"{"openWindowShortcutEnabled": false}"#.write(to: url, atomically: true, encoding: .utf8)
        #expect(AppSettings.load(from: url).ignoredPaths == .standard)
        try AppSettings(ignoredPaths: IgnoredPaths([".tool/"])).save(to: url)
        #expect(AppSettings.load(from: url).ignoredPaths.entries == [".tool/"])
        try AppSettings(ignoredPaths: .none).save(to: url)
        #expect(AppSettings.load(from: url).ignoredPaths.isEmpty)
    }

    // MARK: Workflows

    private func reviewOnce(_ f: ReviewLoopFixture, effect: String, ignored: IgnoredPaths) async throws -> [RunEvent] {
        let catalog = f.catalog(reviewerEnv: ["FAKE_SIDE_EFFECT": effect])
        let config = ReviewOnceConfig(reviewer: "rev", workingDirectory: f.repo.url.path, task: "Task", scope: .uncommitted)
        let context = RunContext(runId: "20261008-220000-ign", agents: catalog, runner: TestSupport.runner(), store: f.store, ignoredPaths: ignored)
        var events: [RunEvent] = []
        for try await event in ReviewOnce(config: config).run(context: context) { events.append(event) }
        return events
    }

    @Test func reviewerWritingAToolFolderPassesAndTheFolderStays() async throws {
        let f = try ReviewLoopFixture()
        try f.shell("echo mine >> README.md")
        let events = try await reviewOnce(f, effect: "mkdir -p .claude-flow && echo x > .claude-flow/x", ignored: .standard)
        #expect(events.last == .runFinished(.approved))
        #expect(!events.contains { if case .warning(.reviewerChangedFiles) = $0 { true } else { false } })
        // Not undone: the tool may need it next time.
        #expect(try f.shell("cat .claude-flow/x") == "x")
        #expect(try f.shell("git diff --stat") .contains("README.md"))
    }

    @Test func otherFilesStillFailTheReviewWithAToolFolderAround() async throws {
        let f = try ReviewLoopFixture()
        try f.shell("echo mine >> README.md")
        let events = try await reviewOnce(f, effect: "mkdir -p .claude-flow && echo x > .claude-flow/x && echo y > notes.txt", ignored: .standard)
        #expect(events.last == .runFinished(.reviewerFailed))
        var changes: [WorkspaceChange] = []
        for case .warning(.reviewerChangedFiles(_, _, let found, _, _)) in events { changes = found }
        #expect(changes == [WorkspaceChange(path: "notes.txt", kind: .created)])
        #expect(!FileManager.default.fileExists(atPath: f.repo.file("notes.txt").path))
    }

    @Test func reviewerRewritingALockFilePassesWithAWarningAndTheFileIsPutBack() async throws {
        let f = try ReviewLoopFixture()
        try f.shell("echo v1 > Package.resolved && git add Package.resolved && git commit -qm lock && echo mine >> README.md")
        let events = try await reviewOnce(f, effect: "echo rebuilt > Package.resolved", ignored: .standard)
        #expect(events.last == .runFinished(.approved))
        #expect(!events.contains { if case .warning(.reviewerChangedFiles) = $0 { true } else { false } })
        var tolerated: [WorkspaceChange] = []
        for case .warning(.reviewerChangedIgnoredFiles("rev", 1, let changes)) in events { tolerated = changes }
        #expect(tolerated == [WorkspaceChange(path: "Package.resolved", kind: .modified)])
        // Put back; the user's own change is kept.
        #expect(try f.shell("cat Package.resolved") == "v1")
        #expect(try f.shell("git status --porcelain") == "M README.md")
    }

    @Test func aNewUntrackedLockFileIsRemovedAndOtherFilesStillFail() async throws {
        let f = try ReviewLoopFixture()
        try f.shell("echo mine >> README.md")
        let events = try await reviewOnce(f, effect: "echo x > yarn.lock", ignored: .standard)
        #expect(events.last == .runFinished(.approved))
        #expect(!FileManager.default.fileExists(atPath: f.repo.file("yarn.lock").path))

        let g = try ReviewLoopFixture()
        try g.shell("echo mine >> README.md")
        let failed = try await reviewOnce(g, effect: "echo x > yarn.lock && echo y > notes.txt", ignored: .standard)
        #expect(failed.last == .runFinished(.reviewerFailed))
        var changes: [WorkspaceChange] = []
        for case .warning(.reviewerChangedFiles(_, _, let found, _, _)) in failed { changes = found }
        #expect(changes == [WorkspaceChange(path: "notes.txt", kind: .created)])
        #expect(failed.contains { if case .warning(.reviewerChangedIgnoredFiles) = $0 { true } else { false } })
    }

    @Test func reviewLoopKeepsTheExecutorsLockFileChangesAndUndoesTheReviewers() async throws {
        let f = try ReviewLoopFixture()
        try f.shell("echo v1 > package-lock.json && git add -A && git commit -qm lock")
        let catalog = f.catalog(
            executorEnv: ["FAKE_SIDE_EFFECT": "echo v2 > package-lock.json"],
            reviewerEnv: ["FAKE_SIDE_EFFECT": "echo reviewer > package-lock.json", "FAKE_APPROVE_AT": "2"]
        )
        let events = try await f.run(f.config(), catalog)
        #expect(events.last == .runFinished(.approved))
        // The executor's change is committed; the reviewer's never is.
        let committed = try f.shell("git log --name-only --format= main..HEAD | sort -u")
        #expect(committed == "fake-output.txt\npackage-lock.json")
        #expect(try f.shell("git show HEAD:package-lock.json") == "v2")
        #expect(try f.shell("git status --porcelain") == "")
        #expect(events.filter { if case .warning(.reviewerChangedIgnoredFiles) = $0 { true } else { false } }.count == 2)
    }

    @Test func withoutTheListTheToolFolderFailsTheReview() async throws {
        let f = try ReviewLoopFixture()
        try f.shell("echo mine >> README.md")
        let events = try await reviewOnce(f, effect: "mkdir -p .claude-flow && echo x > .claude-flow/x", ignored: .none)
        #expect(events.last == .runFinished(.reviewerFailed))
        #expect(!FileManager.default.fileExists(atPath: f.repo.file(".claude-flow/x").path))
    }

    @Test func reviewLoopNeverCommitsTheToolFolder() async throws {
        let f = try ReviewLoopFixture()
        // The folder is already there before the run (left by an earlier claude); the loop starts anyway.
        try f.shell("mkdir -p .claude-flow && echo old > .claude-flow/old")
        let catalog = f.catalog(
            executorEnv: ["FAKE_SIDE_EFFECT": "mkdir -p sub/.claude-flow && echo e > sub/.claude-flow/e"],
            reviewerEnv: ["FAKE_SIDE_EFFECT": "echo r > .claude-flow/r", "FAKE_APPROVE_AT": "2"]
        )
        let events = try await f.run(f.config(), catalog)
        #expect(events.last == .runFinished(.approved))
        let committed = try f.shell("git log --name-only --format= main..HEAD | sort -u")
        #expect(committed == "fake-output.txt")
        #expect(try f.shell("git status --porcelain --untracked-files=all") == "?? .claude-flow/old\n?? .claude-flow/r\n?? sub/.claude-flow/e")
    }

    @Test func readinessDoesNotCountTheToolFolderAsChanges() async throws {
        let f = try ReviewLoopFixture()
        try f.shell("mkdir -p .claude-flow && echo x > .claude-flow/x")
        #expect(await ProjectReadiness.check(f.repo.url.path, runner: TestSupport.runner()).state == .clean)
        #expect(await ProjectReadiness.check(f.repo.url.path, runner: TestSupport.runner(), ignoredPaths: .none).state
            == .dirty(files: [".claude-flow/"]))
    }

    @Test func mergesAndTheConflictCommitNeverBringTheToolFolder() async throws {
        let f = try ReviewLoopFixture()
        let manager = WorktreeManager(
            repository: f.repo.url, orchestraId: "o1", root: f.scratch.url.appendingPathComponent("worktrees/o1"),
            runner: TestSupport.runner()
        )
        try await manager.prepare()
        let t1 = try await manager.createTaskWorktree("t1")
        let t2 = try await manager.createTaskWorktree("t2")
        try f.shell("cd '\(t1.path)' && echo one > README.md && git commit -qam one")
        try f.shell("cd '\(t2.path)' && echo two > README.md && git commit -qam two")
        guard case .merged = try await manager.merge("t1", title: "One") else { Issue.record("t1"); return }
        // A maestro that ran in the integration worktree left its folder there.
        let integration = manager.integrationDirectory
        try f.shell("cd '\(integration.path)' && mkdir -p .claude-flow && echo x > .claude-flow/x")
        #expect(try await manager.merge("t2", title: "Two") == .conflict(files: ["README.md"]))
        let (fix, _) = try await manager.createConflictWorktree("t2")
        try f.shell("cd '\(fix.path)' && mkdir -p .claude-flow && echo y > .claude-flow/y")
        try f.shell("cd '\(fix.path)' && echo both > README.md && git commit -qam resolved")
        _ = try await manager.mergeResolved("t2", title: "Two")
        #expect(try f.shell("git log --name-only --format= notchestra/orq-o1 | grep -c claude-flow || true") == "0")
    }
}
