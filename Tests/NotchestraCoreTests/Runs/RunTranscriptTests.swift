import Foundation
import Testing
@testable import NotchestraCore

@Suite struct RunTranscriptTests {
    private func transcript(_ events: [RunEvent]) -> RunTranscript {
        var transcript = RunTranscript()
        for event in events { transcript.apply(event) }
        return transcript
    }

    private let twoRounds: [RunEvent] = [
        .runStarted(runId: "r", workflow: "review-loop"),
        .roundStarted(round: 1, maxRounds: 3),
        .agentStarted(agentId: "kiro", role: .executor),
        .agentOutput(agentId: "kiro", line: "editing"),
        .agentOutput(agentId: "kiro", line: "warning: slow", stream: .stderr),
        .agentFinished(agentId: "kiro", exitCode: 0, duration: .seconds(2)),
        .agentStarted(agentId: "claude", role: .reviewer),
        .agentOutput(agentId: "claude", line: "no verdict"),
        .agentFinished(agentId: "claude", exitCode: 0, duration: .seconds(1)),
        .agentStarted(agentId: "claude", role: .reviewer),
        .agentOutput(agentId: "claude", line: "verdict now"),
        .agentFinished(agentId: "claude", exitCode: 0, duration: .seconds(1)),
        .roundStarted(round: 2, maxRounds: 3),
        .agentStarted(agentId: "kiro", role: .executor),
        .agentOutput(agentId: "kiro", line: "fixing"),
    ]

    @Test func keepsEveryLineWithItsStreamPerSegment() {
        let t = transcript(twoRounds)
        #expect(t.segments.map(\.round) == [1, 1, 1, 2])
        #expect(t.segments.map(\.role) == [.executor, .reviewer, .reviewer, .executor])
        #expect(t.segments[0].lines == [
            .init(stream: .stdout, text: "editing"),
            .init(stream: .stderr, text: "warning: slow"),
        ])
        #expect(t.segments[0].exitCode == 0)
        #expect(t.segments[0].duration == .seconds(2))
        #expect(t.lineCount == 5)
    }

    @Test func reviewerRetryIsASecondAttempt() {
        let t = transcript(twoRounds)
        #expect(t.segments.map(\.attempt) == [1, 1, 2, 1])
        #expect(RunStore.promptFile(role: t.segments[1].role, attempt: t.segments[1].attempt) == "reviewer-prompt.md")
        #expect(RunStore.promptFile(role: t.segments[2].role, attempt: t.segments[2].attempt) == "reviewer-retry-prompt.md")
    }

    @Test func filtersByRoundAndAgent() {
        let t = transcript(twoRounds)
        #expect(t.lines(round: 1, agentId: "claude").map(\.text) == ["no verdict", "verdict now"])
        #expect(t.lines(agentId: "kiro").map(\.text) == ["editing", "warning: slow", "fixing"])
        #expect(t.lines(round: 2).map(\.text) == ["fixing"])
        #expect(t.segments(round: 2).count == 1)
        #expect(t.segments(round: nil).count == 4)
    }

    @Test func doesNotLimitLines() {
        var events: [RunEvent] = [.roundStarted(round: 1, maxRounds: 1), .agentStarted(agentId: "a", role: .executor)]
        events += (1...5000).map { .agentOutput(agentId: "a", line: "line \($0)") }
        let t = transcript(events)
        #expect(t.segments[0].lines.count == 5000)
        #expect(t.segments[0].lines.last?.text == "line 5000")
    }

    @Test func sameAgentAsExecutorAndReviewer() {
        let t = transcript([
            .roundStarted(round: 1, maxRounds: 1),
            .agentStarted(agentId: "kiro", role: .executor),
            .agentOutput(agentId: "kiro", line: "a"),
            .agentFinished(agentId: "kiro", exitCode: 0, duration: .seconds(1)),
            .agentStarted(agentId: "kiro", role: .reviewer),
            .agentOutput(agentId: "kiro", line: "b"),
        ])
        #expect(t.segments.map { $0.lines.map(\.text) } == [["a"], ["b"]])
    }

    @Test func endOfRunStopsRunningSegments() {
        var t = transcript(twoRounds)
        #expect(t.segments.last?.isRunning == true)
        t.apply(.runFinished(.cancelled))
        #expect(t.segments.allSatisfy { !$0.isRunning })
        // Output after the agent stopped has nowhere to go.
        t.apply(.agentOutput(agentId: "kiro", line: "late"))
        #expect(t.lineCount == 5)
    }
}
