import Foundation
import Testing
@testable import NotchestraCore

/// A repository, fake agents and a way to answer approvals, for orchestra tests.
final class OrchestraFixture: @unchecked Sendable {
    let base: ReviewLoopFixture
    let approvals = ApprovalCenter()
    let control = OrchestraControl()
    var repo: TempDir { base.repo }
    var store: RunStore { base.store }
    var log: URL { base.scratch.file("executor-log") }
    var worktrees: URL { base.scratch.url.appendingPathComponent("worktrees") }

    init() throws {
        base = try ReviewLoopFixture()
    }

    func catalog(sleep: String = "0", score: String? = nil, plannerEnv: [String: String] = [:], extraExecutorEnv: [String: String] = [:]) -> AgentCatalog {
        var executorEnv = ["FAKE_FILE_FROM_PROMPT": "1", "FAKE_LOG": log.path, "FAKE_SLEEP": sleep]
        executorEnv.merge(extraExecutorEnv) { $1 }
        var planner = ["FAKE_STATE_FILE": base.scratch.file("planner-state").path]
        if let score { planner["FAKE_SCORE"] = score }
        planner.merge(plannerEnv) { $1 }
        return AgentCatalog(agents: [
            TestSupport.agent(id: "maestro", script: "fake-planner.sh", env: planner),
            TestSupport.agent(id: "exec", script: "fake-executor.sh", env: executorEnv),
            TestSupport.agent(id: "exec2", script: "fake-executor.sh", env: executorEnv),
            TestSupport.agent(id: "broken", script: "fake-executor.sh", env: ["FAKE_EXIT_CODE": "1"]),
            TestSupport.agent(id: "fixer", script: "fake-executor.sh", env: ["FAKE_RESOLVE_CONFLICTS": "1"]),
            TestSupport.agent(id: "slow", script: "fake-slow.sh", env: ["FAKE_PID_FILE": base.scratch.file("slow.pid").path, "FAKE_SLEEP": "30"]),
            TestSupport.agent(id: "rev", script: "fake-reviewer.sh", env: ["FAKE_STATE_FILE": base.reviewerState, "FAKE_APPROVE_AT": "1"]),
        ])
    }

    func policy(executors: [String] = ["exec", "exec2"], maxPerAgent: Int = 5, limits: [String: Int] = [:]) -> RoutingPolicy {
        RoutingPolicy(
            maestro: ["maestro"], executors: [.init(agents: executors)], reviewers: [.init(agents: ["rev"])],
            conflictResolvers: ["fixer"], maxParallel: 3, maxPerAgent: maxPerAgent, agentLimits: limits
        )
    }

    func orchestra(
        _ catalog: AgentCatalog, policy: RoutingPolicy? = nil, autoApprove: Bool = true, maxParallel: Int? = nil, maxRounds: Int = 2,
        finalReview: Bool = false, maxWaves: Int = 2
    ) -> Orchestra {
        Orchestra(
            orchestraId: "o1",
            config: OrchestraConfig(request: "Make three files", workingDirectory: repo.url.path, maxParallel: maxParallel,
                                    maxRounds: maxRounds, autoApprove: autoApprove, finalReview: finalReview,
                                    maxWaves: maxWaves),
            catalog: catalog, policy: policy ?? self.policy(), runner: TestSupport.runner(), store: store,
            approvals: approvals, control: control, worktreeRoot: worktrees.appendingPathComponent("o1")
        )
    }

    /// Runs to the end. `answer` decides each approval request (nil leaves it open).
    func run(_ orchestra: Orchestra, answer: @escaping @Sendable (ApprovalRequest, Events) async -> String? = { _, _ in "approve" }) async throws -> [OrchestraEvent] {
        let events = Events()
        let approvals = approvals
        let approver = Task {
            for await change in await approvals.changes() {
                guard case .requested(let request) = change else { continue }
                if let option = await answer(request, events) {
                    _ = try? await approvals.respond(to: request.id, option: option, channel: "test")
                }
            }
        }
        defer { approver.cancel() }
        for try await event in orchestra.run() { events.append(event) }
        return events.items
    }

    func shell(_ command: String) throws -> String { try base.shell(command) }

