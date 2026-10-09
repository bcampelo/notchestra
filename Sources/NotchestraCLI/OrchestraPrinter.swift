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
        case .planReady(let score):
            write("\n── Plan · \(score.tasks.count) task(s)" + (score.summary.isEmpty ? "" : ": \(score.summary)"))
            Self.printPlan(score)
        case .approvalRequested(let request):
            if request.kind != .planApproval { write("  ? \(request.title)") }
        case .approvalResolved(let response):
            write("  → \(response.optionId) (\(response.channel))")
        case .planApproved:
            write("\n── Running")
        case .integrationReady(let branch, let base):
            write("  integration branch \(branch) from \(base.prefix(8))")
        case .taskRerouted(let id, let executor, let reviewer, _):
            write("  \(id) now: \(executor) → \(reviewer)")
        case .taskStarted(let id, let runId, let executor, let reviewer, let attempt, let purpose):
            let what = purpose == .resolveConflict ? "resolving conflict" : "started"
            write("  \(id) \(what): \(executor) → \(reviewer)\(attempt > 1 ? " (attempt \(attempt))" : "") · run \(runId)")
        case .taskRun(let id, let runEvent):
            switch runEvent {
            case .roundStarted(let round, let max): write("    \(id) round \(round)/\(max)")
            case .verdict(_, let verdict): write("    \(id) \(verdict.approved ? "✓" : "✗") \(verdict.summary)")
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

    static func printPlan(_ score: Score) {
        let depths = score.depths
        for task in score.tasks {
            let deps = task.dependsOn.isEmpty ? "" : " after \(task.dependsOn.joined(separator: ", "))"
            let role = task.role.map { " (\($0))" } ?? ""
            Swift.print("  \(task.id)\(role) [\(task.kind.rawValue) · \(task.complexity)] \(task.title)\(deps) · column \(depths[task.id] ?? 0)")
            Swift.print("     \(task.executor ?? "?") → \(task.reviewer ?? "?")" + (task.routing.map { " · \($0)" } ?? ""))
            if let why = task.why { Swift.print("     maestro: \(why)") }
            for criterion in task.criteria { Swift.print("     - \(criterion)") }
        }
    }

    private func write(_ line: String) {
        Swift.print(line)
    }
}
