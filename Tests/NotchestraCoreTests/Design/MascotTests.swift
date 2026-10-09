import Foundation
import Testing
@testable import NotchestraCore

@Suite struct MascotPoseTests {
    private func run(_ events: [RunEvent], start: Bool = false) -> RunState {
        var state = RunState()
        if start { state.start() }
        for event in events { state.apply(event) }
        return state
    }

    private let executing: [RunEvent] = [
        .runStarted(runId: "r", workflow: "review-loop"),
        .roundStarted(round: 1, maxRounds: 3),
        .agentStarted(agentId: "kiro", role: .executor),
    ]

    @Test func theNameLivesInOneConstant() {
        #expect(Mascot.name == "Maestro")
    }

    @Test func fivePosesWithTheTitlesOfTheMaster() {
        #expect(MascotPose.allCases.map(\.title) == ["Regendo", "Ouvindo", "Pedindo", "Bravo", "Desafinou"])
        #expect(MascotPose.allCases.filter(\.followsOutput) == [.conducting])
    }

    @Test func aRunConductsTheExecutorAndListensToTheReviewer() {
        #expect(MascotPose.of(run: run(executing)) == .conducting)
        #expect(MascotPose.of(run: run([], start: true)) == .conducting)
        let reviewing = executing + [
            .agentFinished(agentId: "kiro", exitCode: 0, duration: .seconds(1)),
            .agentStarted(agentId: "claude", role: .reviewer),
        ]
        #expect(MascotPose.of(run: run(reviewing)) == .listening)
    }

    @Test func theEndOfARunIsBravoOrOffKey() {
        #expect(MascotPose.of(run: run(executing + [.runFinished(.approved)])) == .bravo)
        for outcome: RunOutcome in [.maxRoundsReached, .executorFailed, .reviewerFailed, .invalidVerdict] {
            #expect(MascotPose.of(run: run(executing + [.runFinished(outcome)])) == .offKey)
        }
        var failed = run([], start: true)
        failed.fail("dirty repository")
        #expect(MascotPose.of(run: failed) == .offKey)
    }

    @Test func nothingOnScreenOrCancelledRestsListening() {
        #expect(MascotPose.of(run: RunState()) == .listening)
        #expect(MascotPose.of(run: run(executing + [.runFinished(.cancelled)])) == .listening)
    }

    // MARK: Orchestra

    private let score = Score(request: "r", tasks: [
        ScoreTask(id: "t1", title: "a", executor: "kiro", reviewer: "claude"),
        ScoreTask(id: "t2", title: "b", executor: "kiro", reviewer: "claude"),
    ])

    private func orchestra(_ events: [OrchestraEvent]) -> OrchestraState {
        var state = OrchestraState()
        state.apply(.started(orchestraId: "o", request: "r", directory: "/p"))
        for event in events { state.apply(event) }
        return state
    }

    private func task(_ id: String, role: AgentRole) -> [OrchestraEvent] {
        var events: [OrchestraEvent] = [
            .taskStarted(taskId: id, runId: "r-\(id)", executor: "kiro", reviewer: "claude", attempt: 1, purpose: .work),
            .taskRun(taskId: id, event: .roundStarted(round: 1, maxRounds: 3)),
            .taskRun(taskId: id, event: .agentStarted(agentId: "kiro", role: .executor)),
        ]
        if role == .reviewer {
            events += [
                .taskRun(taskId: id, event: .agentFinished(agentId: "kiro", exitCode: 0, duration: .seconds(1))),
                .taskRun(taskId: id, event: .agentStarted(agentId: "claude", role: .reviewer)),
            ]
        }
        return events
    }

    @Test func theMaestroConductsWhilePlanningAndWhileAnExecutorPlays() {
        #expect(MascotPose.of(orchestra: orchestra([.planningStarted(agentId: "kiro")])) == .conducting)
        let mixed = orchestra([.planApproved(score)] + task("t1", role: .executor) + task("t2", role: .reviewer))
        #expect(MascotPose.of(orchestra: mixed) == .conducting)
    }

    @Test func itListensWhenOnlyReviewersPlayOrWhenPaused() {
        let reviewing = orchestra([.planApproved(score)] + task("t1", role: .reviewer))
        #expect(MascotPose.of(orchestra: reviewing) == .listening)
        let paused = orchestra([.planApproved(score)] + task("t1", role: .executor) + [.paused])
        #expect(MascotPose.of(orchestra: paused) == .listening)
        #expect(MascotPose.of(orchestra: orchestra([.planApproved(score), .finalReviewStarted(agentId: "kiro", wave: 0)])) == .listening)
    }

    @Test func itAsksWhenADecisionWaits() {
        let plan = OrchestraApprovals.plan(orchestraId: "o", score: score)
        #expect(MascotPose.of(orchestra: orchestra([.planReady(score), .approvalRequested(plan)])) == .asking)
        let failed = OrchestraApprovals.taskFailed(orchestraId: "o", task: score.tasks[0], detail: "x", canRetry: true)
        let decision = orchestra([.planApproved(score)] + task("t2", role: .executor) + [.approvalRequested(failed)])
        #expect(MascotPose.of(orchestra: decision) == .asking)
    }

