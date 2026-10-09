/// Environment variables the default agents.json sets on every agent, suggested on the agents page
/// for agents of a user file that does not have them yet. The app never writes them by itself.
///
/// `PYTHONDONTWRITEBYTECODE=1`: a reviewer that runs Python tests would leave `__pycache__/` in the
/// project (the workspace guard fails the review) and an executor would get it committed by the
/// round checkpoint.
public enum AgentEnvironmentSuggestion {
    public struct Entry: Sendable, Equatable {
        public let key: String
        public let value: String
    }

    public static let recommended: [Entry] = [
        Entry(key: "PYTHONDONTWRITEBYTECODE", value: "1"),
    ]

    /// Recommended entries whose key is not set (any value set by the user counts as set).
    public static func missing(in environment: [String: String]?) -> [Entry] {
        recommended.filter { environment?[$0.key] == nil }
    }

    /// The draft with the missing entries appended to its environment text, one per line.
    public static func applying(to draft: AgentDraft) -> AgentDraft {
        let lines = missing(in: draft.environment).map { "\($0.key)=\($0.value)" }
        guard !lines.isEmpty else { return draft }
        var draft = draft
        let current = draft.environmentText.trimmingCharacters(in: .whitespacesAndNewlines)
        draft.environmentText = ([current].filter { !$0.isEmpty } + lines).joined(separator: "\n")
        return draft
    }
}
