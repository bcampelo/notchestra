import Foundation

/// What each agent CLI allows in an interactive session: a system prompt, a first message as an
/// argument and continuing a conversation of its headless runs. Checked with `--help` of each CLI
/// (docs/decisoes/0012). Picked by the executable name, like `UsageSources.kind(for:)`; any other
/// CLI gets the first message typed into the terminal and never resumes.
public enum AgentConversation: String, Sendable, Equatable {
    case claude
    case kiro
    case agy
    case codex
    case other

    public static func of(_ agent: AgentDefinition) -> AgentConversation {
        let name = URL(fileURLWithPath: agent.executable).lastPathComponent.lowercased()
        switch name {
        case "claude": return .claude
        case "kiro-cli", "kiro-cli-chat", "kiro": return .kiro
        case "agy", "antigravity": return .agy
        case "codex": return .codex
        default: return .other
        }
    }

    /// `claude --append-system-prompt <text>`. The other CLIs have none: the instructions go as the
    /// first message.
    public var systemPromptFlag: String? {
        self == .claude ? "--append-system-prompt" : nil
    }

    /// Lets the agent read and write a folder outside the project (`--add-dir` in Claude and agy).
    public var addDirectoryFlag: String? {
        switch self {
        case .claude, .agy: "--add-dir"
        case .kiro, .codex, .other: nil
        }
    }

    /// The first message as arguments: positional in Claude (`claude "<text>"`), Kiro
    /// (`kiro-cli chat [INPUT]`) and Codex (`codex [PROMPT]`), `-i` in agy (`--prompt-interactive`).
    /// Nil when it must be typed into the terminal.
    public func firstMessageArguments(_ text: String) -> [String]? {
        switch self {
        case .claude, .kiro, .codex: [text]
        case .agy: ["-i", text]
        case .other: nil
        }
    }

    /// Key of the conversation id in the stream-json events of a headless run (`session_id` in
    /// Claude, `conversation_id` in agy). Nil for the CLIs that do not print one.
    public var conversationKey: String? {
        switch self {
        case .claude: "session_id"
        case .agy: "conversation_id"
        case .kiro, .codex, .other: nil
        }
    }

    /// Arguments that continue the conversation of the last headless run in the folder, or nil when
    /// the CLI cannot. Claude (`--resume <id>`) and agy (`--conversation <id>`) need the id read from
    /// the run's output; Kiro (`--resume`) resumes the most recent conversation of the folder, which
    /// in a task's worktree is its executor's. Codex: `codex resume` was not verified with the
    /// sessions of `codex exec`, so it starts a new session.
    public func resumeArguments(conversationId: String?) -> [String]? {
        switch self {
        case .claude: conversationId.map { ["--resume", $0] }
        case .agy: conversationId.map { ["--conversation", $0] }
        case .kiro: ["--resume"]
        case .codex, .other: nil
        }
    }

    /// The last conversation id in a headless run's raw stream-json output (one JSON event per line).
    public func conversationId(inRawOutput raw: String) -> String? {
        guard let key = conversationKey else { return nil }
        var found: String?
        for line in raw.split(whereSeparator: \.isNewline) {
            guard line.contains(key),
                  let object = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any]
            else { continue }
            if let id = object[key] as? String, !id.isEmpty { found = id }
            if let result = object["result"] as? [String: Any], let id = result[key] as? String, !id.isEmpty { found = id }
        }
        return found
    }
}