    @Test func theEndOfAnOrchestra() {
        #expect(MascotPose.of(orchestra: orchestra([.finished(.approved, detail: nil)])) == .bravo)
        #expect(MascotPose.of(orchestra: orchestra([.finished(.completed, detail: nil)])) == .bravo)
        for outcome: OrchestraOutcome in [.partial, .notApproved, .failed] {
            #expect(MascotPose.of(orchestra: orchestra([.finished(outcome, detail: nil)])) == .offKey)
        }
        for outcome: OrchestraOutcome in [.cancelled, .planCancelled] {
            #expect(MascotPose.of(orchestra: orchestra([.finished(outcome, detail: nil)])) == .listening)
        }
    }

    @Test func theIslandPicksTheRunOrTheOrchestraByMode() {
        let executor = run(executing)
        let reviewing = orchestra([.planApproved(score)] + task("t1", role: .reviewer))
        #expect(MascotPose.of(island: .compact, run: executor, orchestra: reviewing) == .conducting)
        #expect(MascotPose.of(island: .orchestraCompact, run: executor, orchestra: reviewing) == .listening)
        #expect(MascotPose.of(island: .orchestraExpanded, run: executor, orchestra: nil) == .listening)
        #expect(MascotPose.of(island: .orchestraApproval, run: executor, orchestra: reviewing) == .asking)
        #expect(MascotPose.of(island: .result, run: run(executing + [.runFinished(.approved)]), orchestra: nil) == .bravo)
        #expect(MascotPose.of(island: .limits, run: executor, orchestra: nil) == .listening)
        #expect(MascotPose.of(island: .hidden, run: executor, orchestra: nil) == .listening)
    }
}

@Suite struct BatonMotionTests {
    let start = Date(timeIntervalSince1970: 1000)

    @Test func stillBeforeAnyOutput() {
        let baton = BatonMotion()
        #expect(!baton.isMoving(at: start))
        #expect(baton.swing(pose: .conducting, at: start, reduceMotion: false) == 0)
    }

    @Test func eachLineIsABeatThatAlternatesTheSwing() {
        var baton = BatonMotion()
        baton.record(at: start)
        let first = baton.swing(pose: .conducting, at: start, reduceMotion: false)
        baton.record(at: start.addingTimeInterval(0.3))
        let second = baton.swing(pose: .conducting, at: start.addingTimeInterval(0.3), reduceMotion: false)
        #expect(abs(first) == BatonMotion.swing)
        #expect(second == -first)
        #expect(baton.beat == 2)
    }

    @Test func aBurstOfLinesIsOneBeat() {
        var baton = BatonMotion()
        for index in 0..<20 { baton.record(at: start.addingTimeInterval(Double(index) * 0.005)) }
        #expect(baton.beat == 1)
        #expect(baton.lineCount == 20)
        baton.record(at: start.addingTimeInterval(BatonMotion.minBeatInterval + 0.01))
        #expect(baton.beat == 2)
    }

    @Test func restsWhenTheAgentIsQuiet() {
        var baton = BatonMotion()
        baton.record(at: start)
        #expect(baton.isMoving(at: start.addingTimeInterval(1)))
        let later = start.addingTimeInterval(BatonMotion.restAfter)
        #expect(!baton.isMoving(at: later))
        #expect(baton.swing(pose: .conducting, at: later, reduceMotion: false) == 0)
    }

    @Test func onlyConductingFollowsTheOutputAndReduceMotionStopsIt() {
        var baton = BatonMotion()
        baton.record(at: start)
        for pose in MascotPose.allCases where pose != .conducting {
            #expect(baton.swing(pose: pose, at: start, reduceMotion: false) == 0)
        }
        #expect(baton.swing(pose: .conducting, at: start, reduceMotion: true) == 0)
    }

    @Test func aGrowingCounterBeatsAndANewOneStartsOver() {
        var baton = BatonMotion()
        baton.update(lineCount: 0, at: start)
        #expect(baton.beat == 0)
        baton.update(lineCount: 5, at: start)
        #expect(baton.beat == 1)
        baton.update(lineCount: 5, at: start.addingTimeInterval(1))
        #expect(baton.beat == 1)
        baton.update(lineCount: 2, at: start.addingTimeInterval(2))
        #expect(baton.beat == 1)
        #expect(baton.lineCount == 2)
        baton.update(lineCount: 3, at: start.addingTimeInterval(3))
        #expect(baton.beat == 2)
    }

    @Test func startingFromACounterDoesNotBeat() {
        var baton = BatonMotion(lineCount: 40)
        #expect(baton.beat == 0)
        #expect(!baton.isMoving(at: start))
        baton.update(lineCount: 41, at: start)
        #expect(baton.beat == 1)
    }

    @Test func theStageCountsTheLinesOfTasksAndMaestro() {
        var stage = OrchestraStage()
        stage.apply(.started(orchestraId: "o", request: "r", directory: "/p"))
        stage.apply(.maestroOutput(line: "Lendo", stream: .stdout))
        stage.apply(.taskRun(taskId: "t1", event: .agentOutput(agentId: "kiro", line: "a")))
        stage.apply(.taskRun(taskId: "t1", event: .agentOutput(agentId: "kiro", line: "b")))
        #expect(stage.lineCount == 3)
        stage.apply(.started(orchestraId: "o2", request: "r", directory: "/p"))
        #expect(stage.lineCount == 0)
    }
}
