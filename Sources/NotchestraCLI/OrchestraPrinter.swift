import Foundation
import NotchestraCore

/// Prints orchestra events as readable terminal lines.
struct OrchestraPrinter {
    let verbose: Bool

    func print(_ event: OrchestraEvent) {
        switch event {
        case .started(let id, _, let directory):
            write("▶ orchestra \(id) in \(directory)")
        case .planningStarted(let agent):
            write("  maestro \(agent) is planning…")
        case .maestroOutput(let line, let stream):
            if verbose { write("    maestro \(stream == .stderr ? "!" : "│") \(line)") }
        case .maestroUsage(let call):
            write("  maestro \(call.agentId) used \(CostFormat.call(call))")
        case .planReady(let score):
            write("\n── Plan · \(score.tasks.count) task(s)" + (score.summary.isEmpty ? "" : ": \(score.summary)"))
            Self.printPlan(score)
            Self.printEstimate(score)
        case .approvalRequested(let request):
            if request.kind != .planApproval { write("  ? \(request.title)") }
        case .approvalResolved(let response):
            write("  → \(response.optionId) (\(response.channel))")
        case .planApproved:
            write("\n── Running")
        case .integrationReady(let branch, let base, let baseBranch):
            write("  integration branch \(branch) from \(base.prefix(8))" + (baseBranch.map { " (\($0))" } ?? ""))
        case .taskRerouted(let id, let executor, let reviewer, _):
            write("  \(id) now: \(executor) → \(reviewer)")
        case .taskStarted(let id, let runId, let executor, let reviewer, let attempt, let purpose):
            let what = purpose == .resolveConflict ? "resolving conflict" : "started"
            write("  \(id) \(what): \(executor) → \(reviewer)\(attempt > 1 ? " (attempt \(attempt))" : "") · run \(runId)")
        case .taskRun(let id, let runEvent):
            switch runEvent {
            case .roundStarted(let round, let max): write("    \(id) round \(round)/\(max)")
            case .verdict(_, let verdict): write("    \(id) \(verdict.approved ? "✓" : "✗") \(verdict.summary)")
            case .agentUsage(let call): write("    \(id) \(call.agentId) used \(CostFormat.call(call))")
            case .agentOutput(let agent, let line, let stream, _):
                if verbose { write("    \(id) \(agent) \(stream == .stderr ? "!" : "│") \(line)") }
            default: break
            }
        case .taskFinished(let id, _, let outcome, let detail):
            write("  \(id) ended: \(outcome?.rawValue ?? "error")" + (outcome == .approved ? "" : detail.map { " · \($0)" } ?? ""))
        case .taskMerged(let id, let commit):
            write("  \(id) merged" + (commit.map { " (\($0.prefix(8)))" } ?? " (no changes)"))
        case .taskConflict(let id, let files):
            write("  \(id) conflicts in \(files.joined(separator: ", "))")
        case .taskFailed(let id, let detail):
            write("  ✗ \(id) failed: \(detail)")
        case .taskSkipped(let id, let dependency):
            write("  \(id) skipped" + (dependency.map { " (depends on \($0))" } ?? ""))
        case .taskTakenOver(let id, let agent, let directory):
            write("  \(id) taken over: \(agent) in \(directory)")
        case .taskHandedBack(let id, let choice):
            write("  \(id) handed back: \(choice.rawValue)")
        case .testsStarted(let command, let wave):
            write("\n── Tests" + (wave > 0 ? " after wave \(wave)" : "") + (command.map { " · \($0.display)" } ?? ""))
        case .testOutput(let line, let stream):
            if verbose { write("    tests \(stream == .stderr ? "!" : "│") \(line)") }
        case .testsFinished(let result):
            write("  \(result.letsThrough ? "✓" : "✗") \(result.description)")
            if !result.letsThrough, !verbose {
                for line in result.outputTail.suffix(8) { write("    │ \(line)") }
            }
        case .finalReviewStarted(let agent, let wave):
            write("\n── Final review" + (wave > 0 ? " after wave \(wave)" : "") + " · \(agent)")
        case .finalVerdict(_, let verdict, let detail):
            if let verdict {
                write(verdict.approved ? "  ✓ \(verdict.summary)" : "  ✗ \(verdict.summary)")
                for issue in verdict.issues {
                    write("     - [\(issue.severity.rawValue)] \(issue.description)" + (issue.file.map { " (\($0))" } ?? ""))
                }
            } else {
                write("  ✗ \(detail ?? "No verdict.")")
            }
        case .waveStarted(let wave, let tasks):
            write("\n── Correction wave \(wave) · \(tasks.count) task(s)")
            Self.printPlan(Score(request: "", tasks: tasks))
        case .paused: write("  ⏸ paused")
        case .resumed: write("  ▶ resumed")
        case .finished(let outcome, let detail):
            write("\n\(outcome == .approved || outcome == .completed ? "✓" : outcome == .cancelled ? "■" : "✗") Result: \(outcome.rawValue)")
            if let detail { write(detail) }
        }
    }

