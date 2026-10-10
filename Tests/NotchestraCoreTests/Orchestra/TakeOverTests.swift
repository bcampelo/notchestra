import Foundation
import Testing
@testable import NotchestraCore

/// "Assumir": a task's agent stops, its worktree waits for the user's session, and the three ways
/// back (review, done, discard).
@Suite(.serialized) struct TakeOverTests {
    let f: OrchestraFixture
    init() throws { f = try OrchestraFixture() }

    static let one = #"{"tasks": [{"id": "t1", "title": "A", "files": ["a.txt"], "criteria": ["a.txt exists"]}]}"#

    /// Runs the orchestra in the background, approving the plan and leaving the other requests to
    /// `answer` (nil leaves them open).
    func start(
        _ orchestra: Orchestra, answer: @escaping @Sendable (ApprovalRequest) async -> String? = { _ in nil }
    ) -> (Events, Task<Void, Error>) {
        let events = Events()
        let approvals = f.approvals
        let approver = Task {
            for await change in await approvals.changes() {
                guard case .requested(let request) = change else { continue }
                let option = request.kind == .planApproval ? "approve" : await answer(request)
                if let option { _ = try? await approvals.respond(to: request.id, option: option, channel: "test") }
            }
        }
        let runner = Task {
            defer { approver.cancel() }
            for try await event in orchestra.run() { events.append(event) }
        }
        return (events, runner)
    }