    var logLines: [String] {
        ((try? String(contentsOf: log, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
    }
}

final class Events: @unchecked Sendable {
    private let lock = NSLock()
    private var _items: [OrchestraEvent] = []
    func append(_ event: OrchestraEvent) { lock.withLock { _items.append(event) } }
    var items: [OrchestraEvent] { lock.withLock { _items } }

    func waitFor(timeout: Duration = .seconds(10), _ match: @escaping (OrchestraEvent) -> Bool) async -> Bool {
        (try? await waitUntil(timeout: timeout) { self.items.contains(where: match) }) ?? false
    }
}

extension OrchestraEvent {
    /// Short form without live output, to compare sequences.
    var skeleton: String? {
        switch self {
        case .started: "started"
        case .planningStarted(let id): "planning \(id)"
        case .maestroOutput, .taskRun: nil
        case .planReady(let score): "plan \(score.tasks.map(\.id).joined(separator: ","))"
        case .approvalRequested(let r): "ask \(r.kind.rawValue)"
        case .approvalResolved(let r): "answer \(r.optionId)"
        case .planApproved(let score): "approved \(score.tasks.map(\.id).joined(separator: ","))"
        case .integrationReady(let branch, _): "integration \(branch)"
        case .taskRerouted(let id, let executor, _, _): "reroute \(id) \(executor)"
        case .taskStarted(let id, _, let executor, _, let attempt, let purpose): "start \(id) \(executor) #\(attempt)\(purpose == .resolveConflict ? " fix" : "")"
        case .taskFinished(let id, _, let outcome, _): "end \(id) \(outcome?.rawValue ?? "error")"
        case .taskMerged(let id, let commit): "merged \(id)\(commit == nil ? " (empty)" : "")"
        case .taskConflict(let id, let files): "conflict \(id) \(files.joined(separator: ","))"
        case .taskFailed(let id, _): "failed \(id)"
        case .taskSkipped(let id, let dep): "skipped \(id)\(dep.map { " (\($0))" } ?? "")"
        case .finalReviewStarted(_, let wave): "review \(wave)"
        case .finalVerdict(let wave, let verdict, _): "verdict \(wave) \(verdict.map { $0.approved ? "approved" : "rejected" } ?? "none")"
        case .waveStarted(let wave, let tasks): "wave \(wave) \(tasks.map(\.id).joined(separator: ","))"
        case .paused: "paused"
        case .resumed: "resumed"
        case .finished(let outcome, _): "finished \(outcome.rawValue)"
        }
    }

    var finishedOutcome: OrchestraOutcome? {
        if case .finished(let outcome, _) = self { outcome } else { nil }
    }
}

extension Array where Element == OrchestraEvent {
    var skeleton: [String] { compactMap(\.skeleton) }
    func index(of text: String) -> Int? { skeleton.firstIndex(of: text) }
}

@Suite(.serialized) struct OrchestraTests {
    let f: OrchestraFixture
    init() throws { f = try OrchestraFixture() }

    @Test func runsIndependentTasksTogetherAndMergesInDependencyOrder() async throws {
        let head = try f.shell("git rev-parse HEAD")
        let events = try await f.run(f.orchestra(f.catalog(sleep: "0.5")))
        let s = events.skeleton
        #expect(s.prefix(6) == ["started", "planning maestro", "plan t1,t2,t3", "ask planApproval", "answer approve", "approved t1,t2,t3"])
        #expect(s.last == "finished completed")

        // Two tasks at the same time: both started before either ended.
        let lines = f.logLines
        #expect(Array(lines.prefix(2)).sorted() == ["start a.txt", "start b.txt"])
        let t1 = try #require(s.firstIndex { $0.hasPrefix("start t1") })
        let t2 = try #require(s.firstIndex { $0.hasPrefix("start t2") })
        let firstEnd = try #require(s.firstIndex { $0.hasPrefix("end ") })
        #expect(t1 < firstEnd && t2 < firstEnd)
        // t3 starts only after both dependencies are merged.
        let t3 = try #require(s.firstIndex { $0.hasPrefix("start t3") })
        #expect(try #require(events.index(of: "merged t1")) < t3)
        #expect(try #require(events.index(of: "merged t2")) < t3)

        // Integration has the three files; the project checkout is untouched.
        #expect(try f.shell("git diff --name-only \(head) notchestra/orq-o1").split(separator: "\n") == ["a.txt", "b.txt", "c.txt"])
        #expect(try f.shell("git branch --show-current") == "main")
        #expect(try f.shell("git status --porcelain").isEmpty)
        #expect(try f.shell("git rev-parse HEAD") == head)
        // Worktrees removed, branches kept.
        #expect(!FileManager.default.fileExists(atPath: f.worktrees.appendingPathComponent("o1").path))
        #expect(try f.shell("git worktree list").split(separator: "\n").count == 1)
        #expect(try f.shell("git branch --list 'notchestra/*'").split(separator: "\n").count == 4)

        // Each task run is in the RunStore, on its task branch.
        let runIds = events.compactMap { event -> (String, String)? in
            if case .taskStarted(let task, let run, _, _, _, _) = event { (task, run) } else { nil }
        }
        #expect(runIds.count == 3)
        for (task, run) in runIds {
            let record = try f.store.record(runId: run)
            #expect(record.branch == "notchestra/orq-o1-\(task)")
            #expect(record.outcome == .approved)
            #expect(record.config.task.contains("Request: Make three files"))
        }
    }

    @Test func maxParallelOneRunsOneTaskAtATime() async throws {
        let events = try await f.run(f.orchestra(f.catalog(sleep: "0.2"), maxParallel: 1))
        #expect(events.last?.finishedOutcome == .completed)
        #expect(f.logLines == ["start a.txt", "end a.txt", "start b.txt", "end b.txt", "start c.txt", "end c.txt"])
    }

    @Test func agentLimitKeepsTasksOfTheSameAgentApart() async throws {
        // Only "exec" can execute, with a limit of 1: t1 and t2 cannot run together.
        let policy = f.policy(executors: ["exec"], limits: ["exec": 1])
        let events = try await f.run(f.orchestra(f.catalog(sleep: "0.2"), policy: policy))
        #expect(events.last?.finishedOutcome == .completed)
        #expect(f.logLines == ["start a.txt", "end a.txt", "start b.txt", "end b.txt", "start c.txt", "end c.txt"])
        guard case .planReady(let plan)? = events.first(where: { if case .planReady = $0 { true } else { false } }) else {
            Issue.record("no plan"); return
        }
        #expect(plan.tasks[1].routing?.overLimit == true)
    }

    @Test func approvalWithAnEditedPlan() async throws {
        let control = f.control
        let events = try await f.run(f.orchestra(f.catalog(), autoApprove: false)) { request, events in
            guard request.kind == .planApproval, case .planReady(let plan)? = events.items.first(where: {
                if case .planReady = $0 { true } else { false }
            }) else { return nil }
            var editor = ScoreEditor(score: plan)
            editor.removeTask("t3")
            editor.setTitle("Create a.txt now", for: "t1")
            await control.submit(editor.score)
            return "approve"
        }
        let s = events.skeleton
        #expect(s.contains("answer approve"))
        #expect(s.contains("approved t1,t2"))
        #expect(!s.contains { $0.hasPrefix("start t3") })
        #expect(s.last == "finished completed")
        guard case .approvalResolved(let response)? = events.first(where: { if case .approvalResolved = $0 { true } else { false } }) else { return }
        #expect(response.channel == "test")
        #expect(try f.shell("git log --first-parent --format=%s notchestra/orq-o1").contains("Create a.txt now"))
    }

    @Test func cancellingThePlanCreatesNothing() async throws {
        let events = try await f.run(f.orchestra(f.catalog(), autoApprove: false)) { _, _ in "cancel" }
        #expect(events.skeleton.suffix(2) == ["answer cancel", "finished planCancelled"])
        #expect(try f.shell("git branch --list 'notchestra/*'").isEmpty)
    }

    @Test func failedTaskWaitsForADecisionWhileIndependentTasksGoOn() async throws {
        let score = #"{"tasks": [{"id": "t1", "title": "A", "files": ["a.txt"], "agent": "broken"}, {"id": "t2", "title": "B", "files": ["b.txt"], "agent": "exec"}, {"id": "t3", "title": "C", "files": ["c.txt"], "dependsOn": ["t1"], "agent": "exec"}]}"#
        let policy = f.policy(executors: ["broken", "exec", "exec2"])
        let events = try await f.run(f.orchestra(f.catalog(sleep: "0.3", score: score), policy: policy, autoApprove: false)) { request, events in
            switch request.kind {
            case .planApproval: return "approve"
            case .taskFailed:
                #expect(request.context["taskId"] == "t1")
                #expect(request.options.map(\.id) == ["retry", "skip", "cancel"])
                // Answer only after the independent task merged: it did not wait for the decision.
                _ = await events.waitFor { $0 == .taskMerged(taskId: "t2", commit: nil) || $0.skeleton == "merged t2" }
                return "retry"
            case .finalReviewRejected: return nil
            }
        }
        let s = events.skeleton
        #expect(s.last == "finished completed")
        let failed = try #require(s.firstIndex(of: "failed t1"))
        #expect(try #require(s.firstIndex(of: "merged t2")) > failed)
        #expect(s.contains("reroute t1 exec"))
        #expect(s.contains("start t1 exec #2"))
        #expect(try #require(s.firstIndex(of: "merged t1")) < (try #require(s.firstIndex { $0.hasPrefix("start t3") })))
    }

    @Test func skippingATaskSkipsItsDependents() async throws {
        let score = #"{"tasks": [{"id": "t1", "title": "A", "files": ["a.txt"], "agent": "broken"}, {"id": "t2", "title": "B", "files": ["b.txt"], "agent": "exec"}, {"id": "t3", "title": "C", "dependsOn": ["t1"]}, {"id": "t4", "title": "D", "dependsOn": ["t3"]}]}"#
        let policy = f.policy(executors: ["broken", "exec"])
        let events = try await f.run(f.orchestra(f.catalog(score: score), policy: policy, autoApprove: false)) { request, _ in
            request.kind == .planApproval ? "approve" : "skip"
        }
        let s = events.skeleton
        #expect(s.contains("skipped t1"))
        #expect(s.contains("skipped t3 (t1)"))
        #expect(s.contains("skipped t4 (t3)"))
        #expect(s.contains("merged t2"), "\(s)")
        #expect(s.last == "finished partial")
        if case .finished(_, let detail) = events.last { #expect(detail?.contains("skipped: t1, t3, t4") == true) }
    }

    @Test func cancelDecisionStopsEverythingAndKeepsBranches() async throws {
        let score = #"{"tasks": [{"id": "t1", "title": "A", "agent": "broken"}, {"id": "t2", "title": "B", "dependsOn": ["t1"]}]}"#
        let policy = f.policy(executors: ["broken", "exec"])
        let events = try await f.run(f.orchestra(f.catalog(score: score), policy: policy, autoApprove: false)) { request, _ in
            request.kind == .planApproval ? "approve" : "cancel"
        }
        #expect(events.skeleton.suffix(2) == ["answer cancel", "finished cancelled"])
        #expect(try f.shell("git branch --list 'notchestra/*'").contains("notchestra/orq-o1-t1"))
        #expect(!FileManager.default.fileExists(atPath: f.worktrees.appendingPathComponent("o1").path))
    }

    @Test func autoApproveRetriesOnceWithAnotherAgentThenSkips() async throws {
        let score = #"{"tasks": [{"id": "t1", "title": "A", "files": ["a.txt"], "agent": "broken"}]}"#
        let ok = try await f.run(f.orchestra(f.catalog(score: score), policy: f.policy(executors: ["broken", "exec"])))
        #expect(ok.skeleton.contains("reroute t1 exec"))
        #expect(ok.last?.finishedOutcome == .completed)

        let g = try OrchestraFixture()
        let failing = try await g.run(g.orchestra(g.catalog(score: score), policy: g.policy(executors: ["broken"])))
        let s = failing.skeleton
        #expect(s.contains("failed t1"))
        #expect(s.contains("answer skip"))
        #expect(s.last == "finished partial")
    }

    @Test func mergeConflictIsResolvedByAnotherAgent() async throws {
        let score = #"{"tasks": [{"id": "t1", "title": "A", "files": ["shared.txt"]}, {"id": "t2", "title": "B", "files": ["shared.txt"]}]}"#
        let events = try await f.run(f.orchestra(f.catalog(score: score, extraExecutorEnv: ["FAKE_TAG_WITH_PWD": "1"])))
        let s = events.skeleton
        #expect(s.contains { $0.hasPrefix("conflict t") && $0.hasSuffix("shared.txt") })
        #expect(s.contains { $0.hasPrefix("start t") && $0.hasSuffix("fix") && $0.contains("fixer") })
        #expect(s.last == "finished completed")
        let content = try f.shell("git show notchestra/orq-o1:shared.txt")
        #expect(!content.contains("<<<<<<<"))
        #expect(content.contains("line 1 t1"))
        #expect(content.contains("line 1 t2"))
    }

    @Test func pauseHoldsNewTasksUntilResume() async throws {
        await f.control.pause()
        let control = f.control
        let orchestra = f.orchestra(f.catalog())
        let events = Events()
        let runner = Task { for try await event in orchestra.run() { events.append(event) } }
        #expect(await events.waitFor { if case .integrationReady = $0 { true } else { false } })
        try await Task.sleep(for: .milliseconds(300))
        #expect(!events.items.skeleton.contains { $0.hasPrefix("start t") })
        await control.resume()
        try await runner.value
        let s = events.items.skeleton
        #expect(s.contains("resumed"))
        #expect(s.last == "finished completed")
    }

    @Test func cancellingTheStreamKillsTheAgents() async throws {
        let score = #"{"tasks": [{"id": "t1", "title": "A", "agent": "slow"}]}"#
        let orchestra = f.orchestra(f.catalog(score: score), policy: f.policy(executors: ["slow"]))
        let events = Events()
        let consumer = Task { for try await event in orchestra.run() { events.append(event) } }
        let pid = try await waitForPid(f.base.scratch.file("slow.pid"), timeout: .seconds(10))
        consumer.cancel()
        _ = try? await consumer.value
        #expect(try await waitUntil(timeout: .seconds(10)) { !TestSupport.isAlive(pid) })
        #expect(try await waitUntil(timeout: .seconds(10)) {
            !FileManager.default.fileExists(atPath: self.f.worktrees.appendingPathComponent("o1").path)
        })
    }

    @Test func preconditionsAreThrownBeforeStarting() async throws {
        let empty = try TempDir()
        let orchestra = Orchestra(
            config: OrchestraConfig(request: "x", workingDirectory: empty.url.path), catalog: f.catalog(), policy: f.policy(),
            runner: TestSupport.runner(), store: nil
        )
        await #expect(throws: OrchestraError.notAGitRepository(empty.url.path)) {
            for try await _ in orchestra.run() {}
        }
        let noMaestro = Orchestra(
            config: OrchestraConfig(request: "x", workingDirectory: f.repo.url.path), catalog: f.catalog(),
            policy: RoutingPolicy(maestro: ["ghost"], executors: [], reviewers: [], conflictResolvers: []),
            runner: TestSupport.runner(), store: nil
        )
        await #expect(throws: OrchestraError.noMaestro) { for try await _ in noMaestro.run() {} }
        await #expect(throws: OrchestraError.invalidConfig(["request is empty."])) {
            for try await _ in Orchestra(config: OrchestraConfig(request: " ", workingDirectory: "/"), catalog: f.catalog()).run() {}
        }
    }

