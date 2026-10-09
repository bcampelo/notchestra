import Foundation
import Testing
@testable import NotchestraCore

@Suite struct LineRingTests {
    @Test func keepsTheLastElementsInOrder() {
        var ring = LineRing<Int>(capacity: 3)
        #expect(ring.isEmpty)
        #expect(ring.last == nil)
        for value in 1...2 { ring.append(value) }
        #expect(ring.elements == [1, 2])
        for value in 3...7 { ring.append(value) }
        #expect(ring.elements == [5, 6, 7])
        #expect(ring.count == 3)
        #expect(ring.last == 7)
        #expect(ring.appended == 7)
        ring.removeAll()
        #expect(ring.elements.isEmpty)
        ring.append(9)
        #expect(ring.elements == [9])
    }

    @Test func neverGrowsPastItsCapacity() {
        var ring = LineRing<Int>(capacity: OrchestraStage.lineCapacity)
        for value in 0..<10_000 { ring.append(value) }
        #expect(ring.count == OrchestraStage.lineCapacity)
        #expect(ring.elements == Array((10_000 - OrchestraStage.lineCapacity)..<10_000))
    }

    @Test func equalWhenTheSameElementsWereAppended() {
        var a = LineRing<Int>(capacity: 2), b = LineRing<Int>(capacity: 2)
        for value in [1, 2, 3] { a.append(value) }
        for value in [1, 2, 3] { b.append(value) }
        #expect(a == b)
        b.append(4)
        #expect(a != b)
    }
}

@Suite struct LineRateTests {
    let start = Date(timeIntervalSince1970: 1000)

    @Test func countsTheLinesOfTheLastWindow() {
        var rate = LineRate()
        #expect(rate.rate(at: start) == 0)
        // 22 lines over 2 s: 11 lines per second.
        for index in 0..<22 { rate.record(at: start.addingTimeInterval(Double(index) * 0.09)) }
        let now = start.addingTimeInterval(1.9)
        #expect(rate.rate(at: now) == 11)
        #expect(rate.displayRate(at: now) == 11)
    }

    @Test func fallsToZeroWhenTheAgentIsQuiet() {
        var rate = LineRate()
        for index in 0..<10 { rate.record(at: start.addingTimeInterval(Double(index) * 0.1)) }
        #expect(rate.rate(at: start.addingTimeInterval(1)) == 5)
        // Half of the lines left the window.
        #expect(rate.rate(at: start.addingTimeInterval(2.45)) == 2.5)
        #expect(rate.rate(at: start.addingTimeInterval(3)) == 0)
    }

    @Test func aBurstKeepsTheBufferBounded() {
        var rate = LineRate()
        for index in 0..<5000 { rate.record(at: start.addingTimeInterval(Double(index) * 0.0001)) }
        #expect(rate.rate(at: start.addingTimeInterval(0.5)) == Double(LineRate.limit) / LineRate.window)
    }

    @Test func meterLightsOneSegmentPerThreeLinesPerSecond() {
        #expect(LineRate.meter(rate: 0) == .init(lit: 0, partial: false, segments: 5))
        #expect(LineRate.meter(rate: 1) == .init(lit: 0, partial: true, segments: 5))
        #expect(LineRate.meter(rate: 3) == .init(lit: 1, partial: false, segments: 5))
        #expect(LineRate.meter(rate: 11) == .init(lit: 3, partial: true, segments: 5))
        #expect(LineRate.meter(rate: 200) == .init(lit: 5, partial: false, segments: 5))
    }
}

@Suite struct UpdateThrottleTests {
    let start = Date(timeIntervalSince1970: 1000)

    @Test func firstChangePublishesAtOnceAndTheNextOnesWait() {
        var throttle = UpdateThrottle()
        #expect(throttle.request(at: start) == .publishNow)
        throttle.published(at: start)
        guard case .publish(let delay) = throttle.request(at: start.addingTimeInterval(0.03)) else {
            Issue.record("expected a scheduled update")
            return
        }
        #expect(abs(delay - 0.07) < 0.0001)
        #expect(throttle.request(at: start.addingTimeInterval(0.05)) == .alreadyScheduled)
        throttle.published(at: start.addingTimeInterval(0.1))
        #expect(throttle.request(at: start.addingTimeInterval(0.25)) == .publishNow)
    }

