/// Describes how to call an agent CLI. Loaded from JSON; no vendor-specific code.
public struct AgentDefinition: Codable, Sendable, Identifiable, Equatable {
    /// Placeholder in `arguments` that is replaced by the prompt.
    public static let promptPlaceholder = "{prompt}"

    public let id: String
    public let name: String
    public let executable: String
    public let arguments: [String]
    public let output: OutputSpec
    public let timeoutSeconds: Int
    public let environment: [String: String]?
    /// Arguments for an interactive session in a terminal (`claude`, `kiro-cli chat`). Optional in
    /// agents.json; nil starts the executable with no arguments. `{prompt}` is not used here.
    public let interactiveArguments: [String]?
    /// Model this entry runs, for display ("Opus", "claude-sonnet-5"). Optional; one executable can
    /// have several entries, one per model (`claude-opus`, `claude-sonnet`), each with its own flag.
    public let model: String?
    /// Model family (`anthropic`, `google`, `openai`). The orchestra router prefers a reviewer of
    /// another family. Optional; `AgentFamily.of` infers it from the executable when missing.
    public let family: String?
    /// Channel color as hex (`#8B7CF6`). Optional; `AgentChannel.of` uses the MASTER color of the
    /// family or executable when missing or invalid.
    public let color: String?

    public init(
        id: String,
        name: String,
        executable: String,
        arguments: [String],
        output: OutputSpec = .text,
        timeoutSeconds: Int,
        environment: [String: String]? = nil,
        interactiveArguments: [String]? = nil,
        model: String? = nil,
        family: String? = nil,
        color: String? = nil
    ) {
        self.id = id
        self.name = name
        self.executable = executable
        self.arguments = arguments
        self.output = output
        self.timeoutSeconds = timeoutSeconds
        self.environment = environment
        self.interactiveArguments = interactiveArguments
        self.model = model
        self.family = family
        self.color = color
    }

    /// Arguments with every `{prompt}` replaced. Each item stays a separate argv entry, so no shell quoting is involved.
    public func arguments(withPrompt prompt: String) -> [String] {
        arguments.map { $0.replacingOccurrences(of: Self.promptPlaceholder, with: prompt) }
    }
}
