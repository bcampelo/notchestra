import Foundation
import Testing
@testable import NotchestraCore

@Suite struct RunStateTests {
    private let t0 = Date(timeIntervalSince1970: 1_000_000)
    private func at(_ seconds: TimeInterval) -> Date { t0.addingTimeInterval(seconds) }

    private let rejected = Verdict(
        approved: false, summary: "Missing tests.",
        issues: [.init(severity: .high, description: "No tests", file: "a.py")]
    )
    private let approved = Verdict(approved: true, summary: "All good.", issues: [])

    private func fold(_ events: [(TimeInterval, RunEvent)], into state: RunState = RunState()) -> RunState {
        var state = state
        for (time, event) in events { state.apply(event, at: at(time)) }
        return state
    }

    @Test func startsIdle() {
        let state = RunState()
        #expect(state.phase == .idle)
        #expect(!state.isActive && !state.isFinished)
        #expect(state.round == 0)
        #expect(state.elapsed(at: at(100)) == 0)
    }

    @Test func followsAnApprovedRun() {
        var state = RunState()
        state.start(at: t0)
        #expect(state.phase == .starting)
        #expect(state.isActive)

        state = fold([
            (1, .runStarted(runId: "r1", workflow: "review-loop")),
            (1, .roundStarted(round: 1, maxRounds: 3)),
            (1, .agentStarted(agentId: "kiro", role: .executor)),
            (2, .agentOutput(agentId: "kiro", line: "Editing file")),
        ], into: state)
        #expect(state.phase == .running)
        #expect(state.runId == "r1")
        #expect(state.round == 1 && state.maxRounds == 3)
        #expect(state.activeAgent == .init(id: "kiro", role: .executor))
        #expect(state.lastOutputLine == "Editing file")
        #expect(state.elapsed(at: at(10)) == 10)

        state = fold([
            (5, .agentFinished(agentId: "kiro", exitCode: 0, duration: .seconds(4))),
            (5, .agentStarted(agentId: "claude", role: .reviewer)),
            (6, .agentOutput(agentId: "claude", line: "Reading diff")),
            (9, .verdict(round: 1, rejected)),
            (9, .agentFinished(agentId: "claude", exitCode: 0, duration: .seconds(4))),
            (9, .roundStarted(round: 2, maxRounds: 3)),
            (9, .agentStarted(agentId: "kiro", role: .executor)),
        ], into: state)
        #expect(state.round == 2)
        #expect(state.activeAgent == .init(id: "kiro", role: .executor))
        #expect(state.recentOutput.isEmpty, "output resets when a new agent starts")
        #expect(state.lastVerdict == .init(round: 1, verdict: rejected))

        state = fold([
            (12, .agentFinished(agentId: "kiro", exitCode: 0, duration: .seconds(3))),
            (12, .agentStarted(agentId: "claude", role: .reviewer)),
            (15, .verdict(round: 2, approved)),
            (15, .agentFinished(agentId: "claude", exitCode: 0, duration: .seconds(3))),
            (15, .runFinished(.approved)),
        ], into: state)
        #expect(state.phase == .finished(.approved))
        #expect(state.outcome == .approved)
        #expect(state.isFinished && !state.isActive)
        #expect(state.activeAgent == nil)
        #expect(state.lastVerdict?.verdict == approved)
        #expect(state.elapsed(at: at(500)) == 15, "elapsed time freezes at the end")
    }

    @Test func followsARejectedRun() {
        let state = fold([
            (0, .runStarted(runId: "r2", workflow: "review-loop")),
            (0, .roundStarted(round: 1, maxRounds: 1)),
            (0, .agentStarted(agentId: "exec", role: .executor)),
            (1, .agentFinished(agentId: "exec", exitCode: 0, duration: .seconds(1))),
            (1, .agentStarted(agentId: "rev", role: .reviewer)),
            (2, .verdict(round: 1, rejected)),
            (2, .agentFinished(agentId: "rev", exitCode: 0, duration: .seconds(1))),
            (2, .runFinished(.maxRoundsReached)),
        ])
        #expect(state.outcome == .maxRoundsReached)
        #expect(state.lastVerdict?.verdict.approved == false)
        #expect(state.lastVerdict?.verdict.issues.count == 1)
        #expect(state.elapsed(at: at(60)) == 2, "starts counting at runStarted when start() was not called")
    }