    /// 1000 lines in one second, with the scheduled updates delivered on time: at most 10 updates,
    /// and the last change is always published.
    @Test func neverPublishesMoreThanTenTimesPerSecond() {
        var throttle = UpdateThrottle()
        var publications: [Date] = []
        var scheduled: Date?
        for index in 0..<1000 {
            let now = start.addingTimeInterval(Double(index) / 1000)
            if let due = scheduled, due <= now {
                throttle.published(at: due)
                publications.append(due)
                scheduled = nil
            }
            switch throttle.request(at: now) {
            case .publishNow:
                throttle.published(at: now)
                publications.append(now)
            case .publish(let delay):
                scheduled = now.addingTimeInterval(delay)
            case .alreadyScheduled:
                break
            }
        }
        if let due = scheduled { publications.append(due) }
        let firstSecond = publications.filter { $0 < start.addingTimeInterval(1) }
        #expect(firstSecond.count <= UpdateThrottle.maxPerSecond)
        #expect(publications.count >= UpdateThrottle.maxPerSecond)
        #expect(publications.last! >= start.addingTimeInterval(0.999))
        for (a, b) in zip(publications, publications.dropFirst()) {
            #expect(b.timeIntervalSince(a) >= 0.1 - 0.0001)
        }
    }
}

@Suite struct OrchestraStageTests {
    let start = Date(timeIntervalSince1970: 1000)

    private func line(_ agent: String, _ text: String, _ kind: AgentDisplayLine.Kind = .text) -> OrchestraEvent {
        .taskRun(taskId: "t1", event: .agentOutput(agentId: agent, line: text, kind: kind))
    }

    private func started(_ stage: inout OrchestraStage) {
        stage.apply(.taskStarted(taskId: "t1", runId: "r1", executor: "kiro", reviewer: "claude", attempt: 1, purpose: .work), at: start)
        stage.apply(.taskRun(taskId: "t1", event: .roundStarted(round: 1, maxRounds: 3)), at: start)
        stage.apply(.taskRun(taskId: "t1", event: .agentStarted(agentId: "kiro", role: .executor)), at: start)
    }

    @Test func splitsTheLinesOfTheExecutorAndOfTheReviewer() {
        var stage = OrchestraStage()
        started(&stage)
        stage.apply(line("kiro", "Lendo o projeto"), at: start)
        stage.apply(line("kiro", "   "), at: start)
        stage.apply(line("kiro", "✎ Edit src/a.ts", .tool), at: start)
        stage.apply(.taskRun(taskId: "t1", event: .agentFinished(agentId: "kiro", exitCode: 0, duration: .seconds(1))), at: start)
        stage.apply(.taskRun(taskId: "t1", event: .agentStarted(agentId: "claude", role: .reviewer)), at: start)
        stage.apply(line("claude", "$ git diff", .command), at: start)
        let log = stage.log(of: "t1")
        #expect(log.executor.elements.map(\.text) == ["Lendo o projeto", "✎ Edit src/a.ts"])
        #expect(log.reviewer.elements == [AgentDisplayLine(.command, "$ git diff")])
        #expect(log.activeRole == .reviewer)
        #expect(log.touchedFiles == ["src/a.ts"])
        #expect(log.fileCount == 1)
    }

    @Test func keepsOnlyTheLastLinesOfEachAgent() {
        var stage = OrchestraStage()
        started(&stage)
        for index in 0..<100 { stage.apply(line("kiro", "linha \(index)"), at: start) }
        let lines = stage.log(of: "t1").executor.elements
        #expect(lines.count == OrchestraStage.lineCapacity)
        #expect(lines.last?.text == "linha 99")
    }

    @Test func aNewReviewAndANewRunStartEmpty() {
        var stage = OrchestraStage()
        started(&stage)
        stage.apply(.taskRun(taskId: "t1", event: .agentStarted(agentId: "claude", role: .reviewer)), at: start)
        stage.apply(line("claude", "Revisando a rodada 1"), at: start)
        stage.apply(.taskRun(taskId: "t1", event: .agentStarted(agentId: "kiro", role: .executor)), at: start)
        stage.apply(line("kiro", "Corrigindo"), at: start)
        stage.apply(.taskRun(taskId: "t1", event: .agentStarted(agentId: "claude", role: .reviewer)), at: start)
        #expect(stage.log(of: "t1").reviewer.isEmpty)
        #expect(stage.log(of: "t1").executor.count == 1)
        stage.apply(.taskStarted(taskId: "t1", runId: "r2", executor: "codex", reviewer: "claude", attempt: 2, purpose: .work), at: start)
        #expect(stage.log(of: "t1") == OrchestraStage.TaskLog(startedAt: start))
    }

