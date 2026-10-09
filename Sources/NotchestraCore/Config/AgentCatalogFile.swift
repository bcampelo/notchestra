import Foundation

/// Writes edits back to `agents.json`.
///
/// The file is read again right before writing, so changes made in an editor meanwhile are kept, and
/// only the edited agent is replaced. Keys the app does not know (in the agent or at the top level)
/// stay in the file. The result is validated like `AgentCatalog.load` before anything is written.
public enum AgentCatalogFile {
    /// Replaces the agent with the same id and returns the catalog as saved.
    @discardableResult
    public static func save(_ agent: AgentDefinition, to url: URL) throws(ConfigError) -> AgentCatalog {
        let data = try ConfigFile.read(url)
        guard var root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              var agents = root["agents"] as? [[String: Any]]
        else {
            throw .invalidJSON(path: url.path, reason: "expected an object with an 'agents' list")
        }
        guard let index = agents.firstIndex(where: { $0["id"] as? String == agent.id }) else {
            throw .unknownAgent(agent.id, available: agents.compactMap { $0["id"] as? String })
        }

        let encoded: [String: Any]
        do {
            encoded = try JSONSerialization.jsonObject(with: JSONEncoder().encode(agent)) as? [String: Any] ?? [:]
        } catch {
            throw .unwritable(path: url.path, reason: error.localizedDescription)
        }
        var merged = agents[index]
        for (key, value) in encoded { merged[key] = value }
        // Optional keys removed in the editor.
        if agent.environment == nil { merged.removeValue(forKey: "environment") }
        if agent.color == nil { merged.removeValue(forKey: "color") }
        agents[index] = merged
        root["agents"] = agents

        let output: Data
        do {
            output = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        } catch {
            throw .unwritable(path: url.path, reason: error.localizedDescription)
        }
        let catalog: AgentCatalog = try ConfigFile.decode(output, path: url.path)
        let problems = catalog.validate()
        guard problems.isEmpty else { throw .invalid(path: url.path, problems: problems) }

        do {
            try (output + Data("\n".utf8)).write(to: url, options: .atomic)
        } catch {
            throw .unwritable(path: url.path, reason: error.localizedDescription)
        }
        return catalog
    }
}
