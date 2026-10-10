import Foundation
import Testing
@testable import NotchestraCore

@Suite struct SeatChartTests {
    @Test func seatsFollowTheCatalogAndExtraAgentsSitAfterById() {
        let chart = SeatChart(catalog: ["kiro", "claude", "gemini", "codex"], extra: ["zed", "codex", "aider"])
        #expect(chart.seat(of: "kiro") == 0)
        #expect(chart.seat(of: "codex") == 3)
        #expect(chart.seat(of: "aider") == 4)
        #expect(chart.seat(of: "zed") == 5)
        #expect(chart.count == 6)
        #expect(chart.seat(of: "amp") == nil)
    }

    @Test func seatAndInstrumentDoNotDependOnWhoPlays() {
        let catalog = ["kiro", "kiro-opus", "claude", "gemini", "codex"]
        let one = SeatChart(catalog: catalog, extra: ["kiro", "codex"])
        let other = SeatChart(catalog: catalog, extra: ["gemini", "codex", "claude"])
        for agent in ["kiro", "codex"] {
            #expect(one.seat(of: agent) == other.seat(of: agent))
            #expect(one.instrument(of: agent) == other.instrument(of: agent))
            #expect(one.position(of: agent) == other.position(of: agent))
        }
    }

    @Test func neighborsHoldDifferentInstruments() {
        let instruments = (0..<Instrument.allCases.count).map { Instrument.of(seat: $0) }
        #expect(Set(instruments).count == Instrument.allCases.count)
        #expect(Instrument.of(seat: Instrument.allCases.count) == Instrument.of(seat: 0))
        #expect(Instrument.of(seat: -1) == Instrument.allCases.last)
    }

    @Test func seatsAreASemicircleBehindTheMaestro() {
        let chart = SeatChart(catalog: ["a", "b", "c", "d", "e"])
        #expect(chart.rows == 1)
        let points = (0..<5).map { chart.position(of: $0) }
        // Left to right, the middle at the back, the ends forward, everything behind the maestro.
        #expect(points.map(\.x) == points.map(\.x).sorted())
        #expect(points[2].y < points[0].y && points[2].y < points[4].y)
        #expect(abs(points[2].x - 0.5) < 0.0001)
        #expect(abs(points[0].y - points[4].y) < 0.0001)
        for point in points {
            #expect((0...1).contains(point.x) && (0...1).contains(point.y))
            #expect(point.y < SeatChart.maestro.y)
        }
    }

    @Test func manySeatsAlternateBetweenTwoRows() {
        let chart = SeatChart(catalog: (0..<15).map { "a\($0)" })
        #expect(chart.rows == 2)
        let points = (0..<15).map { chart.position(of: $0) }
        #expect(Set(points.map { "\($0.x),\($0.y)" }).count == 15)
        // The middle seat of the front row is in front of the middle of the back row.
        #expect(chart.position(of: 7).y > chart.position(of: 6).y || chart.position(of: 7).y > chart.position(of: 8).y)
        for point in points { #expect((0...1).contains(point.x) && (0...1).contains(point.y)) }
    }
}

@Suite struct MusicianLayoutTests {
    let start = Date(timeIntervalSince1970: 1000)
    let catalog = ["kiro", "claude", "gemini", "codex", "amp"]

    private func task(_ id: String, _ executor: String, _ reviewer: String, deps: [String] = []) -> ScoreTask {
        ScoreTask(id: id, title: "Tarefa \(id)", dependsOn: deps, executor: executor, reviewer: reviewer, role: "Papel \(id)")
    }

    private func started(_ id: String, _ executor: String, _ reviewer: String) -> [OrchestraEvent] {
        [
            .taskStarted(taskId: id, runId: "r-\(id)", executor: executor, reviewer: reviewer, attempt: 1, purpose: .work),
            .taskRun(taskId: id, event: .roundStarted(round: 1, maxRounds: 3)),
            .taskRun(taskId: id, event: .agentStarted(agentId: executor, role: .executor)),
        ]
    }

    private func line(_ id: String, _ agent: String, _ text: String, _ kind: AgentDisplayLine.Kind = .text) -> OrchestraEvent {
        .taskRun(taskId: id, event: .agentOutput(agentId: agent, line: text, kind: kind))
    }