    @Test func lastActionPrefersToolsAndCommandsOverText() {
        var stage = OrchestraStage()
        started(&stage)
        stage.apply(line("kiro", "Vou começar"), at: start)
        #expect(stage.log(of: "t1").lastAction?.line.text == "Vou começar")
        stage.apply(line("kiro", "$ swift test", .command), at: start)
        stage.apply(line("kiro", "Os testes passaram"), at: start)
        #expect(stage.log(of: "t1").lastAction == .init(agentId: "kiro", role: .executor, line: AgentDisplayLine(.command, "$ swift test")))
        stage.apply(line("kiro", "✗ Exit code 1", .error), at: start)
        #expect(stage.log(of: "t1").lastAction?.line.kind == .error)
        // A new agent starts without an action.
        stage.apply(.taskRun(taskId: "t1", event: .agentStarted(agentId: "claude", role: .reviewer)), at: start)
        #expect(stage.log(of: "t1").lastAction == nil)
    }

    @Test func actionLineForTheIsland() {
        var stage = OrchestraStage()
        var state = OrchestraState()
        let events: [OrchestraEvent] = [
            .planApproved(Score(request: "r", tasks: [ScoreTask(id: "t1", title: "A", executor: "kiro", reviewer: "claude")])),
            .taskStarted(taskId: "t1", runId: "r1", executor: "kiro", reviewer: "claude", attempt: 1, purpose: .work),
            .taskRun(taskId: "t1", event: .agentStarted(agentId: "claude", role: .reviewer)),
            line("claude", "$ swift test", .command),
        ]
        for event in events {
            state.apply(event, at: start)
            stage.apply(event, at: start)
        }
        let names = ["claude": "Claude"]
        #expect(stage.actionLine(for: "t1", state: state, agentName: { names[$0] ?? $0 }) == "Claude T1 · $ swift test")
        state.apply(.taskRun(taskId: "t1", event: .agentFinished(agentId: "claude", exitCode: 0, duration: .seconds(1))))
        #expect(stage.actionLine(for: "t1", state: state, agentName: { $0 }) == nil)
    }

    @Test func ratesVerdictsMergesAndChanges() {
        var stage = OrchestraStage()
        started(&stage)
        for index in 0..<6 { stage.apply(line("kiro", "l\(index)"), at: start.addingTimeInterval(Double(index) * 0.1)) }
        #expect(stage.log(of: "t1").rate.rate(at: start.addingTimeInterval(1)) == 3)
        stage.apply(.taskRun(taskId: "t1", event: .verdict(round: 1, Verdict(approved: false, summary: "x", issues: []))), at: start)
        stage.apply(.taskRun(taskId: "t1", event: .verdict(round: 2, Verdict(approved: true, summary: "ok", issues: []))), at: start)
        #expect(stage.log(of: "t1").verdicts == [1: false, 2: true])
        stage.setChanges([
            ChangedFile(path: "a", status: .added, additions: 40, deletions: 0),
            ChangedFile(path: "b", status: .modified, additions: 2, deletions: 6),
            ChangedFile(path: "c.png", status: .added, additions: nil, deletions: nil),
        ], of: "t1")
        #expect(stage.log(of: "t1").changes == .init(additions: 42, deletions: 6, files: 3))
        #expect(stage.log(of: "t1").fileCount == 3)
        stage.apply(.taskMerged(taskId: "t1", commit: "abc"), at: start.addingTimeInterval(9))
        #expect(stage.log(of: "t1").mergedAt == start.addingTimeInterval(9))
        #expect(stage.log(of: "t1").activeAgent == nil)
    }

    @Test func editedPathOnlyForEdits() {
        #expect(OrchestraStage.editedPath(AgentDisplayLine(.tool, "✎ Write src/api/auth/login.ts")) == "src/api/auth/login.ts")
        #expect(OrchestraStage.editedPath(AgentDisplayLine(.tool, "✎ Edit My Folder/a b.txt")) == "My Folder/a b.txt")
        #expect(OrchestraStage.editedPath(AgentDisplayLine(.tool, "• Read src/a.ts")) == nil)
        #expect(OrchestraStage.editedPath(AgentDisplayLine(.tool, "✎ Edit")) == nil)
        #expect(OrchestraStage.editedPath(AgentDisplayLine(.text, "✎ Edit src/a.ts")) == nil)
    }
}

