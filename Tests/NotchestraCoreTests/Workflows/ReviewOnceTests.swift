import Foundation
import Testing
@testable import NotchestraCore

@Suite struct ReviewOnceTests {
    private let runId = "20261008-100000-rev1"

    private func config(_ f: ReviewLoopFixture, scope: ReviewScope = .uncommitted, criteria: [String] = ["Has a test"]) -> ReviewOnceConfig {
        ReviewOnceConfig(reviewer: "rev", workingDirectory: f.repo.url.path, task: "Add greeting.txt", acceptanceCriteria: criteria, scope: scope)
    }

    private func run(_ f: ReviewLoopFixture, _ config: ReviewOnceConfig, _ catalog: AgentCatalog? = nil) async throws -> [RunEvent] {
        let context = RunContext(runId: runId, agents: catalog ?? f.catalog(), runner: TestSupport.runner(), store: f.store)
        var events: [RunEvent] = []
        for try await event in ReviewOnce(config: config).run(context: context) { events.append(event) }
        return events
    }

    @Test func approvesUncommittedChangesWithOnlyTheReviewer() async throws {
        let f = try ReviewLoopFixture()
        try f.shell("echo hi > greeting.txt && echo more >> README.md")
        let headBefore = try f.shell("git rev-parse HEAD")
        let events = try await run(f, config(f))
        #expect(events.skeleton == [
            "runStarted(review-once)", "round 1/1", "start rev reviewer", "finish rev 0", "verdict 1 approved", "finished approved",
        ])
        #expect(f.reviewerCalls == 1)
        // No executor, no branch, no commit: the folder is left as it was.
        #expect(try f.shell("git rev-parse HEAD") == headBefore)
        #expect(try f.shell("git branch --show-current") == "main")
        let status = try f.shell("git status --porcelain | cut -c4- | LC_ALL=C sort | paste -sd , -")
        #expect(status == "README.md,greeting.txt", "\(status)")

        let record = try ReviewOnce.record(reviewId: runId, in: f.store)
        #expect(record.outcome == .approved)
        #expect(record.verdict?.approved == true)
        #expect(record.headCommit == headBefore)
        #expect(record.config.scope == .uncommitted)
        #expect(record.finishedAt != nil)
        let prompt = try #require(f.store.read(runId: runId, round: 1, file: "reviewer-prompt.md"))
        #expect(prompt.contains("Task the developer worked on:\nAdd greeting.txt"))
        #expect(prompt.contains("- Has a test"))
        #expect(prompt.contains("Inspect the uncommitted changes"))
        #expect(prompt.contains("Do not modify any files."))
        #expect(prompt.contains(ReviewLoopPrompts.verdictLanguage))
        #expect(f.store.verdict(runId: runId, round: 1)?.approved == true)
        #expect(try f.store.events(runId: runId).last?.event == .runFinished(.approved))
    }

    @Test func rejectionEndsAsRejected() async throws {
        let f = try ReviewLoopFixture()
        try f.shell("echo hi > greeting.txt")
        let events = try await run(f, config(f), f.catalog(reviewerEnv: ["FAKE_APPROVE_AT": "0"]))
        #expect(events.last == .runFinished(.maxRoundsReached))
        guard case .verdict(1, let verdict) = events.first(where: { if case .verdict = $0 { true } else { false } }) else {
            Issue.record("no verdict")
            return
        }
        #expect(!verdict.approved)
        #expect(verdict.issues.first?.file == "Sources/X.swift")
        let record = try ReviewOnce.record(reviewId: runId, in: f.store)
        #expect(record.outcome == .maxRoundsReached)
        #expect(record.detail == "Rejected: Attempt 1 is incomplete.")
    }

    @Test func reviewsCommitsSinceABase() async throws {
        let f = try ReviewLoopFixture()
        let base = try f.shell("git rev-parse HEAD")
        try f.shell("echo a > a.txt && git add -A && git commit -q -m a && echo b > b.txt && git add -A && git commit -q -m b")
        let short = String(base.prefix(7))
        let events = try await run(f, config(f, scope: .commits(since: short), criteria: []))
        #expect(events.last == .runFinished(.approved))
        let record = try ReviewOnce.record(reviewId: runId, in: f.store)
        #expect(record.config.scope == .commits(since: base)) // Resolved to the full hash.
        let prompt = try #require(f.store.read(runId: runId, round: 1, file: "reviewer-prompt.md"))
        #expect(prompt.contains("Inspect the commits since \(base) (use git log \(base)..HEAD and git diff \(base) HEAD)"))
        #expect(prompt.contains("- (none)"))
        #expect(prompt.contains("Approve only if the changes do what the task asks"))
    }

    @Test func retriesOnceWhenTheVerdictIsMissing() async throws {
        let f = try ReviewLoopFixture()
        try f.shell("echo hi > greeting.txt")
        let events = try await run(f, config(f), f.catalog(reviewerEnv: ["FAKE_BROKEN_CALLS": "1"]))
        #expect(events.last == .runFinished(.approved))
        #expect(f.reviewerCalls == 2)
        #expect(f.store.read(runId: runId, round: 1, file: "reviewer-retry-prompt.md")?.contains("did not end with a valid NOTCHESTRA_VERDICT") == true)
    }

    @Test func invalidVerdictAfterTheRetry() async throws {
        let f = try ReviewLoopFixture()
        try f.shell("echo hi > greeting.txt")
        let events = try await run(f, config(f), f.catalog(reviewerScript: "fake-broken-reviewer.sh"))
        #expect(events.last == .runFinished(.invalidVerdict))
        #expect(try ReviewOnce.record(reviewId: runId, in: f.store).outcome == .invalidVerdict)
    }

    @Test func reviewerFailure() async throws {
        let f = try ReviewLoopFixture()
        try f.shell("echo hi > greeting.txt")
        let events = try await run(f, config(f), f.catalog(reviewerEnv: ["FAKE_ERROR_MESSAGE": "Session expired", "FAKE_EXIT_CODE": "2"]))
        #expect(events.last == .runFinished(.reviewerFailed))
        let record = try ReviewOnce.record(reviewId: runId, in: f.store)
        #expect(record.detail == "Reviewer 'rev' exited with code 2 in round 1: Session expired")
    }

    /// agy answers with nothing (exit 0) when headless mode refused a tool. Asking again for the
    /// format would get the same nothing, so it fails right away with what agy said.
    @Test func emptyAnswerFailsWithTheReasonInsteadOfRetrying() async throws {
        let f = try ReviewLoopFixture()
        try f.shell("echo hi > greeting.txt")
        let catalog = f.catalog(
            reviewerEnv: ["FAKE_AGY_DENIED": "1"],
            reviewerOutput: .json(textPath: "response", permissionDenialsPath: "denied_actions")
        )
        let events = try await run(f, config(f), catalog)
        #expect(events.last == .runFinished(.reviewerFailed))
        #expect(f.reviewerCalls == 1)
        #expect(events.contains(.warning(.permissionDenied(
            agentId: "rev", role: .reviewer, round: 1, denials: [PermissionDenial(tool: "RunCommand", detail: "command")]
        ))))
        let record = try ReviewOnce.record(reviewId: runId, in: f.store)
        #expect(record.detail == #"Reviewer 'rev' answered with nothing in round 1: jetski: no output produced — a tool required the "command" permission that headless mode cannot prompt for, so it was auto-denied."#)
    }

    @Test func cancellationStopsTheReviewer() async throws {
        let f = try ReviewLoopFixture()
        try f.shell("echo hi > greeting.txt")
        let pidFile = f.scratch.file("pid")
        let catalog = f.catalog(reviewerScript: "fake-slow.sh", reviewerEnv: ["FAKE_PID_FILE": pidFile.path], reviewerTimeout: 60)
        let context = RunContext(runId: runId, agents: catalog, runner: TestSupport.runner(), store: f.store)
        let review = ReviewOnce(config: config(f))
        let task = Task { for try await _ in review.run(context: context) {} }
        let pid = try await waitForPid(pidFile)
        task.cancel()
        _ = await task.result
        #expect(try await waitUntil(timeout: .seconds(3)) { !TestSupport.isAlive(pid) })
        let record = try await waitUntilValue({ try? ReviewOnce.record(reviewId: runId, in: f.store) }, { $0.outcome != nil })
        #expect(record?.outcome == .cancelled)
    }

    // MARK: Preconditions

    @Test func nothingToReview() async throws {
        let f = try ReviewLoopFixture()
        await #expect(throws: ReviewOnceError.nothingToReview(.uncommitted)) { _ = try await run(f, config(f)) }
        let head = try f.shell("git rev-parse HEAD")
        await #expect(throws: ReviewOnceError.nothingToReview(.commits(since: head))) {
            _ = try await run(f, config(f, scope: .commits(since: head)))
        }
        // Nothing was written.
        #expect(!FileManager.default.fileExists(atPath: f.store.directory(for: runId).path))
        #expect(f.reviewerCalls == 0)
    }

    @Test func unknownCommitNotARepositoryAndInvalidConfig() async throws {
        let f = try ReviewLoopFixture()
        await #expect(throws: ReviewOnceError.unknownCommit("deadbeef")) {
            _ = try await run(f, config(f, scope: .commits(since: "deadbeef")))
        }
        let plain = try ReviewLoopFixture(git: false)
        try plain.shell("echo x > x.txt")
        await #expect(throws: ReviewOnceError.notAGitRepository(plain.repo.url.path)) { _ = try await run(plain, config(plain)) }
        let empty = ReviewOnceConfig(reviewer: "rev", workingDirectory: f.repo.url.path, task: "  ", scope: .commits(since: ""))
        await #expect(throws: ReviewOnceError.invalidConfig(["task is empty.", "base commit is empty."])) { _ = try await run(f, empty) }
        await #expect(throws: ConfigError.self) {
            _ = try await run(f, ReviewOnceConfig(reviewer: "nobody", workingDirectory: f.repo.url.path, task: "t", scope: .uncommitted))
        }
    }

    @Test func scopeCoding() throws {
        for scope in [ReviewScope.uncommitted, .commits(since: "abc123")] {
            let data = try JSONEncoder().encode(scope)
            #expect(try JSONDecoder().decode(ReviewScope.self, from: data) == scope)
        }
        #expect(ReviewOnceError.nothingToReview(.commits(since: "abc")).description == "There are no commits after abc to review.")
    }
}