    /// t1 (kiro, reviewed by claude) merged at `mergedAt`; t2 codex executing; t3 gemini under
    /// review by claude; t4 codex waits for a decision; t5 aider waits on t3. `amp` plays no part.
    private func orchestra(mergedAt: Date) -> (OrchestraState, OrchestraStage) {
        var state = OrchestraState()
        var stage = OrchestraStage()
        let score = Score(request: "r", tasks: [
            task("t1", "kiro", "claude"), task("t2", "codex", "claude"), task("t3", "gemini", "claude"),
            task("t4", "codex", "gemini"), task("t5", "aider", "claude", deps: ["t3"]),
        ])
        func add(_ events: [OrchestraEvent], at date: Date) {
            for event in events {
                state.apply(event, at: date)
                stage.apply(event, at: date)
            }
        }
        add([.started(orchestraId: "o", request: "r", directory: "/p"), .planApproved(score)], at: start)
        add(started("t2", "codex", "claude"), at: start)
        add(started("t3", "gemini", "claude") + [
            line("t3", "gemini", "✎ Edit a.ts", .tool),
            .taskRun(taskId: "t3", event: .agentFinished(agentId: "gemini", exitCode: 0, duration: .seconds(1))),
            .taskRun(taskId: "t3", event: .agentStarted(agentId: "claude", role: .reviewer)),
            line("t3", "claude", "$ swift test", .command),
        ], at: start)
        add(started("t4", "codex", "gemini") + [
            line("t4", "codex", "$ npm test", .command),
            .taskRun(taskId: "t4", event: .agentFinished(agentId: "codex", exitCode: 0, duration: .seconds(1))),
            .taskRun(taskId: "t4", event: .verdict(round: 3, Verdict(approved: false, summary: "no", issues: []))),
            .taskFinished(taskId: "t4", runId: "r-t4", outcome: .maxRoundsReached, detail: "Three rounds"),
            .taskFailed(taskId: "t4", detail: "Three rounds"),
            .approvalRequested(OrchestraApprovals.taskFailed(orchestraId: "o", task: score.tasks[3], detail: "Three rounds", canRetry: true)),
        ], at: start)
        // codex writes 6 lines on t2 within the last second.
        for index in 0..<6 { add([line("t2", "codex", "linha \(index)")], at: start.addingTimeInterval(9 + Double(index) * 0.1)) }
        add(started("t1", "kiro", "claude") + [
            line("t1", "kiro", "pronto"),
            .taskRun(taskId: "t1", event: .verdict(round: 1, Verdict(approved: true, summary: "ok", issues: []))),
            .taskFinished(taskId: "t1", runId: "r-t1", outcome: .approved, detail: nil),
            .taskMerged(taskId: "t1", commit: "c1"),
        ], at: mergedAt)
        return (state, stage)
    }

    @Test func onlyTheAgentsOfThisOrchestraSitOnTheirSeats() {
        let (state, stage) = orchestra(mergedAt: start.addingTimeInterval(9.5))
        let layout = MusicianLayout(state: state, stage: stage, catalog: catalog, now: start.addingTimeInterval(10))
        #expect(layout.musicians.map(\.agentId) == ["kiro", "claude", "gemini", "codex", "aider"])
        #expect(layout.musician("amp") == nil)
        #expect(layout.musician("codex")?.seat == 3)
        // aider is not in the catalog: it sits after it (amp keeps its seat even when absent).
        #expect(layout.musician("aider")?.seat == 5)
        #expect(layout.musician("codex")?.instrument == Instrument.of(seat: 3))
        #expect(Set(layout.musicians.map(\.instrument)).count == 5)
    }

    @Test func posesComeFromTheTasks() {
        let (state, stage) = orchestra(mergedAt: start.addingTimeInterval(9.5))
        let layout = MusicianLayout(state: state, stage: stage, catalog: catalog, now: start.addingTimeInterval(10))
        // codex: t4 waits for a decision and wins over t2, which it plays.
        #expect(layout.musician("codex")?.pose == .handRaised)
        #expect(layout.musician("codex")?.parts.map(\.badge) == ["T4", "T2"])
        #expect(layout.musician("codex")?.parts.map(\.pose) == [.handRaised, .playing])
        // claude reviews t3 and gemini, its executor, listens for the verdict (gemini is not on t4 now).
        #expect(layout.musician("claude")?.pose == .listening)
        #expect(layout.musician("claude")?.parts.map(\.taskId) == ["t3"])
        #expect(layout.musician("gemini")?.pose == .listening)
        // kiro bows for t1, merged half a second ago; aider waits on t3.
        #expect(layout.musician("kiro")?.pose == .bowing)
        #expect(layout.musician("aider")?.pose == .idle)
        #expect(layout.musician("aider")?.parts.isEmpty == true)
        #expect(layout.musician("aider")?.mainPart == nil)
    }

