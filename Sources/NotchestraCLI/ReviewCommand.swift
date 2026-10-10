import ArgumentParser
import Foundation
import NotchestraCore

/// `notchestra review`: the review-once workflow ("Mandar para revisão") from the terminal.
struct ReviewCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "review",
        abstract: "Run only the reviewer, once, over the changes of a folder.",
        discussion: """
        Reviews the uncommitted changes (default) or the commits since --since. Creates no branch and \
        no commit. Logs go to ~/Library/Application Support/Notchestra/reviews/.

          notchestra review --reviewer gemini --task "Create hello.py that prints Ola" --dir .

        Exits 0 when approved, 1 otherwise, 2 when the review could not start.
        """
    )

    @OptionGroup var agentsOptions: AgentsOptions

    @Option(name: .long, help: "Reviewer agent id.")
    var reviewer: String

    @Option(name: .long, help: "What the changes were supposed to do.")
    var task: String

    @Option(name: .long, help: "Project folder. Defaults to the current directory.")
    var dir: String = "."

    @Option(name: .long, help: "Acceptance criterion. Repeat for several.")
    var criteria: [String] = []

    @Option(name: .long, help: "Review the commits after this one instead of the uncommitted changes.")
    var since: String?

    @Flag(name: .shortAndLong, help: "Show the reviewer output live.")
    var verbose = false

    func run() async throws {
        setvbuf(stdout, nil, _IOLBF, 0)
        let interrupt = InterruptHandler()
        let catalog = try agentsOptions.loadCatalog()
        let config = ReviewOnceConfig(
            reviewer: reviewer, workingDirectory: NotchestraPaths.resolve(dir).path, task: task,
            acceptanceCriteria: criteria, scope: since.map { .commits(since: $0) } ?? .uncommitted
        )
        let store = RunStore(root: NotchestraPaths.reviews)
        let context = RunContext(
            agents: catalog, store: store, ignoredPaths: AppSettings.load().ignoredPaths,
            profiles: (try? ModelProfiles.load()) ?? .standard
        )
        print("\(config.reviewer) reviewing \(config.workingDirectory)")

        let verbose = verbose
        let logs = store.directory(for: context.runId).path
        let consumer = Task {
            var printer = EventPrinter(verbose: verbose)
            for try await event in ReviewOnce(config: config).run(context: context) {
                printer.print(event)
                if case .runStarted = event { print("Logs: \(logs)") }
            }
        }
        interrupt.onInterrupt { consumer.cancel() }
        do {
            try await consumer.value
        } catch is CancellationError {
            throw ExitCode(1)
        } catch {
            FileHandle.standardError.write(Data("error: \(error)\n".utf8))
            throw ExitCode(2)
        }
        guard let record = try? ReviewOnce.record(reviewId: context.runId, in: store) else { throw ExitCode(1) }
        if let detail = record.detail { print(detail) }
        if record.outcome != .approved { throw ExitCode(1) }
    }
}