@Suite struct GitWorkingChangesTests {
    @Test func uncommittedChangesIncludeUntrackedFiles() async throws {
        let f = try ReviewLoopFixture()
        try f.shell("printf 'one\\ntwo\\nthree' > new.txt && echo more >> README.md && mkdir -p sub && printf 'x\\n' > sub/a.txt"
            + " && printf '\\000\\001' > blob.bin && echo ignored > skip.log && echo '*.log' > .gitignore && git add .gitignore")
        let files = try await GitInspector(directory: f.repo.url, runner: TestSupport.runner()).workingChanges()
        #expect(files.map(\.path) == [".gitignore", "README.md", "blob.bin", "new.txt", "sub/a.txt"])
        #expect(files.first { $0.path == "README.md" } == ChangedFile(path: "README.md", status: .modified, additions: 1, deletions: 0))
        #expect(files.first { $0.path == "new.txt" } == ChangedFile(path: "new.txt", status: .added, additions: 3, deletions: 0))
        #expect(files.first { $0.path == "sub/a.txt" }?.additions == 1)
        #expect(files.first { $0.path == "blob.bin" }?.isBinary == true)
        #expect(files.first { $0.path == ".gitignore" }?.status == .added)
    }

    @Test func cleanTreeHasNoChanges() async throws {
        let f = try ReviewLoopFixture()
        #expect(try await GitInspector(directory: f.repo.url, runner: TestSupport.runner()).workingChanges().isEmpty)
    }

