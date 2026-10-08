/// Model family of an agent, used by the orchestra router to pick a reviewer that is not the same
/// kind of model as the executor. From `family` in agents.json, or inferred from the executable.
public enum AgentFamily {
    public static let anthropic = "anthropic"
    public static let google = "google"
    public static let openai = "openai"

    /// Lowercased family. Unknown executables use their own name, so two different unknown CLIs
    /// count as different families and two entries of the same CLI count as the same.
    public static func of(_ agent: AgentDefinition) -> String {
        if let family = agent.family?.trimmingCharacters(in: .whitespaces), !family.isEmpty {
            return family.lowercased()
        }
        let executable = (agent.executable.split(separator: "/").last.map(String.init) ?? agent.executable).lowercased()
        for key in [executable, agent.id.lowercased()] where !key.isEmpty {
            if key.hasPrefix("claude") { return anthropic }
            if key == "agy" || key.hasPrefix("gemini") { return google }
            if key.hasPrefix("codex") { return openai }
        }
        return executable
    }
}
