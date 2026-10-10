import ArgumentParser
import Foundation
import NotchestraCore

struct OrchestrateCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "orchestrate",
        abstract: "Split a request into tasks and run them with several agents in parallel.",
        discussion: """
        The maestro plans, the router picks agents (routing.json), you approve the plan, and each
        task runs as a review loop in its own git worktree. Approved tasks are merged into the
        branch notchestra/orq-<id>. Your checkout and main are never touched.

          notchestra orchestrate --task "..." --dir . [--auto-approve] [--parallel 3]

        Without --auto-approve, decisions (plan, failed task) are asked on the terminal.
        Exits 0 when everything merged, 1 otherwise, 2 when it could not start.
        """
    )

    @OptionGroup var agentsOptions: AgentsOptions
    @OptionGroup var runsOptions: RunsDirectoryOptions
    @OptionGroup var orchestrasOptions: OrchestrasDirectoryOptions

    @Option(name: .long, help: "What you want done.")
    var task: String

    @Option(name: .long, help: "Project folder. Defaults to the current directory.")
    var dir: String = "."

    @Flag(name: .long, help: "Approve the plan and decide failures without asking.")
    var autoApprove = false

    @Option(name: .long, help: "Tasks at the same time (default from routing.json, 3).")
    var parallel: Int?

    @Option(name: .long, help: "Review rounds per task (default 3).")
    var maxRounds: Int = OrchestraConfig.defaultMaxRounds

    @Option(name: .long, help: "Maestro agent id (default from routing.json).")
    var maestro: String?

    @Option(name: .long, help: ArgumentHelp("Path to routing.json.", discussion: "Defaults to ~/Library/Application Support/Notchestra/routing.json."))
    var routing: String?

    @Flag(name: .long, help: "Skip the maestro's final review of the whole result.")
    var noFinalReview = false

    @Option(name: .long, help: "Correction waves after a rejected final review (default 2).")
    var maxWaves: Int = OrchestraConfig.defaultMaxWaves

    @Flag(name: .long, help: "Do not run the project's tests before the final review.")
    var noTests = false

    @Option(name: .long, help: ArgumentHelp(
        "Test command for the test gate (run with /bin/sh -c).",
        discussion: "Defaults to the one saved for the project in the app, or detected (swift test, npm test, pytest, cargo test, go test ./..., make test)."
    ))
    var testCommand: String?

    @Flag(name: .shortAndLong, help: "Show agent output live.")
    var verbose = false

    func run() async throws {
        setvbuf(stdout, nil, _IOLBF, 0)
        let interrupt = InterruptHandler()
        let catalog = try agentsOptions.loadCatalog()
        let policy: RoutingPolicy
        do {
            policy = try RoutingPolicy.load(from: routing.map { NotchestraPaths.resolve($0) } ?? RoutingPolicy.defaultURL)
        } catch {
            throw CLIError(error.description)
        }
        let profiles: ModelProfiles
        do {
            profiles = try ModelProfiles.load()
        } catch {
            throw CLIError(error.description)
        }
        let config = OrchestraConfig(
            request: task, workingDirectory: NotchestraPaths.resolve(dir).path, maxParallel: parallel,
            maxRounds: maxRounds, autoApprove: autoApprove, maestro: maestro, finalReview: !noFinalReview,
            maxWaves: maxWaves, runTests: !noTests,
            testCommand: testCommand ?? AppSettings.load().testCommand(for: NotchestraPaths.resolve(dir).path)
        )
        let approvals = ApprovalCenter()
        let orchestra = Orchestra(
            config: config, catalog: catalog, policy: policy,
            statuses: Self.statuses(catalog), profiles: profiles,
            history: RoutingHistory.load(orchestras: orchestrasOptions.store, runs: runsOptions.store),
            store: runsOptions.store, approvals: approvals,
            orchestraStore: orchestrasOptions.store, ignoredPaths: AppSettings.load().ignoredPaths
        )
        let printer = OrchestraPrinter(verbose: verbose)
        let answerer = autoApprove ? nil : Task { await Self.answer(approvals) }
        let consumer = Task { () -> OrchestraOutcome? in
            var outcome: OrchestraOutcome?
            for try await event in orchestra.run() {
                printer.print(event)
                if case .finished(let finished, _) = event { outcome = finished }
            }
            return outcome
        }
        interrupt.onInterrupt { consumer.cancel() }
        let outcome: OrchestraOutcome?
        do {
            outcome = try await consumer.value
        } catch {
            FileHandle.standardError.write(Data("error: \(error)\n".utf8))
            throw ExitCode(2)
        }
        answerer?.cancel()
        if interrupt.interrupted {
            // The stream ends as soon as it is cancelled; wait until the agents stopped and the
            // worktrees are gone (orchestra.json gets finishedAt last).
            let store = orchestrasOptions.store
            let deadline = Date().addingTimeInterval(60)
            while Date() < deadline, (try? store.record(id: orchestra.orchestraId))?.finishedAt == nil,
                  (try? store.record(id: orchestra.orchestraId)) != nil {
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
        if outcome == nil { print("\n■ Result: cancelled") }
        if let costs = (try? orchestrasOptions.store.record(id: orchestra.orchestraId))?.costs {
            OrchestraPrinter.printCosts(costs)
        }
        if let state = try? orchestrasOptions.store.state(id: orchestra.orchestraId), state.isFinished {
            OrchestraPrinter.printSummary(OrchestraSummary.make(state: state, catalog: catalog, profiles: profiles))
        }
        print("Details: notchestra orchestras show \(orchestra.orchestraId)")
        print("Pull request: notchestra orchestras pr \(orchestra.orchestraId)")
        guard outcome == .completed || outcome == .approved else { throw ExitCode(1) }
    }

    /// Installed or not (from the PATH) and whether the last `notchestra agents check` or "Testar" failed.
    static func statuses(_ catalog: AgentCatalog) -> [String: AgentStatus] {
        let path = ProcessInfo.processInfo.environment["PATH"] ?? ""
        let checks = AgentCheckLog.load()
        let failed = checks.failedIds(in: catalog)
        return AgentAvailability.check(catalog, searchPath: path).reduce(into: [:]) { statuses, item in
            statuses[item.key] = AgentStatus(isInstalled: item.value.isInstalled, failedLastCheck: failed.contains(item.key))
        }
    }

    /// Asks each request on the terminal.
    static func answer(_ approvals: ApprovalCenter) async {
        for await change in await approvals.changes() {
            guard case .requested(let request) = change else { continue }
            // Taking a task over needs the app's interactive session.
            let options = request.options.filter { $0.id != OrchestraApprovals.TaskOption.takeOver }
            let choices = options.enumerated().map { "[\($0.offset + 1)] \($0.element.label)" }.joined(separator: "  ")
            print("\n? \(request.title)\n  \(request.detail)\n  \(choices)")
            while !Task.isCancelled {
                Swift.print("> ", terminator: "")
                fflush(stdout)
                guard let line = await Task.detached(operation: { readLine() }).value else { return }
                if let index = Int(line.trimmingCharacters(in: .whitespaces)), options.indices.contains(index - 1) {
                    _ = try? await approvals.respond(to: request.id, option: options[index - 1].id, channel: "cli",
                                                     respondedBy: NSUserName())
                    break
                }
            }
        }
    }
}
