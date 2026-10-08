import ArgumentParser
import Foundation
import NotchestraCore

struct AgentsCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "agents",
        abstract: "Inspect configured agents.",
        subcommands: [List.self]
    )

    struct List: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            abstract: "List agents and check that their executables are installed."
        )

        @OptionGroup var options: AgentsOptions

        func run() async throws {
            let catalog = try options.loadCatalog()
            let path = await LoginShell.shared.path()

            let rows = catalog.agents.map { agent -> [String] in
                let location = AgentRunner.locate(agent.executable, searchPath: path)
                let status = location.map { "✓ \($0.path)" } ?? "✗ not found in PATH"
                let output: String = switch agent.output {
                case .text: "text"
                case .json(let textPath, _, _): "json(\(textPath))"
                }
                return [agent.id, agent.name, output, "\(agent.timeoutSeconds) s", status]
            }
            print(Table.render(header: ["ID", "NAME", "OUTPUT", "TIMEOUT", "EXECUTABLE"], rows: rows))
        }
    }
}
