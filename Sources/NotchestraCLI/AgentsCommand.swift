import ArgumentParser
import Foundation
import NotchestraCore

struct AgentsCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "agents",
        abstract: "Inspect configured agents.",
        subcommands: [List.self, Check.self]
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
                case .streamJSON(let textPath, _, _): "stream-json(\(textPath))"
                }
                return [agent.id, agent.name, output, "\(agent.timeoutSeconds) s", status]
            }
            print(Table.render(header: ["ID", "NAME", "OUTPUT", "TIMEOUT", "EXECUTABLE"], rows: rows))
        }
    }

    struct Check: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            abstract: "Send a short test prompt to agents and report whether they answered.",
            discussion: "Calls the real CLIs, so it spends a few tokens. Exits with 1 when any agent fails."
        )

        @OptionGroup var options: AgentsOptions

        @Argument(help: "Agent ids to check. Defaults to all.")
        var ids: [String] = []

        func run() async throws {
            let catalog = try options.loadCatalog()
            let agents: [AgentDefinition]
            do {
                agents = try ids.isEmpty ? catalog.agents : ids.map { id throws(ConfigError) in try catalog.agent(id: id) }
            } catch {
                throw CLIError(error.description)
            }
            var allPassed = true
            for agent in agents {
                print("\(agent.id): testing…")
                let version = await AgentVersion.read(agent)
                let result = try await AgentCheck.run(agent)
                let line: String = switch result {
                case .responded(let reply, let seconds):
                    "✓ answered in \(String(format: "%.1f", seconds)) s: \(reply.isEmpty ? "(empty)" : reply)"
                case .failed(let code, let message):
                    "✗ exited with code \(code)" + (message.map { ": \($0)" } ?? "")
                case .emptyAnswer(let message):
                    "✗ answered with nothing" + (message.map { ": \($0)" } ?? "")
                case .timedOut(let seconds):
                    "✗ no answer after \(seconds) s"
                case .notFound(let executable):
                    "✗ '\(executable)' not found in PATH"
                case .couldNotStart(let reason):
                    "✗ could not start: \(reason)"
                }
                if !result.succeeded { allPassed = false }
                // The orchestra router skips agents whose last test failed.
                try? AgentCheckLog.record(result, for: agent)
                print("\(agent.id)\(version.map { " (\($0))" } ?? ""): \(line)")
            }
            if !allPassed { throw ExitCode(1) }
        }
    }
}
