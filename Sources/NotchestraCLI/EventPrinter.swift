import Foundation
import NotchestraCore

/// Prints run events as readable terminal lines.
struct EventPrinter {
    let verbose: Bool
    private var roles: [String: AgentRole] = [:]

    init(verbose: Bool) {
        self.verbose = verbose
    }

    mutating func print(_ event: RunEvent) {
        switch event {
        case .runStarted(let runId, let workflow):
            write("▶ \(workflow) \(runId)")
        case .roundStarted(let round, let maxRounds):
            write("\n── Round \(round)/\(maxRounds)")
        case .agentStarted(let agentId, let role):
            roles[agentId] = role
            write("  \(agentId) (\(role.rawValue)) working…")
        case .agentOutput(let agentId, let line, let stream, _):
            if verbose { write("    \(agentId) \(stream == .stderr ? "!" : "│") \(line)") }
        case .agentFinished(let agentId, let exitCode, let duration):
            let status = exitCode == 0 ? "done" : "exited with code \(exitCode)"
            write("  \(agentId) \(status) in \(Self.format(duration))")
        case .agentUsage(let call):
            write("  \(call.agentId) used \(CostFormat.call(call))")
        case .verdict(_, let verdict):
            write(verdict.approved ? "  ✓ Approved: \(verdict.summary)" : "  ✗ Rejected: \(verdict.summary)")
            for issue in verdict.issues {
                let file = issue.file.map { " (\($0))" } ?? ""
                write("     - [\(issue.severity.rawValue)] \(issue.description)\(file)")
            }
        case .warning(let warning):
            switch warning {
            case .permissionDenied(let agentId, _, _, let denials):
                write("  ⚠ \(agentId) was denied \(denials.count) tool call(s):")
                for denial in denials { write("     - \(denial.tool): \(denial.detail)") }
            case .noChanges(let round):
                write("  ⚠ Round \(round) did not change any file.")
            case .reviewerChangedFiles(let agentId, _, let changes, let movedHead, let notRestored):
                write("  ⚠ Reviewer \(agentId) changed the project\(movedHead ? " (HEAD or index too)" : ""):")
                for change in changes { write("     - \(change.path) (\(change.kind.rawValue))") }
                write(notRestored.isEmpty ? "     Undone." : "     Could not undo: \(notRestored.joined(separator: ", "))")
            case .reviewerChangedIgnoredFiles(let agentId, _, let changes):
                let paths = changes.map(\.path).joined(separator: ", ")
                write("  ⚠ Reviewer \(agentId) rewrote \(paths) (ignored path, put back). The review goes on.")
            case .agentRetried(let agentId, _, _, let attempt, let reason):
                write("  ⚠ \(agentId) hit a service error (\(reason)). Trying again, attempt \(attempt).")
            }
        case .runFinished(let outcome):
            write("\n\(Self.symbol(outcome)) Result: \(Self.label(outcome))")
        }
    }

    static func format(_ duration: Duration) -> String {
        let seconds = duration.seconds
        if seconds < 60 { return String(format: "%.1f s", seconds) }
        return String(format: "%d min %02d s", Int(seconds) / 60, Int(seconds) % 60)
    }

    static func label(_ outcome: RunOutcome) -> String {
        switch outcome {
        case .approved: "approved"
        case .maxRoundsReached: "max rounds reached without approval"
        case .executorFailed: "executor failed"
        case .reviewerFailed: "reviewer failed"
        case .invalidVerdict: "invalid verdict"
        case .cancelled: "cancelled"
        }
    }

    static func symbol(_ outcome: RunOutcome) -> String {
        switch outcome {
        case .approved: "✓"
        case .cancelled: "■"
        default: "✗"
        }
    }

    private func write(_ line: String) {
        Swift.print(line)
    }
}