    @Test func theBowIsQuickThenIdle() {
        let mergedAt = start.addingTimeInterval(9.5)
        let (state, stage) = orchestra(mergedAt: mergedAt)
        let later = MusicianLayout(state: state, stage: stage, catalog: catalog, now: mergedAt.addingTimeInterval(MusicianLayout.bowDuration))
        #expect(later.musician("kiro")?.pose == .idle)
        #expect(later.musician("kiro")?.parts.isEmpty == true)
    }

    @Test func playingWhenTheDecisionIsAnswered() {
        var (state, stage) = orchestra(mergedAt: start)
        let request = state.pendingApprovals[0]
        state.apply(.approvalResolved(ApprovalResponse(requestId: request.id, optionId: "skip", channel: "window")), at: start)
        state.apply(.taskSkipped(taskId: "t4", dependency: nil), at: start)
        stage.apply(.taskSkipped(taskId: "t4", dependency: nil), at: start)
        let layout = MusicianLayout(state: state, stage: stage, catalog: catalog, now: start.addingTimeInterval(10))
        #expect(layout.musician("codex")?.pose == .playing)
        #expect(layout.musician("codex")?.parts.map(\.badge) == ["T2"])
    }

    @Test func rateLastActionAndLinesOfEachAgent() {
        let (state, stage) = orchestra(mergedAt: start)
        let now = start.addingTimeInterval(10)
        let layout = MusicianLayout(state: state, stage: stage, catalog: catalog, now: now)
        let codex = layout.musician("codex")!
        #expect(codex.rate == 3)
        #expect(codex.lineCount == 7)
        #expect(codex.parts.first { $0.taskId == "t2" }?.lastAction == "linha 5")
        #expect(codex.parts.first { $0.taskId == "t4" }?.lastAction == "$ npm test")
        #expect(codex.parts.first?.label == "T4 · PAPEL T4")
        #expect(codex.parts.allSatisfy { $0.hasRun })
        let claude = layout.musician("claude")!
        #expect(claude.parts.first?.lastAction == "$ swift test")
        // gemini listens on t3, but the last action there is claude's.
        #expect(layout.musician("gemini")?.parts.first?.lastAction == nil)
        #expect(layout.totalRate == codex.rate + claude.rate)
        // Quiet for a whole window: no rate, the lines stay counted.
        let quiet = MusicianLayout(state: state, stage: stage, catalog: catalog, now: now.addingTimeInterval(5))
        #expect(quiet.musician("codex")?.rate == 0)
        #expect(quiet.totalRate == 0)
        #expect(quiet.musician("codex")?.lineCount == 7)
        #expect(stage.lineCount(of: "nobody") == 0)
    }

    @Test func noScoreNoMusicians() {
        #expect(MusicianLayout(state: OrchestraState()).musicians.isEmpty)
    }

    @Test func theInstrumentFollowsTheOutputOnlyWhilePlaying() {
        var baton = BatonMotion()
        baton.update(lineCount: 3, at: start)
        let now = start.addingTimeInterval(0.1)
        #expect(baton.swing(follows: Musician.Pose.playing.followsOutput, at: now, reduceMotion: false) != 0)
        for pose in Musician.Pose.allCases where pose != .playing {
            #expect(baton.swing(follows: pose.followsOutput, at: now, reduceMotion: false) == 0)
        }
        #expect(baton.swing(follows: true, at: now, reduceMotion: true) == 0)
        #expect(baton.swing(follows: true, at: start.addingTimeInterval(BatonMotion.restAfter + 0.1), reduceMotion: false) == 0)
        #expect(Musician.Pose.idle.isLit == false)
        #expect(Musician.Pose.allCases.filter(\.isLit).count == 4)
    }
}
