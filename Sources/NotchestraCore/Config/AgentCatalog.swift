import Foundation

/// The list of agents from `agents.json`.
public struct AgentCatalog: Codable, Sendable, Equatable {
    public let agents: [AgentDefinition]

    public init(agents: [AgentDefinition]) {
        self.agents = agents
    }

    public func agent(id: String) throws(ConfigError) -> AgentDefinition {
        guard let agent = agents.first(where: { $0.id == id }) else {
            throw .unknownAgent(id, available: agents.map(\.id))
        }
        return agent
    }

    /// Default location: `~/Library/Application Support/Notchestra/agents.json`.
    public static var defaultURL: URL {
        NotchestraPaths.applicationSupport.appendingPathComponent("agents.json")
    }

    /// First use: copies `example` to `destination` when no agents file exists there yet.
    /// Never overwrites the user's file. Returns true when it copied.
    @discardableResult
    public static func installDefaultIfNeeded(from example: URL, to destination: URL = defaultURL) throws -> Bool {
        let fm = FileManager.default
        guard !fm.fileExists(atPath: destination.path) else { return false }
        try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        do {
            try fm.copyItem(at: example, to: destination)
        } catch CocoaError.fileWriteFileExists {
            return false // Created by someone else in the meantime; keep theirs.
        }
        return true
    }

    public static func load(from url: URL) throws(ConfigError) -> AgentCatalog {
        let data = try ConfigFile.read(url)
        let catalog: AgentCatalog = try ConfigFile.decode(data, path: url.path)
        let problems = catalog.validate()
        guard problems.isEmpty else { throw .invalid(path: url.path, problems: problems) }
        return catalog
    }

    /// Human readable problems; empty when valid.
    public func validate() -> [String] {
        var problems: [String] = []
        if agents.isEmpty { problems.append("No agents defined.") }
        var seen = Set<String>()
        for (index, agent) in agents.enumerated() {
            let label = agent.id.isEmpty ? "agents[\(index)]" : "Agent '\(agent.id)'"
            if agent.id.trimmingCharacters(in: .whitespaces).isEmpty { problems.append("\(label): id is empty.") }
            if !agent.id.isEmpty && !seen.insert(agent.id).inserted { problems.append("\(label): duplicated id.") }
            if agent.executable.trimmingCharacters(in: .whitespaces).isEmpty {
                problems.append("\(label): executable is empty.")
            }
            if !agent.arguments.contains(where: { $0.contains(AgentDefinition.promptPlaceholder) }) {
                problems.append("\(label): arguments must contain \(AgentDefinition.promptPlaceholder).")
            }
            if agent.timeoutSeconds <= 0 { problems.append("\(label): timeoutSeconds must be greater than zero.") }
            if case .json(let path, let errorPath, let deniedPath) = agent.output {
                if path.isEmpty { problems.append("\(label): output.textPath is empty.") }
                if errorPath?.isEmpty == true { problems.append("\(label): output.errorPath is empty.") }
                if deniedPath?.isEmpty == true { problems.append("\(label): output.permissionDenialsPath is empty.") }
            }
        }
        return problems
    }
}
