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
    var orchestras: OrchestraStore { OrchestraStore(root: base.scratch.url.appendingPathComponent("orchestras")) }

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
        finalReview: Bool = false, maxWaves: Int = 2, runTests: Bool = true, testCommand: String? = nil
    ) -> Orchestra {
        Orchestra(
            orchestraId: "o1",
            config: OrchestraConfig(request: "Make three files", workingDirectory: repo.url.path, maxParallel: maxParallel,
                                    maxRounds: maxRounds, autoApprove: autoApprove, finalReview: finalReview,
                                    maxWaves: maxWaves, runTests: runTests, testCommand: testCommand),
            catalog: catalog, policy: policy ?? self.policy(), runner: TestSupport.runner(), store: store,
            approvals: approvals, control: control, worktreeRoot: worktrees.appendingPathComponent("o1"),
            orchestraStore: orchestras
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
        case .maestroOutput, .maestroUsage, .taskRun: nil
        case .planReady(let score): "plan \(score.tasks.map(\.id).joined(separator: ","))"
        case .approvalRequested(let r): "ask \(r.kind.rawValue)"
        case .approvalResolved(let r): "answer \(r.optionId)"
        case .planApproved(let score): "approved \(score.tasks.map(\.id).joined(separator: ","))"
        case .integrationReady(let branch, _, _): "integration \(branch)"
        case .taskRerouted(let id, let executor, _, _): "reroute \(id) \(executor)"
        case .taskStarted(let id, _, let executor, _, let attempt, let purpose): "start \(id) \(executor) #\(attempt)\(purpose == .resolveConflict ? " fix" : "")"
        case .taskFinished(let id, _, let outcome, _): "end \(id) \(outcome?.rawValue ?? "error")"
        case .taskMerged(let id, let commit): "merged \(id)\(commit == nil ? " (empty)" : "")"
        case .taskConflict(let id, let files): "conflict \(id) \(files.joined(separator: ","))"
        case .taskFailed(let id, _): "failed \(id)"
        case .taskSkipped(let id, let dep): "skipped \(id)\(dep.map { " (\($0))" } ?? "")"
        case .taskTakenOver(let id, let agent, _): "taken \(id) \(agent)"
        case .taskHandedBack(let id, let choice): "back \(id) \(choice.rawValue)"
        case .testsStarted(let command, let wave): "tests \(wave)" + (command == nil ? " none" : "")
        case .testOutput: nil
        case .testsFinished(let result): "tests \(result.status.rawValue)"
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
            // It belongs to the project, not to its worktree.
            #expect(record.orchestra == RunOrigin(orchestraId: "o1", taskId: task, projectPath: f.repo.url.path))
            #expect(record.projectPath == f.repo.url.path)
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
                #expect(request.options.map(\.id) == ["retry", "skip", "takeOver", "cancel"])
                // Answer only after the independent task merged: it did not wait for the decision.
                _ = await events.waitFor { $0 == .taskMerged(taskId: "t2", commit: nil) || $0.skeleton == "merged t2" }
                return "retry"
            case .finalReviewRejected, .testsFailed: return nil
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

    @Test func controlCancelStopsTheAgentsAndStillFinishes() async throws {
        let score = #"{"tasks": [{"id": "t1", "title": "A", "agent": "slow"}, {"id": "t2", "title": "B", "dependsOn": ["t1"]}]}"#
        let orchestra = f.orchestra(f.catalog(score: score), policy: f.policy(executors: ["slow"]))
        let control = f.control
        let pidFile = f.base.scratch.file("slow.pid")
        let canceller = Task {
            let pid = try await waitForPid(pidFile, timeout: .seconds(10))
            await control.cancel()
            return pid
        }
        let events = try await f.run(orchestra)
        let pid = try await canceller.value
        #expect(events.last?.finishedOutcome == .cancelled)
        #expect(events.skeleton.contains("end t1 cancelled"))
        #expect(!TestSupport.isAlive(pid))
        #expect(!FileManager.default.fileExists(atPath: f.worktrees.appendingPathComponent("o1").path))
        #expect(try f.orchestras.record(id: "o1").outcome == .cancelled)
        #expect(try f.orchestras.state(id: "o1").progress(of: "t1").status == .cancelled)
    }

    @Test func preconditionsAreThrownBeforeStarting() async throws {
        let empty = try TempDir()
        let orchestra = Orchestra(
            config: OrchestraConfig(request: "x", workingDirectory: empty.url.path), catalog: f.catalog(), policy: f.policy(),
            runner: TestSupport.runner(), store: nil, orchestraStore: nil
        )
        await #expect(throws: OrchestraError.notAGitRepository(empty.url.path)) {
            for try await _ in orchestra.run() {}
        }
        let noMaestro = Orchestra(
            config: OrchestraConfig(request: "x", workingDirectory: f.repo.url.path), catalog: f.catalog(),
            policy: RoutingPolicy(maestro: ["ghost"], executors: [], reviewers: [], conflictResolvers: []),
            runner: TestSupport.runner(), store: nil, orchestraStore: nil
        )
        await #expect(throws: OrchestraError.noMaestro) { for try await _ in noMaestro.run() {} }
        await #expect(throws: OrchestraError.invalidConfig(["request is empty."])) {
            for try await _ in Orchestra(config: OrchestraConfig(request: " ", workingDirectory: "/"), catalog: f.catalog(), store: nil, orchestraStore: nil).run() {}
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

@Suite(.serialized) struct OrchestraStoreTests {
    let f: OrchestraFixture
    init() throws { f = try OrchestraFixture() }

    @Test func savesTheRecordEventsAndMaestroLogs() async throws {
        let events = try await f.run(f.orchestra(f.catalog(), finalReview: true))
        let store = f.orchestras
        let record = try store.record(id: "o1")
        #expect(record.outcome == .approved)
        #expect(!record.isOpen)
        #expect(record.config.workingDirectory == f.repo.url.path)
        #expect(record.integrationBranch == "notchestra/orq-o1")
        #expect(record.maestro == "maestro")
        #expect(record.progress.merged == 3)
        #expect(record.progress.total == 3)
        #expect(record.approvals.map(\.optionId) == ["approve"])
        // Each task points to its run in the RunStore.
        for (taskId, summary) in record.tasks {
            #expect(summary.status == .merged)
            let run = try #require(summary.runIds.first)
            #expect(try f.store.record(runId: run).branch == "notchestra/orq-o1-\(taskId)")
        }
        // No live output in events.jsonl; replay gives the same state as the live events.
        let stored = try store.events(id: "o1")
        #expect(!stored.contains { OrchestraStore.isLiveOutput($0.event) })
        var live = OrchestraState()
        for event in events { live.apply(event) }
        let replayed = OrchestraState.replay(stored)
        #expect(replayed.tasks == live.tasks)
        #expect(replayed.score == live.score)
        #expect(replayed.phase == .finished(.approved))
        #expect(replayed.finalVerdicts[0]?.approved == true)
        #expect(store.readMaestro(id: "o1", file: "plan-prompt.md")?.contains("Make three files") == true)
        #expect(store.readMaestro(id: "o1", file: "plan-output.txt")?.contains(ScoreParser.openMarker) == true)
        #expect(store.readMaestro(id: "o1", file: "review-0-prompt.md")?.contains("git diff") == true)
        // Summary and issues in the language of the request; the block keys stay in English.
        #expect(store.readMaestro(id: "o1", file: "review-0-prompt.md")?.contains(ReviewLoopPrompts.verdictLanguage) == true)
        #expect(store.readMaestro(id: "o1", file: "plan-prompt.md")?.contains("in the language of the request") == true)
        #expect(store.list().map(\.orchestraId) == ["o1"])
    }

    @Test func eventsRoundTripAndTruncatedLinesAreSkipped() throws {
        let store = f.orchestras
        let task = ScoreTask(id: "t1", title: "A", executor: "x", reviewer: "y", routing: RoutingReason(executorSource: .maestro))
        let plan = OrchestraApprovals.plan(orchestraId: "o2", score: Score(request: "r", tasks: [task]))
        let request = ApprovalRequest(id: plan.id, kind: plan.kind, title: plan.title, detail: plan.detail, options: plan.options,
                                      createdAt: Date(timeIntervalSince1970: 7), context: plan.context)
        let all: [OrchestraEvent] = [
            .started(orchestraId: "o2", request: "r", directory: "/d"),
            .planReady(Score(request: "r", tasks: [task])),
            .approvalRequested(request),
            .approvalResolved(ApprovalResponse(requestId: request.id, optionId: "approve", channel: "window", respondedAt: Date(timeIntervalSince1970: 3))),
            .taskStarted(taskId: "t1", runId: "r1", executor: "x", reviewer: "y", attempt: 1, purpose: .work),
            .taskRun(taskId: "t1", event: .agentFinished(agentId: "x", exitCode: 0, duration: .seconds(2))),
            .taskRun(taskId: "t1", event: .verdict(round: 1, Verdict(approved: true, summary: "ok", issues: []))),
            .taskConflict(taskId: "t1", files: ["a"]),
            .finalVerdict(wave: 0, verdict: nil, detail: "no"),
            .waveStarted(wave: 1, tasks: [task]),
            .finished(.partial, detail: "d"),
        ]
        for event in all { try store.append(event, id: "o2", at: Date(timeIntervalSince1970: 10)) }
        try store.append(.taskRun(taskId: "t1", event: .agentOutput(agentId: "x", line: "hi")), id: "o2")
        try store.append(.maestroOutput(line: "x", stream: .stdout), id: "o2")
        let url = store.directory(for: "o2").appendingPathComponent("events.jsonl")
        let handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(#"{"at": "2026-"#.utf8))
        try handle.close()
        #expect(try store.events(id: "o2").map(\.event) == all)
    }
}

@Suite struct OrchestraStateTests {
    private func task(_ id: String, deps: [String] = []) -> ScoreTask {
        ScoreTask(id: id, title: id.uppercased(), dependsOn: deps, executor: "kiro", reviewer: "claude")
    }

    @Test func followsAnOrchestraFromPlanToTheEnd() {
        var state = OrchestraState()
        let start = Date(timeIntervalSince1970: 1000)
        state.apply(.started(orchestraId: "o", request: "Do it", directory: "/p"), at: start)
        #expect(state.phase == .planning)
        state.apply(.planningStarted(agentId: "claude-opus"))
        state.apply(.maestroOutput(line: "  thinking  ", stream: .stderr))
        state.apply(.maestroOutput(line: " ", stream: .stdout))
        #expect(state.maestroLines == ["thinking"])
        let plan = Score(request: "Do it", tasks: [task("t1"), task("t2"), task("t3", deps: ["t1"])])
        state.apply(.planReady(plan))
        let request = OrchestraApprovals.plan(orchestraId: "o", score: plan)
        state.apply(.approvalRequested(request))
        #expect(state.phase == .awaitingApproval)
        #expect(state.pendingPlanApproval == request)
        #expect(state.progress == (0, 3))
        state.apply(.approvalResolved(ApprovalResponse(requestId: request.id, optionId: "approve", channel: "island")))
        #expect(state.pendingApprovals.isEmpty)
        var edited = plan
        edited.tasks.removeLast()
        state.apply(.planApproved(edited))
        #expect(state.phase == .running)
        #expect(state.tasks.keys.sorted() == ["t1", "t2"])
        state.apply(.integrationReady(branch: "notchestra/orq-o", baseCommit: "abc"))

        state.apply(.taskStarted(taskId: "t1", runId: "r1", executor: "kiro", reviewer: "claude", attempt: 1, purpose: .work))
        state.apply(.taskStarted(taskId: "t2", runId: "r2", executor: "kiro", reviewer: "claude", attempt: 1, purpose: .work))
        state.apply(.taskRun(taskId: "t1", event: .roundStarted(round: 2, maxRounds: 3)))
        state.apply(.taskRun(taskId: "t1", event: .agentStarted(agentId: "claude", role: .reviewer)))
        #expect(state.runningTasks.map(\.id) == ["t1", "t2"])
        #expect(state.progress(of: "t1").round == 2)
        #expect(state.progress(of: "t1").activeAgent == "claude")
        #expect(state.progress(of: "t1").activeRole == .reviewer)
        state.apply(.taskRun(taskId: "t1", event: .verdict(round: 2, Verdict(approved: true, summary: "ok", issues: []))))
        state.apply(.taskRun(taskId: "t1", event: .runFinished(.approved)))
        state.apply(.taskFinished(taskId: "t1", runId: "r1", outcome: .approved, detail: "Approved"))
        state.apply(.taskMerged(taskId: "t1", commit: "c1"))
        #expect(state.progress(of: "t1").status == .merged)
        #expect(state.progress(of: "t1").lastVerdict?.approved == true)
        #expect(state.progress == (1, 2))

        state.apply(.taskFinished(taskId: "t2", runId: "r2", outcome: .maxRoundsReached, detail: "Not approved"))
        state.apply(.taskFailed(taskId: "t2", detail: "Not approved"))
        #expect(state.progress(of: "t2").status == .waitingDecision)
        #expect(state.progress(of: "t2").detail == "Not approved")
        state.apply(.taskRerouted(taskId: "t2", executor: "gemini", reviewer: "claude", routing: RoutingReason(executorSource: .policy)))
        #expect(state.progress(of: "t2").status == .pending)
        #expect(state.score?.task(id: "t2")?.executor == "gemini")
        state.apply(.taskStarted(taskId: "t2", runId: "r3", executor: "gemini", reviewer: "claude", attempt: 2, purpose: .work))
        #expect(state.progress(of: "t2").runIds == ["r2", "r3"])
        #expect(state.progress(of: "t2").attempt == 2)
        state.apply(.taskConflict(taskId: "t2", files: ["a.txt"]))
        state.apply(.taskStarted(taskId: "t2", runId: "r4", executor: "kiro", reviewer: "claude", attempt: 2, purpose: .resolveConflict))
        #expect(state.progress(of: "t2").status == .resolvingConflict)
        #expect(state.progress(of: "t2").conflictFiles == ["a.txt"])
        state.apply(.taskMerged(taskId: "t2", commit: nil))

        state.apply(.finalReviewStarted(agentId: "claude-opus", wave: 0))
        #expect(state.phase == .reviewing(wave: 0))
        state.apply(.finalVerdict(wave: 0, verdict: Verdict(approved: false, summary: "no", issues: []), detail: nil))
        state.apply(.waveStarted(wave: 1, tasks: [ScoreTask(id: "w1-1", title: "Fix", executor: "kiro", reviewer: "claude")]))
        #expect(state.wave == 1)
        #expect(state.progress == (2, 3))
        #expect(state.progress(of: "w1-1").wave == 1)
        state.apply(.paused)
        #expect(state.isPaused)
        state.apply(.taskStarted(taskId: "w1-1", runId: "r5", executor: "kiro", reviewer: "claude", attempt: 1, purpose: .work))
        state.apply(.finished(.cancelled, detail: "Stopped"), at: start.addingTimeInterval(90))
        #expect(state.outcome == .cancelled)
        #expect(state.progress(of: "w1-1").status == .cancelled)
        #expect(!state.isPaused)
        #expect(state.elapsed(now: start.addingTimeInterval(500)) == 90)
        #expect(state.detail == "Stopped")
    }

    @Test func skippedTasksCountAsDone() {
        var state = OrchestraState()
        state.apply(.planApproved(Score(request: "r", tasks: [task("t1"), task("t2", deps: ["t1"])])))
        state.apply(.taskSkipped(taskId: "t1", dependency: nil))
        state.apply(.taskSkipped(taskId: "t2", dependency: "t1"))
        #expect(state.progress == (2, 2))
        #expect(state.progress(of: "t2").skippedBecause == "t1")
    }
}
