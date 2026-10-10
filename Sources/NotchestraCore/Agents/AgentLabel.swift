/// Short name of an agent with its model, for rows and cards: "Kiro · Sonnet", "Claude · Opus",
/// "Kiro · Auto". Variants of agents.json already carry the model in the name; an entry with a plain
/// one-word model (`auto`, `opus`) gets it appended; long model ids (`claude-sonnet-5`) are left out.
public enum AgentLabel {
    public static func text(agentId: String, catalog: AgentCatalog?) -> String {
        guard let agent = catalog?.agents.first(where: { $0.id == agentId }) else { return agentId }
        return text(agent)
    }

    public static func text(_ agent: AgentDefinition) -> String {
        let name = agent.name.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return agent.id }
        if name.contains("·") { return name }
        guard let model = agent.model?.trimmingCharacters(in: .whitespaces), !model.isEmpty,
              model.count <= 12, model.allSatisfy(\.isLetter),
              !name.lowercased().contains(model.lowercased())
        else { return name }
        return "\(name) · \(model.prefix(1).uppercased())\(model.dropFirst())"
    }
}
