import Foundation

/// The run as plain text, one line per agent line, for `tail -f` in the macOS Terminal
/// (`output.log` next to `events.jsonl`). `RunStore.append` writes it as events arrive;
/// `RunStore.ensureLog` builds it from `events.jsonl` for runs recorded before it existed.
public enum RunLog {
    public static let fileName = "output.log"

    /// Lines for one event. Usage and warnings add nothing (the app shows them).
    public static func lines(for event: RunEvent) -> [String] {
        switch event {
        case .runStarted(let runId, let workflow):
            return ["# Notchestra · \(workflow) · \(runId)"]
        case .roundStarted(let round, let maxRounds):
            return ["", "── Round \(round)/\(maxRounds) ──"]
        case .agentStarted(let agentId, let role):
            return ["▶ \(agentId) · \(role.rawValue)"]
        case .agentOutput(_, let line, let stream, _):
            return [stream == .stderr ? "! " + line : line]
        case .agentFinished(let agentId, let exitCode, _):
            return exitCode == 0 ? [] : ["✗ \(agentId) exited with code \(exitCode)"]
        case .verdict(_, let verdict):
            return ["\(verdict.approved ? "✓ Approved" : "✗ Rejected"): \(verdict.summary)"]
        case .runFinished(let outcome):
            return ["", "■ \(outcome.rawValue)"]
        case .agentUsage, .warning:
            return []
        }
    }

    /// The whole log of a list of events.
    public static func text(of events: [RunEvent]) -> String {
        events.flatMap(lines(for:)).map { $0 + "\n" }.joined()
    }
}