    @Test func recentCommitsNewestFirst() async throws {
        let f = try ReviewLoopFixture()
        try f.shell("echo a > a.txt && git add -A && git commit -q -m 'add a' && echo b > b.txt && git add -A && git commit -q -m 'add b'")
        let commits = try await GitInspector(directory: f.repo.url, runner: TestSupport.runner()).recentCommits(limit: 2)
        #expect(commits.map(\.subject) == ["add b", "add a"])
        #expect(commits[0].hash == (try f.shell("git rev-parse HEAD")))
        #expect(commits[0].shortHash.count >= 7 && commits[0].hash.hasPrefix(commits[0].shortHash))
        #expect(commits[0].date != nil)
    }

    @Test func parsesCommitLogWithSeparatorsInTheSubject() {
        let log = "abc\u{1F}ab\u{1F}fix: a | b\u{1F}2026-10-08T10:00:00-05:00\u{1E}\ndef\u{1F}de\u{1F}init\u{1F}bad-date\u{1E}\n"
        let commits = CommitSummary.parse(log)
        #expect(commits.map(\.subject) == ["fix: a | b", "init"])
        #expect(commits[0].date != nil && commits[1].date == nil)
    }
}

@Suite struct ReviewDraftTests {
    private let catalog = AgentCatalog(agents: [
        AgentDefinition(id: "claude", name: "Claude", executable: "claude", arguments: ["{prompt}"], timeoutSeconds: 1),
        AgentDefinition(id: "codex", name: "Codex", executable: "codex", arguments: ["{prompt}"], timeoutSeconds: 1),
    ])
    private let file = ChangedFile(path: "a", status: .added, additions: 1, deletions: 0)
    private let commits = [
        CommitSummary(hash: "c3", shortHash: "c3", subject: "three", date: nil),
        CommitSummary(hash: "c2", shortHash: "c2", subject: "two", date: nil),
    ]