@Suite struct StageLayoutTests {
    let start = Date(timeIntervalSince1970: 1000)

    private func task(_ id: String, deps: [String] = []) -> ScoreTask {
        ScoreTask(id: id, title: id, dependsOn: deps, executor: "kiro", reviewer: "claude")
    }

    private func run(_ id: String, reviewing: Bool = false) -> [OrchestraEvent] {
        var events: [OrchestraEvent] = [
            .taskStarted(taskId: id, runId: "r-\(id)", executor: "kiro", reviewer: "claude", attempt: 1, purpose: .work),
            .taskRun(taskId: id, event: .roundStarted(round: 1, maxRounds: 3)),
            .taskRun(taskId: id, event: .agentStarted(agentId: "kiro", role: .executor)),
        ]
        if reviewing { events.append(.taskRun(taskId: id, event: .agentStarted(agentId: "claude", role: .reviewer))) }
        return events
    }

    private func merge(_ id: String) -> [OrchestraEvent] {
        run(id) + [
            .taskRun(taskId: id, event: .verdict(round: 1, Verdict(approved: true, summary: "ok", issues: []))),
            .taskFinished(taskId: id, runId: "r-\(id)", outcome: .approved, detail: nil),
            .taskMerged(taskId: id, commit: "c-\(id)"),
        ]
    }

    /// t1 merged, t2 waits for a decision, t3 runs, t4 is reviewed, t5 waits for t3, t6 is queued,
    /// t7 skipped.
    private func orchestra(mergedAt: Date) -> (OrchestraState, OrchestraStage) {
        var state = OrchestraState()
        var stage = OrchestraStage()
        let score = Score(request: "r", tasks: [
            task("t1"), task("t2"), task("t3"), task("t4"), task("t5", deps: ["t3", "t1"]), task("t6", deps: ["t1"]), task("t7"),
        ])
        let t2 = score.tasks[1]
        var events: [OrchestraEvent] = [.started(orchestraId: "o", request: "r", directory: "/p"), .planApproved(score)]
        events += run("t4", reviewing: true) + run("t3")
        events += run("t2") + [
            .taskRun(taskId: "t2", event: .verdict(round: 1, Verdict(approved: false, summary: "no", issues: [
                .init(severity: .low, description: "estilo", file: nil),
                .init(severity: .high, description: "apaga dados", file: "m.sql"),
            ]))),
            .taskFinished(taskId: "t2", runId: "r-t2", outcome: .maxRoundsReached, detail: "Three rounds"),
            .taskFailed(taskId: "t2", detail: "Three rounds"),
            .approvalRequested(OrchestraApprovals.taskFailed(orchestraId: "o", task: t2, detail: "Three rounds", canRetry: true)),
            .taskSkipped(taskId: "t7", dependency: nil),
        ]
        for event in events {
            state.apply(event, at: start)
            stage.apply(event, at: start)
        }
        for event in merge("t1") {
            state.apply(event, at: mergedAt)
            stage.apply(event, at: mergedAt)
        }
        return (state, stage)
    }