    @Test func followsACancelledRun() {
        var state = RunState()
        state.start(at: t0)
        state = fold([
            (0, .runStarted(runId: "r3", workflow: "review-loop")),
            (0, .roundStarted(round: 1, maxRounds: 5)),
            (0, .agentStarted(agentId: "exec", role: .executor)),
        ], into: state)
        state.requestCancel()
        #expect(state.isCancelling)
        #expect(state.isActive)

        state.apply(.runFinished(.cancelled), at: at(3))
        state.setDetail("Run was cancelled.")
        #expect(state.outcome == .cancelled)
        #expect(!state.isCancelling)
        #expect(state.activeAgent == nil)
        #expect(state.detail == "Run was cancelled.")
    }

    @Test func toneFollowsTheOutcome() {
        var state = RunState()
        #expect(state.tone == nil)
        state.start()
        #expect(state.tone == nil)
        state.apply(.runStarted(runId: "r", workflow: "w"))
        #expect(state.tone == nil)

        func finished(_ outcome: RunOutcome) -> RunState.Tone? {
            var s = state
            s.apply(.runFinished(outcome))
            return s.tone
        }
        #expect(finished(.approved) == .success)
        #expect(finished(.cancelled) == .neutral)
        for outcome in [RunOutcome.maxRoundsReached, .executorFailed, .reviewerFailed, .invalidVerdict] {
            #expect(finished(outcome) == .failure)
        }
        state.fail("boom")
        #expect(state.tone == .failure)
    }

    @Test func requestCancelIsIgnoredWhenNotActive() {
        var state = RunState()
        state.requestCancel()
        #expect(!state.isCancelling)
    }

    @Test func followsAFailedAgent() {
        var state = fold([
            (0, .runStarted(runId: "r4", workflow: "review-loop")),
            (0, .roundStarted(round: 1, maxRounds: 5)),
            (0, .agentStarted(agentId: "rev", role: .reviewer)),
            (1, .agentOutput(agentId: "rev", line: "Failed to authenticate")),
            (1, .agentFinished(agentId: "rev", exitCode: 1, duration: .seconds(1))),
            (1, .runFinished(.reviewerFailed)),
        ])
        state.setDetail("Reviewer 'rev' exited with code 1 in round 1: Failed to authenticate")
        #expect(state.outcome == .reviewerFailed)
        #expect(state.lastOutputLine == "Failed to authenticate", "last output stays visible after the end")
        #expect(state.detail?.hasSuffix("Failed to authenticate") == true)
    }

    @Test func startErrorBecomesFailed() {
        var state = RunState()
        state.start(at: t0)
        state.fail("Working tree is not clean.", at: at(1))
        #expect(state.phase == .failed("Working tree is not clean."))
        #expect(state.detail == "Working tree is not clean.")
        #expect(state.isFinished)
        #expect(state.outcome == nil)
        #expect(state.elapsed(at: at(9)) == 1)
    }

    @Test func failAfterFinishIsIgnored() {
        var state = fold([(0, .runStarted(runId: "r", workflow: "w")), (1, .runFinished(.approved))])
        state.fail("late error")
        #expect(state.outcome == .approved)
    }

    @Test func keepsOnlyTheLastNonBlankLinesOfTheActiveAgent() {
        var state = RunState(outputLimit: 3)
        state.apply(.agentStarted(agentId: "a", role: .executor))
        for line in ["1", "  ", "2", "3", "", "4  "] { state.apply(.agentOutput(agentId: "a", line: line)) }
        state.apply(.agentOutput(agentId: "other", line: "ignored"))
        #expect(state.recentOutput == ["2", "3", "4"])
    }

    @Test func startResetsAPreviousRun() {
        var state = fold([(0, .runStarted(runId: "old", workflow: "w")), (0, .roundStarted(round: 3, maxRounds: 5)), (1, .runFinished(.approved))])
        state.start(at: at(10))
        #expect(state == {
            var fresh = RunState()
            fresh.start(at: at(10))
            return fresh
        }())
    }

    @Test func foldsARealReviewLoop() async throws {
        let f = try ReviewLoopFixture()
        let events = try await f.run(f.config(), f.catalog(reviewerEnv: ["FAKE_APPROVE_AT": "2"]))
        var state = RunState()
        for event in events { state.apply(event) }
        #expect(state.outcome == .approved)
        #expect(state.round == 2 && state.maxRounds == 5)
        #expect(state.lastVerdict?.round == 2)
        #expect(state.runId == "20261007-120000-test")
    }
}
