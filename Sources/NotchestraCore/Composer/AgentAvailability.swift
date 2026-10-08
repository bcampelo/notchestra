import Foundation

/// Whether an agent's executable can be found, as shown by the composer pickers.
public enum AgentAvailability: Sendable, Equatable {
    case installed(path: String)
    case notFound

    public var isInstalled: Bool {
        if case .installed = self { true } else { false }
    }

    /// Looks up every agent of the catalog in `searchPath` (use `LoginShell.shared.path()` in the app).
    public static func check(_ catalog: AgentCatalog, searchPath: String) -> [String: AgentAvailability] {
        var result: [String: AgentAvailability] = [:]
        for agent in catalog.agents {
            result[agent.id] = AgentRunner.locate(agent.executable, searchPath: searchPath)
                .map { .installed(path: $0.path) } ?? .notFound
        }
        return result
    }
}
