import Foundation
import Testing
@testable import NotchestraCore

@Suite struct RunDetailTests {
    private func detail(_ events: [RunEvent]) -> RunDetail {
        var detail = RunDetail()
        for event in events { detail.apply(event) }
        return detail
    }

    private let rejected = Verdict(approved: false, summary: "Missing tests", issues: [.init(severity: .high, description: "x")])
    private let approved = Verdict(approved: true, summary: "Ok", issues: [])

    private var roundOne: [RunEvent] {
        [
            .runStarted(runId: "r", workflow: "review-loop"),
            .roundStarted(round: 1, maxRounds: 3),
            .agentStarted(agentId: "kiro", role: .executor),
            .agentFinished(agentId: "kiro", exitCode: 0, duration: .seconds(1)),
            .agentStarted(agentId: "claude", role: .reviewer),
        ]
    }

    @Test func timelineFollowsTheRounds() {
        var d = detail(roundOne)
        #expect(d.rounds.count == 1)
        #expect(d.rounds[0].executor == .succeeded)
        #expect(d.rounds[0].reviewer == .running)

        for event: RunEvent in [
            .agentFinished(agentId: "claude", exitCode: 0, duration: .seconds(1)),
            .verdict(round: 1, rejected),
            .roundStarted(round: 2, maxRounds: 3),
            .agentStarted(agentId: "kiro", role: .executor),
        ] { d.apply(event) }
        #expect(d.rounds.map(\.reviewer) == [.rejected, .pending])
        #expect(d.rounds[1].executor == .running)
        #expect(d.rounds[0].verdict == rejected)

        for event: RunEvent in [
            .agentFinished(agentId: "kiro", exitCode: 0, duration: .seconds(1)),
            .agentStarted(agentId: "claude", role: .reviewer),
            .agentFinished(agentId: "claude", exitCode: 0, duration: .seconds(1)),
            .verdict(round: 2, approved),
            .runFinished(.approved),
        ] { d.apply(event) }
        #expect(d.rounds.map(\.reviewer) == [.rejected, .approved])
        #expect(d.state.outcome == .approved)
        #expect(d.state.round == 2)
    }

    @Test func executorTimeoutMarksTheExecutorFailed() {
        // A timeout ends the agent without `agentFinished`.
        let d = detail([
            .runStarted(runId: "r", workflow: "review-loop"),
            .roundStarted(round: 1, maxRounds: 3),
            .agentStarted(agentId: "kiro", role: .executor),
            .runFinished(.executorFailed),
        ])
        #expect(d.rounds[0].executor == .failed)
        #expect(d.rounds[0].reviewer == .pending)
        #expect(d.transcript.segments[0].isRunning == false)
    }

    @Test func reportedErrorWithExitZeroStillFails() {
        let d = detail(roundOne + [
            .agentFinished(agentId: "claude", exitCode: 0, duration: .seconds(1)),
            .runFinished(.reviewerFailed),
        ])
        #expect(d.rounds[0].reviewer == .failed)
    }

    @Test func nonZeroExitIsAFailedStep() {
        let d = detail(roundOne + [.agentFinished(agentId: "claude", exitCode: 1, duration: .seconds(1))])
        #expect(d.rounds[0].reviewer == .failed)
    }

    @Test func cancelMarksTheRunningStep() {
        let d = detail(roundOne + [.runFinished(.cancelled)])
        #expect(d.rounds[0].executor == .succeeded)
        #expect(d.rounds[0].reviewer == .cancelled)
    }

    @Test func workflowErrorMarksTheRunningStep() {
        var d = detail(roundOne)
        d.fail("git failed")
        #expect(d.rounds[0].reviewer == .failed)
        #expect(d.state.phase == .failed("git failed"))
    }