    /// Takes t1 over while its executor works and returns the worktree.
    func takeOverWhileRunning(_ events: Events) async throws -> URL {
        #expect(await events.waitFor { $0.skeleton?.hasPrefix("start t1") == true })
        try await Task.sleep(for: .milliseconds(300))
        await f.control.takeOver("t1")
        #expect(await events.waitFor { $0.skeleton == "taken t1 exec" })
        let taken = events.items.compactMap { event -> String? in
            if case .taskTakenOver(_, _, let directory) = event { directory } else { nil }
        }
        return URL(fileURLWithPath: try #require(taken.first))
    }

    @Test func takingOverStopsTheAgentAndDoneMergesTheWorktree() async throws {
        let orchestra = f.orchestra(f.catalog(sleep: "5", score: Self.one), autoApprove: false)
        let (events, runner) = start(orchestra)
        let worktree = try await takeOverWhileRunning(events)
        // The agent was stopped before writing; the worktree is the task's.
        #expect(!f.logLines.contains("end a.txt"))
        #expect(events.items.skeleton.contains("end t1 cancelled"))
        #expect(try f.shell("git -C '\(worktree.path)' branch --show-current") == "notchestra/orq-o1-t1")

        // Nothing runs meanwhile, and the orchestra does not end on its own.
        try await Task.sleep(for: .milliseconds(500))
        #expect(events.items.last?.finishedOutcome == nil)

        try "by hand\n".write(to: worktree.appendingPathComponent("hand.txt"), atomically: true, encoding: .utf8)
        await f.control.handBack("t1", .done)
        try await runner.value
        let s = events.items.skeleton
        #expect(s.contains("back t1 done"))
        #expect(s.contains("merged t1"))
        #expect(s.last == "finished completed")
        #expect(try f.shell("git show notchestra/orq-o1:hand.txt") == "by hand")
        #expect(try f.shell("git log --format=%s notchestra/orq-o1-t1 -1") == "notchestra: t1 done by hand")
        let state = try f.orchestras.state(id: "o1")
        #expect(state.progress(of: "t1").status == .merged)
    }

    @Test func reviewGoesOnWithTheReviewerOverTheWholeTask() async throws {
        let orchestra = f.orchestra(f.catalog(sleep: "5", score: Self.one), autoApprove: false)
        let (events, runner) = start(orchestra)
        let worktree = try await takeOverWhileRunning(events)
        let base = try f.shell("git rev-parse notchestra/orq-o1")
        try "by hand\n".write(to: worktree.appendingPathComponent("a.txt"), atomically: true, encoding: .utf8)
        await f.control.handBack("t1", .review)
        try await runner.value

        let s = events.items.skeleton
        #expect(s.contains("back t1 review"))
        #expect(s.filter { $0.hasPrefix("start t1") }.count == 2)
        #expect(s.last == "finished completed")
        // The second run started with the reviewer, against where the task left the integration.
        let runIds = events.items.compactMap { event -> String? in
            if case .taskStarted(_, let run, _, _, _, _) = event { run } else { nil }
        }
        let record = try f.store.record(runId: try #require(runIds.last))
        #expect(record.config.reviewFirst)
        #expect(record.baseCommit == base)
        #expect(record.outcome == .approved)
        #expect(f.store.read(runId: record.runId, round: 1, file: "executor-prompt.md") == nil)
        #expect(f.store.read(runId: record.runId, round: 1, file: "reviewer-prompt.md")?.contains(base) == true)
        #expect(try f.shell("git show notchestra/orq-o1:a.txt") == "by hand")
    }

    @Test func discardThrowsTheSessionAwayAndGivesTheTaskBack() async throws {
        let orchestra = f.orchestra(f.catalog(sleep: "1.5", score: Self.one), autoApprove: false)
        let (events, runner) = start(orchestra)
        let worktree = try await takeOverWhileRunning(events)
        try "scratch\n".write(to: worktree.appendingPathComponent("scratch.txt"), atomically: true, encoding: .utf8)
        await f.control.handBack("t1", .discard)
        // The executor starts again once the worktree was cleaned.
        #expect(await events.waitFor { _ in events.items.skeleton.filter { $0.hasPrefix("start t1") }.count == 2 })
        #expect(events.items.skeleton.contains("back t1 discard"))
        #expect(!FileManager.default.fileExists(atPath: worktree.appendingPathComponent("scratch.txt").path))
        try await runner.value

        let s = events.items.skeleton
        #expect(s.last == "finished completed")
        // The executor ran again and its work is what got merged.
        #expect(f.logLines.filter { $0 == "start a.txt" }.count == 2)
        #expect(try f.shell("git show notchestra/orq-o1:a.txt") == "line 1")
        #expect((try? f.shell("git show notchestra/orq-o1:scratch.txt")) == nil)
    }

    @Test func aFailedTaskIsTakenOverInsteadOfDecided() async throws {
        let score = #"{"tasks": [{"id": "t1", "title": "A", "files": ["a.txt"], "agent": "broken"}]}"#
        let orchestra = f.orchestra(f.catalog(score: score), policy: f.policy(executors: ["broken"]), autoApprove: false)
        let (events, runner) = start(orchestra)
        #expect(await events.waitFor { $0.skeleton == "failed t1" })
        #expect(await events.waitFor { $0.skeleton == "ask taskFailed" })
        await f.control.takeOver("t1")
        #expect(await events.waitFor { $0.skeleton == "taken t1 broken" })
        // The open decision was answered by the take over.
        #expect(events.items.skeleton.contains("answer takeOver"))
        await f.control.handBack("t1", .done)
        try await runner.value
        #expect(events.items.skeleton.last == "finished completed")
        // What the failed agent left uncommitted was merged.
        #expect(try f.shell("git show notchestra/orq-o1:fake-output.txt") == "line 1")
    }

    @Test func commandsForTasksThatCannotBeTakenOverAreIgnored() async throws {
        let orchestra = f.orchestra(f.catalog(sleep: "0.5", score: Self.one))
        await f.control.handBack("t1", .done)
        await f.control.takeOver("nope")
        let events = try await f.run(orchestra)
        let s = events.skeleton
        #expect(!s.contains { $0.hasPrefix("taken") || $0.hasPrefix("back") })
        #expect(s.last == "finished completed")
    }

    @Test func cancellingWhileTakenOverEndsTheOrchestra() async throws {
        let orchestra = f.orchestra(f.catalog(sleep: "5", score: Self.one), autoApprove: false)
        let (events, runner) = start(orchestra)
        _ = try await takeOverWhileRunning(events)
        await f.control.cancel()
        try await runner.value
        #expect(events.items.last?.finishedOutcome == .cancelled)
        #expect(try f.orchestras.state(id: "o1").progress(of: "t1").status == .cancelled)
    }

    @Test func aPlanFromTheConversationSkipsThePlanningCall() async throws {
        let plan = Score(request: "", summary: "Um arquivo.", tasks: [
            ScoreTask(id: "t1", title: "A", criteria: ["a.txt exists"], files: ["a.txt"]),
        ])
        let orchestra = Orchestra(
            orchestraId: "o1",
            config: OrchestraConfig(request: "Um arquivo", workingDirectory: f.repo.url.path, maxRounds: 2,
                                    finalReview: false, plan: plan),
            catalog: f.catalog(), policy: f.policy(), runner: TestSupport.runner(), store: f.store,
            approvals: f.approvals, control: f.control, worktreeRoot: f.worktrees.appendingPathComponent("o1"),
            orchestraStore: f.orchestras
        )
        // Nobody answers: the plan was approved in the conversation.
        let events = try await f.run(orchestra) { _, _ in nil }
        let s = events.skeleton
        #expect(s.prefix(6) == ["started", "planning maestro", "plan t1", "ask planApproval", "answer approve", "approved t1"])
        #expect(s.last == "finished completed")
        #expect(!FileManager.default.fileExists(atPath: f.base.scratch.file("planner-state").path))
        let response = try #require(try f.orchestras.record(id: "o1").approvals.first)
        #expect(response.channel == "window")
    }

    @Test func anInvalidPlanFromTheConversationFails() async throws {
        let plan = Score(request: "", tasks: [ScoreTask(id: "t1", title: "A", dependsOn: ["t1"])])
        let orchestra = Orchestra(
            orchestraId: "o1",
            config: OrchestraConfig(request: "x", workingDirectory: f.repo.url.path, plan: plan),
            catalog: f.catalog(), policy: f.policy(), runner: TestSupport.runner(), store: f.store,
            approvals: f.approvals, control: f.control, worktreeRoot: f.worktrees.appendingPathComponent("o1"),
            orchestraStore: f.orchestras
        )
        let events = try await f.run(orchestra)
        #expect(events.last?.finishedOutcome == .failed)
    }
}