    private func blockers(_ draft: ReviewDraft, changes: [ChangedFile]? = [], commits: [CommitSummary]? = nil, repo: Bool = true,
                          availability: [String: AgentAvailability] = [:], running: Bool = false) -> [ReviewDraft.Blocker] {
        draft.blockers(catalog: catalog, availability: availability, changes: changes, commits: commits ?? self.commits,
                       isRepository: repo, reviewInProgress: running)
    }

    @Test func uncommittedScope() {
        var draft = ReviewDraft()
        #expect(blockers(draft, changes: nil) == [.noReviewer, .emptyTask, .checkingChanges])
        draft.reviewer = "claude"
        draft.task = "Fix the login"
        #expect(blockers(draft, changes: []) == [.noUncommittedChanges])
        #expect(blockers(draft, changes: [file]).isEmpty)
        #expect(blockers(draft, changes: [file], availability: ["claude": .notFound]) == [.reviewerNotFound(executable: "claude")])
        #expect(blockers(draft, changes: [file], running: true) == [.reviewInProgress])
        #expect(blockers(draft, repo: false) == [.notARepository])
        #expect(draft.makeConfig(directory: "/p") == ReviewOnceConfig(reviewer: "claude", workingDirectory: "/p", task: "Fix the login", scope: .uncommitted))
    }