    @Test func ordersDecisionRunningReviewingThenWaiting() {
        let (state, stage) = orchestra(mergedAt: start)
        let layout = StageLayout(state: state, stage: stage, now: start.addingTimeInterval(10))
        #expect(layout.tiles.map(\.id) == ["t2", "t3", "t4", "t6", "t5"])
        #expect(layout.tiles.map(\.status) == [.decision, .running, .reviewing, .queued, .waiting(on: ["t3"])])
        #expect(layout.done == [
            StageChip(task: state.orderedTasks[0], status: .merged, commit: "c-t1"),
            StageChip(task: state.orderedTasks[6], status: .skipped, commit: nil),
        ])
        let decision = layout.tiles[0]
        #expect(decision.issue?.description == "apaga dados")
        #expect(decision.detail == "Three rounds")
        #expect(layout.tiles[2].activeAgent == "claude")
        #expect(layout.tiles[1].activeAgent == "kiro")
        #expect(layout.tiles[3].activeAgent == nil)
    }

    @Test func aMergedTaskStaysGreenForTwoSecondsThenBecomesAChip() {
        let (state, stage) = orchestra(mergedAt: start)
        let fresh = StageLayout(state: state, stage: stage, now: start.addingTimeInterval(1.5))
        #expect(fresh.tiles.map(\.id) == ["t2", "t3", "t4", "t1", "t6", "t5"])
        #expect(fresh.tiles[3].status == .merged)
        #expect(fresh.tiles[3].pips == [.approved, .upcoming, .upcoming])
        #expect(!fresh.done.contains { $0.id == "t1" })
        let later = StageLayout(state: state, stage: stage, now: start.addingTimeInterval(StageLayout.mergedHighlight))
        #expect(later.done.first?.id == "t1")
        // Without the stage (an orchestra read from disk) it is a chip at once.
        #expect(StageLayout(state: state, now: start).done.first?.id == "t1")
    }

    @Test func roundPips() {
        var progress = OrchestraState.TaskProgress()
        progress.status = .running
        progress.round = 2
        progress.maxRounds = 3
        #expect(StageLayout.pips(progress: progress, verdicts: [:], isActive: true) == [.rejected, .current, .upcoming])
        #expect(StageLayout.pips(progress: progress, verdicts: [1: false, 2: true], isActive: true) == [.rejected, .approved, .upcoming])
        progress.status = .waitingDecision
        progress.round = 3
        progress.lastVerdict = Verdict(approved: false, summary: "no", issues: [])
        #expect(StageLayout.pips(progress: progress, verdicts: [:], isActive: false) == [.rejected, .rejected, .rejected])
        progress.maxRounds = 0
        #expect(StageLayout.pips(progress: progress, verdicts: [:], isActive: false).isEmpty)
    }

    @Test func endedOrchestraTurnsRunningTasksIntoFailedTilesOrChips() {
        var (state, stage) = orchestra(mergedAt: start)
        state.apply(.taskFinished(taskId: "t3", runId: "r-t3", outcome: .executorFailed, detail: "exit 1"), at: start)
        stage.apply(.taskFinished(taskId: "t3", runId: "r-t3", outcome: .executorFailed, detail: "exit 1"), at: start)
        let failed = StageLayout(state: state, stage: stage, now: start.addingTimeInterval(10))
        #expect(failed.tiles.first { $0.id == "t3" }?.status == .failed)
        state.apply(.finished(.cancelled, detail: nil), at: start)
        let ended = StageLayout(state: state, stage: stage, now: start.addingTimeInterval(10))
        // t2 (decision) and t3 (failed run) stay red; t4 was only cancelled.
        #expect(ended.tiles.filter { $0.status == .failed }.map(\.id) == ["t2", "t3"])
        #expect(ended.done.contains { $0.id == "t4" && $0.status == .cancelled })
    }

    @Test func twoOrThreeColumnsByWidth() {
        #expect(StageLayout.columns(width: 700) == 2)
        #expect(StageLayout.columns(width: 923) == 2)
        #expect(StageLayout.columns(width: 924) == 3)
        #expect(StageLayout.columns(width: 1400) == 3)
    }
}

@Suite struct MaestroSummaryTests {
    private func state(_ build: (inout OrchestraState) -> Void) -> OrchestraState {
        var state = OrchestraState()
        state.apply(.started(orchestraId: "o", request: "r", directory: "/p"))
        build(&state)
        return state
    }

    private let score = Score(request: "r", tasks: [
        ScoreTask(id: "t1", title: "a", executor: "kiro", reviewer: "claude"),
        ScoreTask(id: "t2", title: "b", executor: "kiro", reviewer: "claude"),
        ScoreTask(id: "t3", title: "c", executor: "kiro", reviewer: "claude"),
        ScoreTask(id: "t4", title: "d", dependsOn: ["t3"], executor: "kiro", reviewer: "claude"),
        ScoreTask(id: "t5", title: "e", executor: "kiro", reviewer: "claude"),
    ])

    @Test func planningShowsTheMaestrosLastLine() {
        let planning = state { $0.apply(.maestroOutput(line: "Lendo README.md", stream: .stdout)) }
        let summary = MaestroSummary(state: planning)
        #expect(summary.mood == .planning)
        #expect(summary.line == "Lendo README.md")
        #expect(MaestroSummary(state: state { _ in }).line == "Lendo o projeto e dividindo o pedido em tarefas.")
    }

