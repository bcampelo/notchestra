import ArgumentParser
import Foundation
import NotchestraCore

@main
struct NotchestraCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "notchestra",
        abstract: "Coordinate command-line AI agents.",
        version: Notchestra.version,
        subcommands: [AgentsCommand.self, RunCommand.self, ReviewCommand.self, OrchestrateCommand.self, OrchestrasCommand.self, RunsCommand.self, UsageReportCommand.self]
    )
}

/// Options shared by commands that read the agent list.
struct AgentsOptions: ParsableArguments {
    @Option(name: .long, help: ArgumentHelp(
        "Path to agents.json.",
        discussion: "Defaults to ~/Library/Application Support/Notchestra/agents.json."
    ))
    var agents: String?

    func loadCatalog() throws -> AgentCatalog {
        let url = agents.map { NotchestraPaths.resolve($0) } ?? AgentCatalog.defaultURL
        if agents == nil && !FileManager.default.fileExists(atPath: url.path) {
            throw CLIError("""
            No agents file at \(url.path).
            Open the Notchestra app once (it creates this file), copy examples/agents.json there, \
            or pass --agents examples/agents.json.
            """)
        }
        do {
            return try AgentCatalog.load(from: url)
        } catch {
            throw CLIError(error.description)
        }
    }
}

/// Options shared by commands that read or write runs.
struct RunsDirectoryOptions: ParsableArguments {
    @Option(name: .long, help: ArgumentHelp(
        "Folder where runs are stored.",
        discussion: "Defaults to ~/Library/Application Support/Notchestra/runs."
    ))
    var runsDir: String?

    var store: RunStore {
        RunStore(root: runsDir.map { NotchestraPaths.resolve($0) } ?? NotchestraPaths.runs)
    }
}

/// Error printed as is, without usage help.
struct CLIError: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}
