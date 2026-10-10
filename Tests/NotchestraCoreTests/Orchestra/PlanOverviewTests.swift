import Foundation
import Testing
@testable import NotchestraCore

@Suite struct PlanOverviewTests {
    private func task(
        _ id: String, _ complexity: Int = 2, kind: TaskKind = .code, deps: [String] = [], executor: String? = "a",
        reviewer: String? = "b", cost: Double? = nil, title: String = "Task"
    ) -> ScoreTask {
        var task = ScoreTask(id: id, title: title, dependsOn: deps, kind: kind, complexity: complexity, executor: executor, reviewer: reviewer)
        if let cost {
            task.estimate = TaskEstimate(executor: .init(
                agentId: executor ?? "a", role: .executor, tokens: TokenEstimate(input: 1, output: 1), source: .standard, costUSD: cost
            ))
        }
        return task
    }

    // MARK: Task minutes

    @Test func taskMinutesFollowComplexityAndKind() {
        #expect(PlanDuration.minutes(for: task("t1", 1), speed: nil) == 6)
        #expect(PlanDuration.minutes(for: task("t1", 2), speed: nil) == 14)
        #expect(PlanDuration.minutes(for: task("t1", 3), speed: nil) == 25)
        // Out of range complexity is clamped; docs weigh less than code.
        #expect(PlanDuration.minutes(for: task("t1", 7), speed: nil) == 25)
        #expect(abs(PlanDuration.minutes(for: task("t1", 2, kind: .docs), speed: nil) - 14 * 0.6) < 0.001)
    }

    @Test func fasterExecutorsTakeLessTimeWithinBounds() {
        let base = task("t1", 2)
        #expect(PlanDuration.minutes(for: base, speed: 2) == 14)
        #expect(PlanDuration.minutes(for: base, speed: 1) == 28)
        #expect(abs(PlanDuration.minutes(for: base, speed: 3) - 14 * 2 / 3) < 0.001)
        // Never below half nor above double.
        #expect(PlanDuration.minutes(for: base, speed: 100) == 7)
        #expect(PlanDuration.minutes(for: base, speed: 0.1) == 28)
        #expect(PlanDuration.minutes(for: base, speed: 0) == 14)
    }

    // MARK: Plan time

    @Test func independentTasksRunInParallelUpToTheLimit() {
        let score = Score(request: "r", tasks: [task("t1", 1), task("t2", 1), task("t3", 1)])
        #expect(PlanDuration(score: score, maxParallel: 3).minutes == 6)
        #expect(PlanDuration(score: score, maxParallel: 2).minutes == 12)
        #expect(PlanDuration(score: score, maxParallel: 1).minutes == 18)
        #expect(PlanDuration(score: score, maxParallel: 0).minutes == 18)
    }

    @Test func dependenciesWaitForTheTasksBeforeThem() {
        // t1 (6) then t2 (14) and t3 (25) in parallel, then t4 (6) after both.
        let score = Score(request: "r", tasks: [
            task("t1", 1), task("t2", 2, deps: ["t1"]), task("t3", 3, deps: ["t1"]), task("t4", 1, deps: ["t2", "t3"]),
        ])
        let duration = PlanDuration(score: score, maxParallel: 3)
        #expect(duration.minutes == 6 + 25 + 6)
        #expect(duration.taskMinutes == ["t1": 6, "t2": 14, "t3": 25, "t4": 6])
    }

    @Test func speedComesFromTheExecutor() {
        let score = Score(request: "r", tasks: [task("t1", 2, executor: "slow"), task("t2", 2, executor: "fast")])
        let duration = PlanDuration(score: score, maxParallel: 1) { $0 == "slow" ? 1 : 4 }
        #expect(duration.taskMinutes == ["t1": 28, "t2": 7])
        #expect(duration.minutes == 35)
    }

    @Test func cyclesAndUnknownDependenciesStillEnd() {
        let score = Score(request: "r", tasks: [
            task("t1", 1, deps: ["t2"]), task("t2", 1, deps: ["t1"]), task("t3", 1, deps: ["missing", "t3"]),
        ])
        // t3 starts at once; then t1 as if free (the cycle), and t2 after it.
        #expect(PlanDuration(score: score, maxParallel: 3).minutes == 18)
        #expect(PlanDuration(score: Score(request: "r", tasks: []), maxParallel: 3).minutes == 0)
    }

    @Test func durationText() {
        #expect(PlanDuration.text(minutes: 0) == "≈ 0 min")
        #expect(PlanDuration.text(minutes: 4.2) == "≈ 5 min")
        #expect(PlanDuration.text(minutes: 9) == "≈ 9 min")
        #expect(PlanDuration.text(minutes: 37) == "≈ 40 min")
        #expect(PlanDuration.text(minutes: 60) == "≈ 1 h")
        #expect(PlanDuration.text(minutes: 71) == "≈ 1 h 15 min")
        #expect(PlanDuration.text(minutes: 118) == "≈ 2 h")
    }

    // MARK: Overview

    @Test func overviewSumsCostAgentsAndTime() {
        let score = Score(request: "r", tasks: [
            task("t1", 1, executor: "kiro", reviewer: "claude", cost: 0.25),
            task("t2", 2, deps: ["t1"], executor: "gemini", reviewer: "claude", cost: 0.5),
            task("t3", 1, executor: "kiro", reviewer: nil),
        ])
        let overview = PlanOverview(score: score, maxParallel: 3)
        #expect(overview.estimatedUSD == 0.75)
        #expect(overview.agentCount == 3)
        #expect(overview.duration.minutes == 20)
        #expect(overview.rows.map(\.id) == ["t1", "t2", "t3"])
        #expect(overview.rows[1].costUSD == 0.5)
        #expect(overview.rows[2].costUSD == nil)
        #expect(overview.rows[1].minutes == 14)
        #expect(overview.rows[0].executor == "kiro")
        #expect(overview.rows[0].reviewer == "claude")
    }

    @Test func overviewWithoutPricesHasNoTotal() {
        let overview = PlanOverview(score: Score(request: "r", tasks: [task("t1")]), maxParallel: 3)
        #expect(overview.estimatedUSD == nil)
        #expect(overview.agentCount == 2)
    }

    @Test func rowUsesTheLabelAndAShortTitle() {
        var long = task("t3", title: "Telas de login e perfil com validação inline, foco visível, mensagens de erro e testes de acessibilidade")
        long.role = "UI"
        let row = PlanOverview(score: Score(request: "r", tasks: [long]), maxParallel: 3).rows[0]
        #expect(row.label == "T3 · UI")
        #expect(row.title == "Telas de login e perfil com validação inline, foco visível…")
        #expect(row.title.count <= PlanOverview.titleLimit + 1)
    }

    @Test func shortTitleKeepsShortOnesAndCutsAtAWord() {
        #expect(PlanOverview.shortTitle("  Rotas  de\nlogin ") == "Rotas de login")
        #expect(PlanOverview.shortTitle("abcdef ghijkl", limit: 9) == "abcdef…")
        #expect(PlanOverview.shortTitle("abcdefghijkl", limit: 5) == "abcde…")
        #expect(PlanOverview.shortTitle("Primeiro, segundo", limit: 12) == "Primeiro…")
    }
}
