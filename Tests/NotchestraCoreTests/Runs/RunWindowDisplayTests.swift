import Foundation
import Testing
@testable import NotchestraCore

@Suite struct RunWindowDisplayTests {
    // MARK: RunListFilter

    @Test func filterChipsKeepTheirStatuses() {
        let statuses: [RunHistory.Status] = [
            .running, .interrupted, .failed, .finished(.approved), .finished(.maxRoundsReached),
            .finished(.executorFailed), .finished(.reviewerFailed), .finished(.invalidVerdict), .finished(.cancelled),
        ]
        #expect(RunListFilter.all.apply(statuses) { $0 } == statuses)
        #expect(RunListFilter.running.apply(statuses) { $0 } == [.running])
        #expect(RunListFilter.approved.apply(statuses) { $0 } == [.finished(.approved)])
        #expect(RunListFilter.failed.apply(statuses) { $0 } == [
            .failed, .finished(.maxRoundsReached), .finished(.executorFailed), .finished(.reviewerFailed), .finished(.invalidVerdict),
        ])
    }

    // MARK: RoundPip.run

    @Test func listPipsRejectEveryRoundBeforeTheLast() {
        #expect(RoundPip.run(status: .running, rounds: 2, maxRounds: 3) == [.rejected, .current, .upcoming])
        #expect(RoundPip.run(status: .finished(.approved), rounds: 1, maxRounds: 3) == [.approved, .upcoming, .upcoming])
        #expect(RoundPip.run(status: .finished(.maxRoundsReached), rounds: 3, maxRounds: 3) == [.rejected, .rejected, .rejected])
        #expect(RoundPip.run(status: .finished(.cancelled), rounds: 1, maxRounds: 3) == [.stopped, .upcoming, .upcoming])
        #expect(RoundPip.run(status: .interrupted, rounds: 2, maxRounds: 2) == [.rejected, .stopped])
        #expect(RoundPip.run(status: .finished(.executorFailed), rounds: 1, maxRounds: 2) == [.rejected, .upcoming])
        #expect(RoundPip.run(status: .failed, rounds: 0, maxRounds: 2) == [.upcoming, .upcoming])
        #expect(RoundPip.run(status: .running, rounds: 0, maxRounds: 0).isEmpty)
    }

    // MARK: RoundTimeline

    private let rejected = Verdict(approved: false, summary: "No", issues: [])
    private let approved = Verdict(approved: true, summary: "Ok", issues: [])

    private func detail(_ events: [RunEvent], start: Date = Date(timeIntervalSince1970: 0), step: TimeInterval = 1) -> RunDetail {
        var detail = RunDetail(record: RunRecord(
            runId: "r", workflow: "review-loop",
            config: ReviewLoopConfig(executor: "kiro", reviewer: "claude", maxRounds: 3, workingDirectory: "/p/site", task: "t"),
            startedAt: start
        ))
        for (index, event) in events.enumerated() { detail.apply(event, at: start.addingTimeInterval(Double(index) * step)) }
        return detail
    }

    private var reviewingRoundTwo: [RunEvent] {
        [
            .runStarted(runId: "r", workflow: "review-loop"),
            .roundStarted(round: 1, maxRounds: 3),
            .agentStarted(agentId: "kiro", role: .executor),
            .agentFinished(agentId: "kiro", exitCode: 0, duration: .seconds(161)),
            .agentStarted(agentId: "claude", role: .reviewer),
            .agentFinished(agentId: "claude", exitCode: 0, duration: .seconds(40)),
            .verdict(round: 1, rejected),
            .roundStarted(round: 2, maxRounds: 3),
            .agentStarted(agentId: "kiro", role: .executor),
            .agentFinished(agentId: "kiro", exitCode: 0, duration: .seconds(90)),
            .agentStarted(agentId: "claude", role: .reviewer),
        ]
    }

    @Test func timelineHasTwoSegmentsPerRoundUpToTheLimit() {
        let d = detail(reviewingRoundTwo)
        let timeline = RoundTimeline(progress: d.rounds, maxRounds: 3, isActive: d.state.isActive)
        #expect(timeline.rounds.map(\.number) == [1, 2, 3])
        #expect(timeline.rounds[0].executor == .channel(glows: false))
        #expect(timeline.rounds[0].reviewer == .rejected)
        #expect(timeline.rounds[1].executor == .channel(glows: false))
        #expect(timeline.rounds[1].reviewer == .channel(glows: true))
        #expect(timeline.rounds[1].isCurrent)
        #expect(!timeline.rounds[0].isCurrent)
        #expect(timeline.rounds[2].executor == .empty && timeline.rounds[2].reviewer == .empty)
        #expect(!timeline.rounds[2].isPlayed && timeline.rounds[1].isPlayed)
    }

    @Test func timelineOfAFinishedRunHasNoCurrentRound() {
        var events = reviewingRoundTwo
        events += [.agentFinished(agentId: "claude", exitCode: 0, duration: .seconds(5)), .verdict(round: 2, approved), .runFinished(.approved)]
        let d = detail(events)
        let timeline = RoundTimeline(progress: d.rounds, maxRounds: 3, isActive: d.state.isActive)
        #expect(timeline.rounds.allSatisfy { !$0.isCurrent })
        #expect(timeline.rounds[1].reviewer == .approved)
    }

    @Test func timelineMarksFailuresAndCancellations() {
        let failed = detail(Array(reviewingRoundTwo.prefix(3)) + [.runFinished(.executorFailed)])
        #expect(RoundTimeline(progress: failed.rounds, maxRounds: 2, isActive: false).rounds[0].executor == .failed)
        let cancelled = detail(reviewingRoundTwo + [.runFinished(.cancelled)])
        #expect(RoundTimeline(progress: cancelled.rounds, maxRounds: 3, isActive: false).rounds[1].reviewer == .stopped)
        // More rounds than the limit (an older run): every round is shown.
        #expect(RoundTimeline(progress: cancelled.rounds, maxRounds: 1, isActive: false).rounds.count == 2)
    }

    // MARK: RunAgentCard

    @Test func cardsSayWhoPlaysAndHowTheOtherEnded() {
        let start = Date(timeIntervalSince1970: 1000)
        var d = detail(reviewingRoundTwo, start: start)
        let reviewStart = start.addingTimeInterval(10)
        d.apply(.agentOutput(agentId: "claude", line: "Lendo a diferença", stream: .stdout, kind: .text), at: reviewStart.addingTimeInterval(1))
        d.apply(.agentOutput(agentId: "claude", line: "$ swift test", stream: .stdout, kind: .command), at: reviewStart.addingTimeInterval(1.5))
        d.apply(.agentOutput(agentId: "claude", line: "   ", stream: .stdout, kind: .text), at: reviewStart.addingTimeInterval(1.6))
        let now = reviewStart.addingTimeInterval(2)

        let reviewer = RunAgentCard.make(.reviewer, detail: d, now: now)
        #expect(reviewer.agentId == "claude")
        #expect(reviewer.state == .playing(round: 2))
        #expect(reviewer.isPlaying)
        #expect(reviewer.lastAction == "$ swift test")
        #expect(reviewer.elapsed == 2)
        #expect(reviewer.lineCount == 3)
        #expect(reviewer.linesPerSecond == 1.5)

        let executor = RunAgentCard.make(.executor, detail: d, now: now)
        #expect(executor.state == .finished(round: 2))
        #expect(executor.elapsed == 90)
        #expect(executor.lastAction == nil)
        #expect(executor.linesPerSecond == 0)

        // Round 1 only: the reviewer rejected.
        #expect(RunAgentCard.make(.reviewer, detail: d, round: 1, now: now).state == .rejected(round: 1))
        // Round 3 has not been played: both wait, with the agents of the config.
        let waiting = RunAgentCard.make(.executor, detail: d, round: 3, now: now)
        #expect(waiting.state == .waiting && waiting.agentId == "kiro" && waiting.elapsed == nil)
    }

    @Test func cardsOfAnEndedRun() {
        let failed = detail(Array(reviewingRoundTwo.prefix(3)) + [.runFinished(.executorFailed)])
        #expect(RunAgentCard.make(.executor, detail: failed).state == .failed(round: 1))
        #expect(RunAgentCard.make(.reviewer, detail: failed).state == .waiting)
        let cancelled = detail(reviewingRoundTwo + [.runFinished(.cancelled)])
        #expect(RunAgentCard.make(.reviewer, detail: cancelled).state == .cancelled(round: 2))
        #expect(!RunAgentCard.make(.reviewer, detail: cancelled).isPlaying)
    }

    // MARK: RunLocation

    @Test func orchestraTasksPointToTheProjectAndTheTaskBranch() {
        let task = RunRecord(
            runId: "t", workflow: "review-loop",
            config: ReviewLoopConfig(
                executor: "kiro", reviewer: "claude", workingDirectory: "/support/worktrees/o1/t2", task: "t",
                branch: "notchestra/orq-o1-t2"
            ),
            startedAt: Date(), baseCommit: "4f2a91c0ffee",
            orchestra: RunOrigin(orchestraId: "o1", taskId: "t2", projectPath: "/Users/b/loja")
        )
        let location = RunLocation(record: task)
        #expect(location.folder == "/Users/b/loja")
        #expect(location.projectName == "loja")
        #expect(location.branch == "notchestra/orq-o1-t2")
        #expect(location.branchLine == "4f2a91c → notchestra/orq-o1-t2")
        #expect(location.taskLabel == "T2")

        let single = RunRecord(
            runId: "s", workflow: "review-loop",
            config: ReviewLoopConfig(executor: "kiro", reviewer: "claude", workingDirectory: "/p/site", task: "t"),
            startedAt: Date(), branch: "notchestra/s"
        )
        let plain = RunLocation(record: single)
        #expect(plain.folder == "/p/site" && plain.taskLabel == nil)
        #expect(plain.branchLine == "notchestra/s")
        let early = RunRecord(runId: "e", workflow: "review-loop", config: single.config, startedAt: Date())
        #expect(RunLocation(record: early).branchLine == nil)
    }

    // MARK: ChangeBar

    @Test func changeBarIsProportionalAndShowsBothSides() {
        #expect(ChangeBar.blocks(additions: 34, deletions: 4) == [.added, .added, .added, .removed])
        #expect(ChangeBar.blocks(additions: 54, deletions: 0) == [.added, .added, .added, .added])
        #expect(ChangeBar.blocks(additions: 0, deletions: 30) == [.removed, .removed, .removed, .removed])
        #expect(ChangeBar.blocks(additions: 1, deletions: 1) == [.added, .removed, .empty, .empty])
        #expect(ChangeBar.blocks(additions: 3, deletions: 0) == [.added, .empty, .empty, .empty])
        #expect(ChangeBar.blocks(additions: 0, deletions: 0) == [.empty, .empty, .empty, .empty])
    }
}
