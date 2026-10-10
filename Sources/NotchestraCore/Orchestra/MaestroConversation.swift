import Foundation

/// "Conversar com o maestro": the maestro in an interactive session, in the project folder, building
/// the plan with the user. Its instructions go by `--append-system-prompt` in Claude and as the first
/// message in the other CLIs. When the plan is ready the maestro writes it to `scoreFile`, outside the
/// project (`orchestras/<id>/maestro/score.json`); the app watches it (`ScoreFileWatcher`) and shows the
/// approval next to the terminal. Approving starts the orchestra `orchestraId` with that plan
/// (`OrchestraConfig.plan`). The project is protected by a `ReadOnlyGuard` meanwhile.
public struct MaestroConversation: Sendable, Equatable {
    public let orchestraId: String
    /// The orchestra settings from the composer: folder, parallel tasks, rounds, maestro. The request
    /// may be empty (the conversation is where it is made).
    public let config: OrchestraConfig
    public let scoreFile: URL

    public init(orchestraId: String, config: OrchestraConfig, store: OrchestraStore = OrchestraStore()) {
        self.orchestraId = orchestraId
        self.config = config
        scoreFile = Self.scoreFile(orchestraId: orchestraId, store: store)
    }

    public static func scoreFile(orchestraId: String, store: OrchestraStore) -> URL {
        store.directory(for: orchestraId).appendingPathComponent("maestro/score.json")
    }

    /// The folder the maestro may write to (the score file's).
    public var maestroFolder: URL { scoreFile.deletingLastPathComponent() }

    /// The instructions of the maestro, for this project.
    public func instructions(context: ProjectContext, agents: [AgentDefinition]) -> String {
        MaestroPrompts.conversation(
            request: config.request, workingDirectory: config.workingDirectory, context: context, agents: agents,
            scoreFile: scoreFile.path
        )
    }

    /// How the maestro's session starts. Claude gets the instructions as a system prompt, the score
    /// folder with `--add-dir` and the request (if any) as its first message; the other CLIs get the
    /// instructions as the first message.
    public func start(agent: AgentDefinition, instructions: String) -> InteractiveStart {
        let cli = AgentConversation.of(agent)
        var arguments: [String] = []
        if let flag = cli.addDirectoryFlag { arguments += [flag, maestroFolder.path] }
        if let flag = cli.systemPromptFlag {
            arguments += [flag, instructions]
            if !config.request.isEmpty, let first = cli.firstMessageArguments(config.request) { arguments += first }
            return InteractiveStart(arguments: arguments)
        }
        if let first = cli.firstMessageArguments(instructions) {
            return InteractiveStart(arguments: arguments + first)
        }
        return InteractiveStart(arguments: arguments, typedMessage: instructions)
    }

    /// Creates the maestro folder and writes the instructions next to the score file, for the record.
    public func prepare(instructions: String) throws {
        try FileManager.default.createDirectory(at: maestroFolder, withIntermediateDirectories: true)
        try Data(instructions.utf8).write(to: maestroFolder.appendingPathComponent("conversation-instructions.md"), options: .atomic)
    }

    /// The orchestra to start with the approved plan.
    public func orchestraConfig(plan: Score) -> OrchestraConfig {
        var config = config
        if config.request.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            config.request = plan.request.isEmpty ? plan.summary : plan.request
        }
        config.plan = plan
        return config
    }
}