    @Test func commitsScope() {
        var draft = ReviewDraft(task: "t", reviewer: "codex", scopeKind: .commits)
        #expect(blockers(draft) == [.noBaseCommit])
        #expect(draft.makeConfig(directory: "/p") == nil)
        draft.applyDefaultBase(commits)
        #expect(draft.baseCommit == "c2") // Reviews the newest commit.
        #expect(blockers(draft).isEmpty)
        draft.baseCommit = "c3"
        #expect(blockers(draft) == [.noCommitsAfterBase])
        draft.applyDefaultBase(commits)
        #expect(draft.baseCommit == "c3") // A valid choice is kept.
        draft.baseCommit = "gone"
        draft.applyDefaultBase([commits[0]])
        #expect(draft.baseCommit == "c3")
        #expect(blockers(draft, commits: nil).isEmpty == false)
    }

    @Test func criteriaAreLinesWithoutBullets() {
        let draft = ReviewDraft(criteriaText: "- Has a test\n\n  Builds  \n- ")
        #expect(draft.criteria == ["Has a test", "Builds"])
    }

    @Test func reviewerDefaultsToAnotherInstalledAgent() {
        var draft = ReviewDraft()
        draft.applyDefaults(from: catalog, availability: [:], avoiding: "claude")
        #expect(draft.reviewer == "codex")
        draft.reviewer = ""
        draft.applyDefaults(from: catalog, availability: ["codex": .notFound], avoiding: "claude")
        #expect(draft.reviewer == "claude")
        draft.applyDefaults(from: catalog, availability: [:], avoiding: "claude")
        #expect(draft.reviewer == "claude") // Kept.
    }

    @Test func taskSuggestionDoesNotOverwrite() {
        var draft = ReviewDraft()
        draft.suggestTask("Add dark mode")
        #expect(draft.task == "Add dark mode")
        draft.suggestTask("Other")
        #expect(draft.task == "Add dark mode")
        #expect(ReviewDraft.Blocker.noCommitsAfterBase.message == "Não há commits depois do commit base.")
    }
}

@Suite struct TypedInputTests {
    @Test func rebuildsSubmittedLines() {
        var input = TypedInput()
        input.feed("add dark mode\r")
        input.feed("fix the tset")
        input.feed([0x7F, 0x7F, 0x7F])
        input.feed("est too\r")
        #expect(input.submitted == ["add dark mode", "fix the test too"])
    }

    @Test func skipsEscapeSequencesAndClears() {
        var input = TypedInput()
        input.feed("\u{1B}[A\u{1B}[1;5Chello\u{1B}OP world\r") // Arrows and F1 are dropped.
        input.feed("draft\u{15}real one\r") // Ctrl-U clears.
        input.feed("gone\u{03}") // Ctrl-C clears.
        input.feed("\u{1B}b\r") // Alt+b alone submits nothing.
        #expect(input.submitted == ["hello world", "real one"])
    }

    @Test func pasteAndNewlinesStayInTheLine() {
        var input = TypedInput()
        input.feed("first\u{0A}second line\r")
        input.feed("look at \u{1B}[200~a.swift\rb.swift\u{1B}[201~ please\r")
        #expect(input.submitted == ["first\nsecond line", "look at a.swift\nb.swift please"])
    }

    @Test func eraseHandlesMultibyteCharacters() {
        var input = TypedInput()
        input.feed("não é\u{7F}e\r")
        #expect(input.submitted == ["não e"])
    }

    @Test func promptsSkipCommandsAndShortAnswers() {
        var input = TypedInput()
        for line in ["/model", "add a dark mode toggle", "y", "1", "now add a test"] { input.feed(line + "\r") }
        #expect(input.prompts == ["add a dark mode toggle", "now add a test"])
        #expect(input.suggestedTask == "add a dark mode toggle\n\nnow add a test")
    }

    @Test func keepsTheLastLines() {
        var input = TypedInput()
        for index in 0..<(TypedInput.limit + 5) { input.feed("line \(index)\r") }
        #expect(input.submitted.count == TypedInput.limit)
        #expect(input.submitted.first == "line 5")
    }
}
