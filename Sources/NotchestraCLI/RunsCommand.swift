import ArgumentParser
import Foundation
import NotchestraCore

struct RunsCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "runs",
        abstract: "Inspect past runs.",
        subcommands: [List.self, Show.self]
    )

    struct List: AsyncParsableCommand {
        static let configuration = CommandConfiguration(abstract: "List runs, newest first.")

        @OptionGroup var options: RunsDirectoryOptions

        @Option(name: .long, help: "Maximum number of runs to show.")
        var limit = 20

        func run() async throws {
            let records = options.store.list()
            guard !records.isEmpty else {
                print("No runs yet in \(options.store.root.path).")
                return
            }
            let rows = records.prefix(limit).map { record in
                [
                    record.runId,
                    RunsCommand.status(record),
                    "\(record.rounds)/\(record.config.maxRounds)",
                    "\(record.config.executor) → \(record.config.reviewer)",
                    Table.truncate(record.config.task, 50),
                ]
            }
            print(Table.render(header: ["RUN", "RESULT", "ROUNDS", "AGENTS", "TASK"], rows: Array(rows)))
        }
    }

    struct Show: AsyncParsableCommand {
        static let configuration = CommandConfiguration(abstract: "Show the details of a run.")

        @OptionGroup var options: RunsDirectoryOptions

        @Argument(help: "Run id, a unique prefix of it, or 'last'.")
        var runId: String

        func run() async throws {
            let store = options.store
            let record = try RunsCommand.find(runId, in: store)
            let config = record.config

            print("Run       \(record.runId) (\(record.workflow))")
            print("Result    \(RunsCommand.status(record))")
            if let detail = record.detail { print("Detail    \(detail)") }
            print("Agents    \(config.executor) → \(config.reviewer)")
            print("Folder    \(config.workingDirectory)")
            print("Started   \(Self.format(record.startedAt))")
            if let finished = record.finishedAt {
                let seconds = finished.timeIntervalSince(record.startedAt)
                print("Finished  \(Self.format(finished)) (\(EventPrinter.format(.milliseconds(Int64(seconds * 1000)))))")
            }
            if let branch = record.branch {
                print("Branch    \(branch)")
                if let base = record.baseCommit { print("Base      \(base)") }
            }
            print("\nTask\n  \(config.task.replacingOccurrences(of: "\n", with: "\n  "))")
            if !config.acceptanceCriteria.isEmpty {
                print("\nAcceptance criteria")
                for criterion in config.acceptanceCriteria { print("  - \(criterion)") }
            }

            if record.rounds > 0 { print("") }
            for round in 1...max(record.rounds, 1) where record.rounds > 0 {
                if let verdict = store.verdict(runId: record.runId, round: round) {
                    print("Round \(round)  \(verdict.approved ? "✓ approved" : "✗ rejected"): \(verdict.summary)")
                    for issue in verdict.issues {
                        let file = issue.file.map { " (\($0))" } ?? ""
                        print("          - [\(issue.severity.rawValue)] \(issue.description)\(file)")
                    }
                } else {
                    print("Round \(round)  no verdict")
                }
            }
            if let calls = record.calls {
                print("\nCost      \(CostFormat.real(CallTotals(calls)))")
                for call in calls {
                    print("  round \(call.round) \(call.agentId) (\(call.role?.rawValue ?? "maestro")): \(CostFormat.call(call))")
                }
            }
            print("\nLogs      \(store.directory(for: record.runId).path)")
        }

        static func format(_ date: Date) -> String {
            date.formatted(date: .abbreviated, time: .standard)
        }
    }

    static func status(_ record: RunRecord) -> String {
        if let outcome = record.outcome { return EventPrinter.label(outcome) }
        return record.finishedAt == nil ? "running or interrupted" : "error"
    }

    static func find(_ query: String, in store: RunStore) throws -> RunRecord {
        let records = store.list()
        if query == "last", let first = records.first { return first }
        if let exact = records.first(where: { $0.runId == query }) { return exact }
        let matches = records.filter { $0.runId.hasPrefix(query) }
        switch matches.count {
        case 1: return matches[0]
        case 0: throw CLIError("No run '\(query)' in \(store.root.path).")
        default: throw CLIError("'\(query)' matches \(matches.count) runs. Use more characters.")
        }
    }
}