    @Test func runningTellsWhatTheTasksDo() {
        let running = state { s in
            s.apply(.planApproved(score))
            s.apply(.taskStarted(taskId: "t1", runId: "r1", executor: "kiro", reviewer: "claude", attempt: 1, purpose: .work))
            s.apply(.taskFinished(taskId: "t1", runId: "r1", outcome: .approved, detail: nil))
            s.apply(.taskMerged(taskId: "t1", commit: nil))
            for id in ["t2", "t3"] {
                s.apply(.taskStarted(taskId: id, runId: "r-\(id)", executor: "kiro", reviewer: "claude", attempt: 1, purpose: .work))
            }
            s.apply(.taskFailed(taskId: "t5", detail: "x"))
            s.apply(.approvalRequested(OrchestraApprovals.taskFailed(orchestraId: "o", task: score.tasks[4], detail: "x", canRetry: true)))
        }
        let summary = MaestroSummary(state: running)
        #expect(summary.mood == .waitingForYou)
        #expect(summary.line == "T1 mesclada na integração. T2 e T3 tocando. T5 parou e espera você.")
        #expect(summary.done == 1)
        #expect(summary.total == 5)
        #expect(summary.pips == [.done, .active, .active, .waiting, .decision])
    }

    @Test func latestMergeByTheStageClock() {
        let start = Date(timeIntervalSince1970: 1000)
        var stage = OrchestraStage()
        let running = state { s in
            s.apply(.planApproved(score))
            for (index, id) in ["t2", "t1"].enumerated() {
                s.apply(.taskMerged(taskId: id, commit: nil))
                stage.apply(.taskMerged(taskId: id, commit: nil), at: start.addingTimeInterval(Double(index)))
            }
            s.apply(.paused)
        }
        let summary = MaestroSummary(state: running, stage: stage)
        #expect(summary.mood == .paused)
        #expect(summary.line == "T1 mesclada na integração. Pausada: nenhuma tarefa nova começa.")
        #expect(summary.pips == [.done, .done, .queued, .waiting, .queued])
    }

    @Test func reviewAndEnd() {
        let reviewing = state { s in
            s.apply(.planApproved(score))
            s.apply(.finalReviewStarted(agentId: "claude-opus", wave: 1))
        }
        #expect(MaestroSummary(state: reviewing).mood == .finalReview)
        #expect(MaestroSummary(state: reviewing).wave == 1)
        #expect(MaestroSummary(state: reviewing).line == "Conferindo o resultado inteiro contra o pedido.")
        let ended = state { $0.apply(.finished(.approved, detail: "done")) }
        #expect(MaestroSummary(state: ended).mood == .finished(.approved))
    }

    @Test func listsInPortuguese() {
        #expect(MaestroSummary.list(["T2"]) == "T2")
        #expect(MaestroSummary.list(["T2", "T3"]) == "T2 e T3")
        #expect(MaestroSummary.list(["T2", "T3", "T4"]) == "T2, T3 e T4")
    }
}

@Suite struct OrchestraViewChoiceTests {
    private let score = Score(request: "r", tasks: [ScoreTask(id: "t1", title: "a", executor: "kiro", reviewer: "claude")])

    @Test func stageWhileRunningScoreForApprovalAndEnd() {
        var state = OrchestraState()
        state.apply(.started(orchestraId: "o", request: "r", directory: "/p"))
        #expect(OrchestraViewChoice.preferred(for: state) == .stage)
        state.apply(.planReady(score))
        #expect(OrchestraViewChoice.preferred(for: state) == .score)
        state.apply(.planApproved(score))
        #expect(OrchestraViewChoice.preferred(for: state) == .stage)
        state.apply(.finalReviewStarted(agentId: "m", wave: 0))
        #expect(OrchestraViewChoice.preferred(for: state) == .stage)
        state.apply(.finished(.approved, detail: nil))
        #expect(OrchestraViewChoice.preferred(for: state) == .score)
    }

    @Test func thePickHoldsUntilTheNextMoment() {
        var state = OrchestraState()
        state.apply(.planApproved(score))
        var choice = OrchestraViewChoice()
        #expect(choice.mode(for: state) == .stage)
        choice.pick(.score, in: state)
        #expect(choice.mode(for: state) == .score)
        state.apply(.taskStarted(taskId: "t1", runId: "r", executor: "kiro", reviewer: "claude", attempt: 1, purpose: .work))
        #expect(choice.mode(for: state) == .score)
        state.apply(.finished(.completed, detail: nil))
        #expect(choice.mode(for: state) == .score)
        choice.pick(.stage, in: state)
        #expect(choice.mode(for: state) == .stage)
    }
}
