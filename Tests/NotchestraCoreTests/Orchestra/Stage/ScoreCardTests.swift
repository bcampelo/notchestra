import Foundation
import Testing
@testable import NotchestraCore

@Suite struct ScoreCardTests {
    let task = ScoreTask(id: "t3", title: "Telas", executor: "kiro", reviewer: "claude")

    private func progress(_ status: OrchestraState.TaskStatus, round: Int = 1, maxRounds: Int = 3,
                          active: String? = nil, role: AgentRole? = nil) -> OrchestraState.TaskProgress {
        var progress = OrchestraState.TaskProgress()
        progress.status = status
        progress.round = round
        progress.maxRounds = maxRounds
        progress.activeAgent = active
        progress.activeRole = role
        return progress
    }

    @Test func theExecutorLightsTheBorderWhileItWorks() {
        let card = ScoreCard(task: task, progress: progress(.running, active: "kiro", role: .executor))
        #expect(card.tone == .working)
        #expect(card.workingAgent == "kiro")
        #expect(card.executorLit && !card.reviewerLit)
        #expect(card.pips == [.current, .upcoming, .upcoming])
    }

    @Test func theReviewerLightsTheBorderWhileItReviews() {
        let card = ScoreCard(task: task, progress: progress(.running, round: 2, active: "claude", role: .reviewer),
                             verdicts: [1: false])
        #expect(card.tone == .reviewing)
        #expect(card.workingAgent == "claude")
        #expect(!card.executorLit && card.reviewerLit)
        #expect(card.pips == [.rejected, .current, .upcoming])
    }

    @Test func betweenAgentsTheExecutorStillHoldsTheTask() {
        let card = ScoreCard(task: task, progress: progress(.running))
        #expect(card.tone == .working)
        #expect(card.workingAgent == "kiro")
    }

    @Test func theRoutedAgentsFillTheGapsOfTheProgress() {
        var running = progress(.running)
        running.executor = "gemini"
        let card = ScoreCard(task: task, progress: running)
        #expect(card.executor == "gemini")
        #expect(card.reviewer == "claude")
        #expect(card.workingAgent == "gemini")
    }

    @Test func nobodyWorksOnStoppedTasks() {
        for status: OrchestraState.TaskStatus in [.pending, .merged, .waitingDecision, .skipped, .cancelled] {
            let card = ScoreCard(task: task, progress: progress(status))
            #expect(card.workingAgent == nil)
            #expect(!card.executorLit && !card.reviewerLit)
        }
    }

    @Test func tonesOfTheOtherStates() {
        #expect(ScoreCard(task: task, progress: progress(.pending, round: 0)).tone == .waiting)
        #expect(ScoreCard(task: task, progress: progress(.waitingDecision)).tone == .decision)
        #expect(ScoreCard(task: task, progress: progress(.merged)).tone == .merged)
        #expect(ScoreCard(task: task, progress: progress(.skipped)).tone == .stopped)
        #expect(ScoreCard(task: task, progress: progress(.cancelled)).tone == .stopped)
        var cancelled = progress(.cancelled)
        cancelled.detail = "O executor saiu com erro."
        #expect(ScoreCard(task: task, progress: cancelled).tone == .failed)
        var failed = progress(.running)
        failed.lastOutcome = .executorFailed
        #expect(ScoreCard(task: task, progress: failed).tone == .failed)
    }

    @Test func aMergedCardShowsTheLastRoundApproved() {
        let card = ScoreCard(task: task, progress: progress(.merged, round: 2), verdicts: [1: false])
        #expect(card.pips == [.rejected, .approved, .upcoming])
    }

    @Test func noPipsBeforeTheFirstRun() {
        #expect(ScoreCard(task: task, progress: progress(.pending, round: 0, maxRounds: 0)).pips.isEmpty)
    }
}