    @Test func warningsGoToTheRunAndToTheirRound() {
        let denial = PermissionDenial(tool: "Bash", detail: "python3 x.py")
        let d = detail(roundOne + [
            .warning(.permissionDenied(agentId: "claude", role: .reviewer, round: 1, denials: [denial])),
            .warning(.noChanges(round: 1)),
        ])
        #expect(d.warnings.count == 2)
        #expect(d.rounds[0].warnings == d.warnings)
    }

    @Test func startResetsEverything() {
        var d = detail(roundOne + [.runFinished(.approved)])
        d.start()
        #expect(d.rounds.isEmpty)
        #expect(d.transcript.segments.isEmpty)
        #expect(d.state.phase == .starting)
    }

    // MARK: Replay

    @Test func replayOfAStoredRunMatchesTheLiveRun() async throws {
        let f = try ReviewLoopFixture()
        let catalog = f.catalog(reviewerEnv: ["FAKE_APPROVE_AT": "2"])
        var live = RunDetail()
        for try await event in ReviewLoop(config: f.config()).run(context: f.context(catalog)) {
            live.apply(event)
        }
        let replayed = try f.store.detail(runId: "20261007-120000-test")

        #expect(replayed.rounds == live.rounds)
        #expect(replayed.transcript.segments.map(\.lines) == live.transcript.segments.map(\.lines))
        #expect(replayed.state.outcome == .approved)
        #expect(replayed.state.round == 2)
        #expect(replayed.state.detail == "Approved in round 2: All criteria met.")
        #expect(replayed.record?.config.task == f.config().task)
        #expect(replayed.state.elapsed() >= 0)
        #expect(replayed.state.finishedAt != nil)

        // stderr of the fake executor keeps its stream.
        #expect(replayed.transcript.segments[0].lines.contains(.init(stream: .stderr, text: "fake-executor: working")))

        // Prompts are read back for each segment, including the reviewer.
        let reviewer = try #require(replayed.transcript.segments.first { $0.role == .reviewer })
        let prompt = try #require(f.store.prompt(runId: "20261007-120000-test", segment: reviewer))
        #expect(prompt.contains("strict code reviewer"))
    }

    @Test func replayOfARunClosedWithoutOutcomeIsAFailure() throws {
        let scratch = try TempDir()
        let store = RunStore(root: scratch.url)
        let start = Date(timeIntervalSince1970: 1000)
        var record = RunRecord(
            runId: "x", workflow: "review-loop",
            config: ReviewLoopConfig(executor: "a", reviewer: "b", workingDirectory: "/tmp/p", task: "t"),
            startedAt: start
        )
        record.finishedAt = start.addingTimeInterval(30)
        record.detail = "`git commit` failed: disk full"
        try store.save(record)
        try store.append(.runStarted(runId: "x", workflow: "review-loop"), runId: "x", at: start)
        try store.append(.roundStarted(round: 1, maxRounds: 5), runId: "x", at: start)
        try store.append(.agentStarted(agentId: "a", role: .executor), runId: "x", at: start)

        let detail = try store.detail(runId: "x")
        #expect(detail.state.phase == .failed("`git commit` failed: disk full"))
        #expect(detail.state.elapsed() == 30)
        #expect(detail.rounds[0].executor == .failed)
    }

    @Test func replaySkipsATruncatedLastLine() throws {
        let scratch = try TempDir()
        let store = RunStore(root: scratch.url)
        let record = RunRecord(
            runId: "y", workflow: "review-loop",
            config: ReviewLoopConfig(executor: "a", reviewer: "b", workingDirectory: "/tmp/p", task: "t"),
            startedAt: Date()
        )
        try store.save(record)
        try store.append(.runStarted(runId: "y", workflow: "review-loop"), runId: "y")
        let url = store.directory(for: "y").appendingPathComponent("events.jsonl")
        let handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(#"{"at":"2026-10-07T23:00:44Z","type":"roundSt"#.utf8))
        try handle.close()

        let detail = try store.detail(runId: "y")
        #expect(detail.state.phase == .running)
        #expect(detail.record?.isOpen == true)
    }
}