    /// The summary at the end: tasks, time, cost, problems caught, tests and the priciest model.
    static func printSummary(_ summary: OrchestraSummary) {
        Swift.print("\nSummary")
        Swift.print("  \(summary.merged)/\(summary.total) tasks merged" + (summary.skipped > 0 ? ", \(summary.skipped) skipped" : "")
                    + " in \(PullRequestBody.duration(summary.durationSeconds))")
        Swift.print("  cost \(CostFormat.estimate(summary.estimatedUSD)) estimated → \(CostFormat.real(summary.real)) real")
        if summary.caughtTotal > 0 {
            Swift.print("  \(summary.caughtTotal) problem(s) caught by the reviewers")
        }
        if let tests = summary.tests { Swift.print("  tests: \(tests.description)") }
        if let priciest = summary.priciest, priciest.isMeaningful {
            Swift.print("  only with \(priciest.label): \(CostFormat.estimate(priciest.priciestUSD)) (this one cost \(Int((priciest.saving * 100).rounded()))% less)")
        }
    }

    /// Estimated total and per agent, before the plan is approved.
    static func printEstimate(_ score: Score) {
        let summary = CostSummary.estimate(of: score)
        let unpriced = CostSummary.unpricedTasks(in: score)
        var total = "  Estimated cost \(CostFormat.estimate(summary.estimatedUSD))"
        if !unpriced.isEmpty { total += " (no price for \(unpriced.joined(separator: ", ")))" }
        Swift.print(total)
        for line in summary.agents {
            Swift.print("     \(line.agentId) \(CostFormat.estimate(line.estimatedUSD))")
        }
    }

    /// Estimated and real cost per agent, at the end.
    static func printCosts(_ summary: CostSummary) {
        Swift.print("\nCost · estimated → real")
        for line in summary.agents {
            Swift.print("  \(line.agentId) \(CostFormat.estimate(line.estimatedUSD)) → \(CostFormat.real(line.real))")
        }
        Swift.print("  total \(CostFormat.estimate(summary.estimatedUSD)) → \(CostFormat.real(summary.real))")
    }

    static func printPlan(_ score: Score) {
        let depths = score.depths
        for task in score.tasks {
            let deps = task.dependsOn.isEmpty ? "" : " after \(task.dependsOn.joined(separator: ", "))"
            let role = task.role.map { " (\($0))" } ?? ""
            Swift.print("  \(task.id)\(role) [\(task.kind.rawValue) · \(task.complexity)] \(task.title)\(deps) · column \(depths[task.id] ?? 0)")
            Swift.print("     \(task.executor ?? "?") → \(task.reviewer ?? "?")" + (task.routing.map { " · \($0)" } ?? ""))
            if let why = task.why { Swift.print("     maestro: \(why)") }
            if let estimate = task.estimate { Swift.print("     cost: \(CostFormat.estimate(estimate.costUSD))") }
            for criterion in task.criteria { Swift.print("     - \(criterion)") }
        }
    }

    private func write(_ line: String) {
        Swift.print(line)
    }
}
