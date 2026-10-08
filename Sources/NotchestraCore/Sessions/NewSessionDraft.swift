import Foundation

/// Fields of "Nova sessão": which agent and which folder. `blockers` says why it cannot open yet.
public struct NewSessionDraft: Sendable, Equatable {
    public var agentId: String
    public var directory: String

    public init(agentId: String = "", directory: String = "") {
        self.agentId = agentId
        self.directory = directory
    }

    public enum Blocker: Sendable, Equatable {
        case noAgent
        case agentNotFound(executable: String)
        case noFolder
        case folderNotFound
    }

    public var resolvedDirectory: String {
        NotchestraPaths.resolve(directory.trimmingCharacters(in: .whitespaces)).path
    }

    /// Picks the first installed agent when none (or one that no longer exists) is chosen.
    public mutating func applyDefaults(from catalog: AgentCatalog, availability: [String: AgentAvailability] = [:]) {
        guard !catalog.agents.contains(where: { $0.id == agentId }) else { return }
        agentId = (catalog.agents.first { availability[$0.id]?.isInstalled == true } ?? catalog.agents.first)?.id ?? ""
    }

    /// `availability` comes from `AgentAvailability.check`; an agent missing from it is still being checked.
    public func blockers(catalog: AgentCatalog?, availability: [String: AgentAvailability], folderExists: Bool) -> [Blocker] {
        var result: [Blocker] = []
        if let agent = catalog?.agents.first(where: { $0.id == agentId }) {
            if availability[agent.id] == .notFound { result.append(.agentNotFound(executable: agent.executable)) }
        } else {
            result.append(.noAgent)
        }
        if directory.trimmingCharacters(in: .whitespaces).isEmpty {
            result.append(.noFolder)
        } else if !folderExists {
            result.append(.folderNotFound)
        }
        return result
    }

    /// Command that will run, for the form: `kiro-cli chat`, `claude`.
    public static func commandLine(of agent: AgentDefinition) -> String {
        ([agent.executable] + (agent.interactiveArguments ?? [])).joined(separator: " ")
    }
}

extension NewSessionDraft.Blocker {
    public var message: String {
        switch self {
        case .noAgent: "Escolha um agente."
        case .agentNotFound(let executable): "\(executable) não foi encontrado no PATH do shell."
        case .noFolder: "Escolha uma pasta."
        case .folderNotFound: "A pasta não existe."
        }
    }
}
