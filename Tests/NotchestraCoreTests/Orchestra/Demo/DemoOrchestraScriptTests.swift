import Foundation
import Testing
@testable import NotchestraCore

@Suite struct DemoOrchestraScriptTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func lastsBetween30And45Seconds() {
        let beats = DemoOrchestraScript.beats()
        #expect(DemoOrchestraScript.duration >= 30)
        #expect(DemoOrchestraScript.duration <= 45)
        #expect(beats.first?.offset == 0)
        #expect(beats.map(\.offset) == beats.map(\.offset).sorted())
        #expect(DemoOrchestraScript.Moment.allCases.allSatisfy { $0.offset <= DemoOrchestraScript.duration })
        if case .finished(.approved, _)? = beats.last?.event {} else { Issue.record("The script does not end approved") }
    }

    @Test func noAgentCanRun() {
        // Not on any PATH and not a real CLI: a real start with this catalog fails before calling anything.
        for agent in DemoOrchestraScript.catalog.agents {
            #expect(agent.executable == DemoOrchestraScript.fakeExecutable)
        }
        let availability = AgentAvailability.check(DemoOrchestraScript.catalog, searchPath: "/usr/bin:/bin:/opt/homebrew/bin")
        #expect(availability.values.allSatisfy { !$0.isInstalled })
        #expect(availability.count == DemoOrchestraScript.catalog.agents.count)
    }

    @Test func thePlanIsValidAndEveryTaskIsReviewedByAnotherAgent() {
        let score = DemoOrchestraScript.score()
        #expect(score.problems.isEmpty)
        #expect(score.tasks.count == 4)
        #expect(Set(score.tasks.compactMap(\.executor)).count == 4)
        for task in score.tasks {
            #expect(task.executor != nil && task.reviewer != nil && task.executor != task.reviewer)
            #expect(DemoOrchestraScript.catalog.agents.contains { $0.id == task.executor })
            #expect(task.estimate?.costUSD != nil)
        }
        #expect(!DemoOrchestraScript.request.contains("\n"))
    }

    @Test func showsThePlanWaitingForApproval() {
        let (state, _) = DemoOrchestraScript.frame(at: DemoOrchestraScript.Moment.plan.offset, start: start)
        #expect(state.phase == .awaitingApproval)
        #expect(state.pendingPlanApproval != nil)
        #expect(state.request == DemoOrchestraScript.request)
        let (after, _) = DemoOrchestraScript.frame(at: DemoOrchestraScript.approvalOffset + 0.2, start: start)
        #expect(after.phase == .running)
        #expect(after.pendingPlanApproval == nil)
    }

    @Test func fourAgentsPlayAtOnce() {
        let offset = DemoOrchestraScript.Moment.playing.offset
        let (state, stage) = DemoOrchestraScript.frame(at: offset, start: start)
        let catalog = DemoOrchestraScript.catalog.agents.map(\.id)
        let layout = MusicianLayout(state: state, stage: stage, catalog: catalog, now: start.addingTimeInterval(offset))
        #expect(layout.musicians.count == 4)
        #expect(layout.musicians.filter { $0.pose == .playing }.count == 4)
        // Every agent prints lines: the instruments and the baton follow them.
        #expect(layout.musicians.allSatisfy { $0.rate > 0 })
        #expect(layout.totalRate > 0)
    }

    @Test func aReviewerCatchesAProblemAndTheExecutorFixesIt() {
        let offset = DemoOrchestraScript.Moment.caught.offset
        let (reviewing, log) = DemoOrchestraScript.frame(at: offset, start: start)
        #expect(reviewing.progress(of: "t1").activeRole == .reviewer)
        #expect(log.log(of: "t1").lastAction?.line.kind == .error)
        #expect(log.log(of: "t1").lastAction?.agentId == "claude-sonnet")

        let (state, stage) = DemoOrchestraScript.frame(at: 20.4, start: start)
        let t1 = state.progress(of: "t1")
        #expect(t1.lastVerdict?.approved == false)
        #expect(t1.caughtIssues == 1)
        #expect(stage.log(of: "t1").verdicts[1] == false)
        #expect(state.progress(of: "t4").status == .merged)

        let (end, _) = DemoOrchestraScript.frame(at: DemoOrchestraScript.duration, start: start)
        #expect(end.progress(of: "t1").status == .merged)
        #expect(end.progress(of: "t1").rejectedRounds == 1)
    }

    @Test func endsWithEveryTaskMergedTheTestsAndTheSummary() {
        let duration = DemoOrchestraScript.duration
        let (state, stage) = DemoOrchestraScript.frame(at: duration, start: start)
        #expect(state.outcome == .approved)
        #expect(state.orderedTasks.allSatisfy { state.progress(of: $0.id).status == .merged })
        #expect(state.lastTestResult?.status == .passed)
        #expect(state.finalVerdicts[0]?.approved == true)
        #expect(stage.lineCount > 40)

        let summary = OrchestraSummary.make(
            state: state, catalog: DemoOrchestraScript.catalog, profiles: .standard, now: start.addingTimeInterval(duration)
        )
        #expect(summary.merged == 4)
        #expect(summary.caughtByReviewers == 1)
        #expect(summary.real.measuredCalls > 0)
        #expect(summary.real.unmeasuredCalls == 0)
        #expect(summary.priciest?.agentId == DemoOrchestraScript.maestro)
        #expect(summary.priciest?.isMeaningful == true)
        // Elapsed time is the script's, frozen at the end.
        #expect(summary.durationSeconds > 30 && summary.durationSeconds < 45)
    }

    @Test func mergesWaitForTheApprovedVerdict() {
        var approvedTasks: Set<String> = []
        for beat in DemoOrchestraScript.beats() {
            switch beat.event {
            case .taskRun(let taskId, .verdict(_, let verdict)) where verdict.approved: approvedTasks.insert(taskId)
            case .taskMerged(let taskId, _): #expect(approvedTasks.contains(taskId), "\(taskId) merged before approval")
            default: break
            }
        }
        #expect(approvedTasks.count == 4)
    }
}

