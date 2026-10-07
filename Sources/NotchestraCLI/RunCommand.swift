import ArgumentParser
import Foundation
import NotchestraCore

struct RunCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "run",
        abstract: "Run a review loop: one agent executes, another reviews.",
        discussion: """
        Use a config file, flags, or both (flags win over the file).

          notchestra run --config examples/review-loop.json --agents examples/agents.json
          notchestra run --executor kiro --reviewer claude --task "..." --dir . --max-rounds 3

        With git checkpoints (default), the folder must be a git repository with a clean tree.
        The run happens on a new branch notchestra/<runId>, with one commit per round.
        Exits 0 when approved, 1 otherwise, 2 when the run could not start.
        """
    )

    @OptionGroup var agentsOptions: AgentsOptions
    @OptionGroup var runsOptions: RunsDirectoryOptions

    @Option(name: .long, help: "Path to a review-loop JSON config.")
    var config: String?

    @Option(name: .long, help: "Executor agent id.")
    var executor: String?

    @Option(name: .long, help: "Reviewer agent id.")
    var reviewer: String?

    @Option(name: .long, help: "Task for the executor.")
    var task: String?

    @Option(name: .long, help: "Project folder. Defaults to the current directory.")
    var dir: String?

    @Option(name: .long, help: "Maximum number of rounds (default 5).")
    var maxRounds: Int?

    @Option(name: .long, help: "Acceptance criterion. Repeat for several.")
    var criteria: [String] = []

    @Flag(inversion: .prefixedNo, help: "Create a branch and commit after each round.")
    var gitCheckpoints: Bool?

    @Flag(name: .shortAndLong, help: "Show agent output live.")
    var verbose = false

    func run() async throws {
        setvbuf(stdout, nil, _IOLBF, 0)
        let interrupt = InterruptHandler()
        let catalog = try agentsOptions.loadCatalog()
        let config = try makeConfig()
        let store = runsOptions.store
        let context = RunContext(agents: catalog, store: store)

        print("\(config.executor) → \(config.reviewer) in \(config.workingDirectory)")

        let verbose = verbose
        let logs = store.directory(for: context.runId).path
        let consumer = Task {
            var printer = EventPrinter(verbose: verbose)
            for try await event in ReviewLoop(config: config).run(context: context) {
                printer.print(event)
                if case .runStarted = event { print("Logs: \(logs)") }
            }
        }
        interrupt.onInterrupt { consumer.cancel() }

        do {
            try await consumer.value
        } catch {
            // Preconditions failed: nothing was started.
            FileHandle.standardError.write(Data("error: \(error)\n".utf8))
            throw ExitCode(2)
        }

        var record = try? store.record(runId: context.runId)
        if interrupt.interrupted {
            // The stream ends as soon as it is cancelled; wait until the loop stops the agent and saves the outcome.
            record = await waitForEnd(store: store, runId: context.runId)
            guard record != nil else {
                print("Cancelled before the run started.")
                throw ExitCode(1)
            }
            if record?.outcome == .cancelled {
                print("\n\(EventPrinter.symbol(.cancelled)) Result: \(EventPrinter.label(.cancelled))")
            }
        }
        guard let record else { throw ExitCode(2) }

        if let detail = record.detail { print(detail) }
        if let branch = record.branch {
            print("Branch: \(branch) (base \(record.baseCommit.map { String($0.prefix(8)) } ?? "?"))")
        }
        print("Details: notchestra runs show \(record.runId)")
        if record.outcome != .approved { throw ExitCode(1) }
    }

    /// Waits for `run.json` to be closed. Returns nil if the run never started (no `run.json` after a short grace).
    private func waitForEnd(store: RunStore, runId: String) async -> RunRecord? {
        let clock = ContinuousClock()
        let start = clock.now
        // Agent kill grace is 5 s, so 15 s is plenty.
        while clock.now - start < .seconds(15) {
            let record = try? store.record(runId: runId)
            if let record, record.finishedAt != nil { return record }
            if record == nil && clock.now - start > .seconds(1) { return nil }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return try? store.record(runId: runId)
    }

    /// Merges the config file (if any) with flags. Relative paths in the file are relative to the file.
    private func makeConfig() throws -> ReviewLoopConfig {
        var base: ReviewLoopConfig?
        var baseDirectory: URL?
        if let config {
            let url = NotchestraPaths.resolve(config)
            do {
                base = try ReviewLoopConfig.load(from: url)
            } catch {
                throw CLIError(error.description)
            }
            baseDirectory = url.deletingLastPathComponent()
        }

        guard let executor = executor ?? base?.executor else { throw ValidationError("Missing --executor (or --config).") }
        guard let reviewer = reviewer ?? base?.reviewer else { throw ValidationError("Missing --reviewer (or --config).") }
        guard let task = task ?? base?.task else { throw ValidationError("Missing --task (or --config).") }

        let directory: URL = if let dir {
            NotchestraPaths.resolve(dir)
        } else if let path = base?.workingDirectory {
            NotchestraPaths.resolve(path, relativeTo: baseDirectory)
        } else {
            NotchestraPaths.resolve(".")
        }

        let result = ReviewLoopConfig(
            executor: executor,
            reviewer: reviewer,
            maxRounds: maxRounds ?? base?.maxRounds ?? ReviewLoopConfig.defaultMaxRounds,
            workingDirectory: directory.path,
            task: task,
            acceptanceCriteria: criteria.isEmpty ? (base?.acceptanceCriteria ?? []) : criteria,
            gitCheckpoints: gitCheckpoints ?? base?.gitCheckpoints ?? true
        )
        let problems = result.validate()
        guard problems.isEmpty else { throw ValidationError(problems.joined(separator: " ")) }
        return result
    }
}
