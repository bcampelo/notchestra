import ArgumentParser
import Foundation
import NotchestraCore

/// Option shared by the orchestra commands.
struct OrchestrasDirectoryOptions: ParsableArguments {
    @Option(name: .long, help: ArgumentHelp(
        "Folder where orchestras are stored.",
        discussion: "Defaults to ~/Library/Application Support/Notchestra/orchestras."
    ))
    var orchestrasDir: String?

    var store: OrchestraStore {
        OrchestraStore(root: orchestrasDir.map { NotchestraPaths.resolve($0) } ?? OrchestraStore.defaultRoot)
    }
}

struct OrchestrasCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "orchestras",
        abstract: "Inspect past orchestras.",
        subcommands: [List.self, Show.self, PullRequest.self]
    )

    struct List: AsyncParsableCommand {
        static let configuration = CommandConfiguration(abstract: "List orchestras, newest first.")

        @OptionGroup var options: OrchestrasDirectoryOptions

        @Option(name: .long, help: "Maximum number of orchestras to show.")
        var limit = 20

        func run() async throws {
            let records = options.store.list()
            guard !records.isEmpty else {
                print("No orchestras yet in \(options.store.root.path).")
                return
            }
            let rows = records.prefix(limit).map { record in
                [
                    record.orchestraId,
                    OrchestrasCommand.status(record),
                    "\(record.progress.merged)/\(record.progress.total)",
                    Table.truncate((record.config.workingDirectory as NSString).lastPathComponent, 20),
                    Table.truncate(record.config.request, 50),
                ]
            }
            print(Table.render(header: ["ORCHESTRA", "RESULT", "MERGED", "FOLDER", "REQUEST"], rows: Array(rows)))
        }
    }

    struct Show: AsyncParsableCommand {
        static let configuration = CommandConfiguration(abstract: "Show an orchestra: plan, tasks and their runs.")

        @OptionGroup var options: OrchestrasDirectoryOptions

        @Argument(help: "Orchestra id, a unique prefix of it, or 'last'.")
        var orchestraId: String

        func run() async throws {
            let store = options.store
            let record = try OrchestrasCommand.find(orchestraId, in: store)
            let state = (try? store.state(id: record.orchestraId)) ?? OrchestraState()

            print("Orchestra \(record.orchestraId)")
            print("Result    \(OrchestrasCommand.status(record))")
            if let detail = record.detail { print("Detail    \(detail)") }
            print("Folder    \(record.config.workingDirectory)")
            if let maestro = record.maestro { print("Maestro   \(maestro)") }
            print("Started   \(RunsCommand.Show.format(record.startedAt))")
            if let finished = record.finishedAt {
                let seconds = finished.timeIntervalSince(record.startedAt)
                print("Finished  \(RunsCommand.Show.format(finished)) (\(EventPrinter.format(.milliseconds(Int64(seconds * 1000)))))")
            }
            if let branch = record.integrationBranch {
                print("Branch    \(branch)" + (record.baseCommit.map { " (base \($0.prefix(8)))" } ?? ""))
            }
            print("\nRequest\n  \(record.config.request.replacingOccurrences(of: "\n", with: "\n  "))")

            if let score = record.score {
                print("\nTasks")
                for task in score.tasks {
                    let summary = record.tasks[task.id]
                    let progress = state.progress(of: task.id)
                    let deps = task.dependsOn.isEmpty ? "" : " after \(task.dependsOn.joined(separator: ", "))"
                    let role = task.role.map { " (\($0))" } ?? ""
                    print("  \(task.id) \(OrchestrasCommand.symbol(summary?.status)) \(task.title)\(role)\(deps)")
                    print("     \(task.executor ?? "?") → \(task.reviewer ?? "?") · \(summary?.status.rawValue ?? "pending")"
                          + (progress.round > 0 ? " · round \(progress.round)/\(progress.maxRounds)" : ""))
                    if let verdict = progress.lastVerdict { print("     \(verdict.approved ? "✓" : "✗") \(verdict.summary)") }
                    if let detail = summary?.detail { print("     \(detail)") }
                    print("     cost \(CostFormat.estimate(task.estimate?.costUSD)) → \(CostFormat.real(CallTotals(summary?.calls ?? [])))")
                    for run in summary?.runIds ?? [] { print("     run \(run)") }
                }
            }
            for (wave, verdict) in state.finalVerdicts.sorted(by: { $0.key < $1.key }) {
                print("\nFinal review\(wave > 0 ? " after wave \(wave)" : "")  \(verdict.approved ? "✓ approved" : "✗ rejected"): \(verdict.summary)")
                for issue in verdict.issues {
                    print("  - [\(issue.severity.rawValue)] \(issue.description)" + (issue.file.map { " (\($0))" } ?? ""))
                }
            }
            if let costs = record.costs { OrchestraPrinter.printCosts(costs) }
            for result in record.tests ?? [] {
                print("\nTests\(result.wave > 0 ? " after wave \(result.wave)" : "")  \(result.letsThrough ? "✓" : "✗") \(result.description)")
            }
            if let pr = record.pullRequest { print("\nPull request \(pr.url)") }
            if !record.approvals.isEmpty {
                print("\nDecisions")
                for response in record.approvals {
                    print("  \(RunsCommand.Show.format(response.respondedAt))  \(response.optionId) via \(response.channel)"
                          + (response.respondedBy.map { " (\($0))" } ?? ""))
                }
            }
            print("\nLogs      \(store.directory(for: record.orchestraId).path)")
            print("Runs      notchestra runs show <run>")
        }
    }

    struct PullRequest: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "pr",
            abstract: "Push the integration branch of a finished orchestra and open its pull request with gh.",
            discussion: """
            Needs the GitHub CLI (gh) installed and logged in, and a remote of the project on github.com.
            The body has the request, the plan, who did each task with which model, the verdicts, the
            tests and the cost. With --check nothing is pushed: it only says what is missing.
            """
        )

        @OptionGroup var options: OrchestrasDirectoryOptions
        @OptionGroup var agentsOptions: AgentsOptions

        @Argument(help: "Orchestra id, a unique prefix of it, or 'last'.")
        var orchestraId: String

        @Flag(name: .long, help: "Only check gh and the remote; push nothing.")
        var check = false

        @Flag(name: .long, help: "Print the pull request body and push nothing.")
        var printBody = false

        func run() async throws {
            let store = options.store
            let record = try OrchestrasCommand.find(orchestraId, in: store)
            let catalog = (try? agentsOptions.loadCatalog()) ?? AgentCatalog(agents: [])
            let profiles = (try? ModelProfiles.load()) ?? .standard
            if printBody {
                let state = try store.state(id: record.orchestraId)
                let summary = OrchestraSummary.make(state: state, catalog: catalog, profiles: profiles)
                print(PullRequestBody.title(request: record.config.request))
                print("")
                print(PullRequestBody.make(state: state, summary: summary, catalog: catalog))
                return
            }
            let publisher = PullRequestPublisher()
            let readiness = await publisher.check(repository: URL(fileURLWithPath: record.config.workingDirectory))
            if check || !readiness.isReady {
                print(readiness.description)
                if !readiness.isReady { throw ExitCode(1) }
                return
            }
            do {
                let info = try await publisher.open(orchestraId: record.orchestraId, store: store, catalog: catalog, profiles: profiles)
                print(info.existed ? "Pull request already open, branch pushed again: \(info.url)" : "Pull request opened: \(info.url)")
            } catch {
                throw CLIError(String(describing: error))
            }
        }
    }

    static func status(_ record: OrchestraRecord) -> String {
        if let outcome = record.outcome { return outcome.rawValue }
        return record.finishedAt == nil ? "running or interrupted" : "error"
    }

    static func symbol(_ status: OrchestraState.TaskStatus?) -> String {
        switch status {
        case .merged: "✓"
        case .skipped: "–"
        case .waitingDecision, .cancelled: "✗"
        case .running, .resolvingConflict, .takenOver: "…"
        case .pending, nil: "·"
        }
    }

    static func find(_ query: String, in store: OrchestraStore) throws -> OrchestraRecord {
        let records = store.list()
        if query == "last", let first = records.first { return first }
        if let exact = records.first(where: { $0.orchestraId == query }) { return exact }
        let matches = records.filter { $0.orchestraId.hasPrefix(query) }
        switch matches.count {
        case 1: return matches[0]
        case 0: throw CLIError("No orchestra '\(query)' in \(store.root.path).")
        default: throw CLIError("'\(query)' matches \(matches.count) orchestras. Use more characters.")
        }
    }
}