@Suite struct DemoPlaybackTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private let beats: [DemoOrchestraScript.Beat] = [0, 1, 2, 5, 8].map {
        DemoOrchestraScript.Beat(offset: $0, event: .paused)
    }

    @Test func handsOutEachBeatOnceWhenItIsDue() {
        var playback = DemoPlayback(beats: beats, start: start)
        #expect(playback.due(at: start).map(\.offset) == [0])
        #expect(playback.due(at: start.addingTimeInterval(0.5)).isEmpty)
        #expect(playback.due(at: start.addingTimeInterval(2.1)).map(\.offset) == [1, 2])
        #expect(!playback.isDone)
        #expect(playback.due(at: start.addingTimeInterval(9)).map(\.offset) == [5, 8])
        #expect(playback.isDone)
        #expect(playback.due(at: start.addingTimeInterval(20)).isEmpty)
    }

    @Test func pauseStopsTheClock() {
        var playback = DemoPlayback(beats: beats, start: start)
        _ = playback.due(at: start.addingTimeInterval(1))
        playback.pause(at: start.addingTimeInterval(1.5))
        #expect(playback.isPaused)
        #expect(playback.due(at: start.addingTimeInterval(30)).isEmpty)
        #expect(playback.elapsed(at: start.addingTimeInterval(30)) == 1.5)
        playback.resume(at: start.addingTimeInterval(10))
        // 8.5 s paused: the beat at 2 comes at 10.5.
        #expect(playback.due(at: start.addingTimeInterval(10.4)).isEmpty)
        #expect(playback.due(at: start.addingTimeInterval(10.6)).map(\.offset) == [2])
    }

    @Test func skipOnlyMovesForward() {
        var playback = DemoPlayback(beats: beats, start: start)
        playback.skip(to: 5, at: start.addingTimeInterval(1))
        #expect(playback.due(at: start.addingTimeInterval(1)).map(\.offset) == [0, 1, 2, 5])
        playback.skip(to: 2, at: start.addingTimeInterval(1))
        #expect(abs(playback.elapsed(at: start.addingTimeInterval(1)) - 5) < 0.0001)
    }
}