    @Test func maestroFailureEndsAsFailed() async throws {
        let events = try await f.run(f.orchestra(f.catalog(plannerEnv: ["FAKE_EXIT_CODE": "3"])))
        #expect(events.skeleton == ["started", "planning maestro", "finished failed"])
        if case .finished(_, let detail) = events.last { #expect(detail?.contains("exited with code 3") == true) }
    }

    // MARK: Final review

    @Test func finalReviewApprovesTheWholeDiff() async throws {
        let prompt = f.base.scratch.file("review-prompt.txt")
        let events = try await f.run(f.orchestra(f.catalog(plannerEnv: ["FAKE_REVIEW_PROMPT_FILE": prompt.path]), finalReview: true))
        let s = events.skeleton
        #expect(s.suffix(3) == ["review 0", "verdict 0 approved", "finished approved"])
        #expect(try #require(s.firstIndex(of: "review 0")) > (try #require(s.lastIndex { $0.hasPrefix("merged ") })))
        let text = try String(contentsOf: prompt, encoding: .utf8)
        #expect(text.contains("Request:\nMake three files"))
        #expect(text.contains("- t3: Join them"))
        #expect(text.contains("+++ b/c.txt"))
        #expect(text.contains("You are the maestro"))
        if case .finished(_, let detail) = events.last { #expect(detail?.hasPrefix("Final review approved: The request is done.") == true) }
    }

    @Test func rejectedReviewStartsACorrectionWave() async throws {
        let events = try await f.run(f.orchestra(f.catalog(plannerEnv: ["FAKE_REVIEW_APPROVE_AT": "2"]), finalReview: true))
        let s = events.skeleton
        #expect(s.contains("verdict 0 rejected"))
        #expect(s.contains("wave 1 w1-1"))
        #expect(s.contains { $0.hasPrefix("start w1-1 ") })
        #expect(s.contains("merged w1-1"))
        #expect(s.suffix(3) == ["review 1", "verdict 1 approved", "finished approved"])
        guard case .waveStarted(_, let tasks)? = events.first(where: { if case .waveStarted = $0 { true } else { false } }) else { return }
        #expect(tasks[0].title == "Fix a.txt")
        #expect(tasks[0].files == ["a.txt"])
        #expect(tasks[0].executor != nil)
        // The wave changed a.txt again on the integration branch.
        #expect(try f.shell("git show notchestra/orq-o1:a.txt") == "line 1\nline 2")
    }

    @Test func afterTheLastWaveItAsksAndKeepsTheResult() async throws {
        let events = try await f.run(f.orchestra(f.catalog(plannerEnv: ["FAKE_REVIEW_APPROVE_AT": "0"]), finalReview: true))
        let s = events.skeleton
        #expect(s.contains("wave 1 w1-1"))
        #expect(s.contains("wave 2 w2-1"))
        #expect(!s.contains("wave 3 w3-1"))
        #expect(s.suffix(4) == ["verdict 2 rejected", "ask finalReviewRejected", "answer accept", "finished notApproved"])
        if case .finished(_, let detail) = events.last {
            #expect(detail?.contains("Review 3 found problems.") == true)
            #expect(detail?.contains("5 tasks merged") == true)
        }
    }

    @Test func noWavesAndCancelAfterTheReview() async throws {
        let events = try await f.run(f.orchestra(f.catalog(plannerEnv: ["FAKE_REVIEW_APPROVE_AT": "0"]), autoApprove: false,
                                                 finalReview: true, maxWaves: 0)) { request, _ in
            request.kind == .planApproval ? "approve" : (request.kind == .finalReviewRejected ? "cancel" : nil)
        }
        #expect(events.skeleton.suffix(4) == ["verdict 0 rejected", "ask finalReviewRejected", "answer cancel", "finished cancelled"])
        #expect(try f.shell("git branch --list 'notchestra/orq-o1'").contains("notchestra/orq-o1"))
    }

    @Test func maestroThatFailsTheReviewStillAsks() async throws {
        let events = try await f.run(f.orchestra(f.catalog(plannerEnv: ["FAKE_REVIEW_EXIT_CODE": "4"]), finalReview: true))
        let s = events.skeleton
        #expect(s.suffix(4) == ["verdict 0 none", "ask finalReviewRejected", "answer accept", "finished notApproved"])
        if case .finished(_, let detail) = events.last { #expect(detail?.contains("could not run: Maestro 'maestro' exited with code 4") == true) }
    }
}

@Suite struct CorrectionWaveTests {
    @Test func groupsIssuesByFileAndPutsTheRestLast() {
        let verdict = Verdict(approved: false, summary: "Not done.", issues: [
            .init(severity: .low, description: "General polish"),
            .init(severity: .medium, description: "Missing test", file: "Tests/A.swift"),
            .init(severity: .high, description: "Crash", file: "Sources/A.swift"),
            .init(severity: .low, description: "Rename", file: "Tests/A.swift"),
            .init(severity: .low, description: "Typo", file: " "),
        ])
        let tasks = CorrectionWave.tasks(from: verdict, wave: 2)
        #expect(tasks.map(\.id) == ["w2-1", "w2-2", "w2-3"])
        #expect(tasks.map(\.title) == ["Fix Tests/A.swift", "Fix Sources/A.swift", "Fix the remaining issues"])
        #expect(tasks.map(\.complexity) == [2, 3, 1])
        #expect(tasks[0].criteria == ["Missing test", "Rename"])
        #expect(tasks[0].files == ["Tests/A.swift"])
        #expect(tasks[2].files.isEmpty)
        #expect(tasks[2].criteria == ["General polish", "Typo"])
        #expect(tasks[0].description.contains("rejected the result: Not done."))
        #expect(tasks[0].description.contains("- [medium] Missing test (Tests/A.swift)"))
        #expect(tasks.allSatisfy { $0.dependsOn.isEmpty })
        #expect(Score(request: "r", tasks: tasks).problems.isEmpty)
    }

    @Test func withoutIssuesTheSummaryBecomesTheTask() {
        let tasks = CorrectionWave.tasks(from: Verdict(approved: false, summary: "Half done.", issues: []), wave: 1)
        #expect(tasks.count == 1)
        #expect(tasks[0].criteria == ["Half done."])
        #expect(tasks[0].complexity == 2)
    }
}
