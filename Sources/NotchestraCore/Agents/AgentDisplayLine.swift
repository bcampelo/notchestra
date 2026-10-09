/// One line of agent output as the terminal and the stage show it: what the agent said, a tool it
/// called (`✎ Edit Sources/A.swift`), a command it ran (`$ swift test`) or an error.
public struct AgentDisplayLine: Sendable, Equatable {
    public enum Kind: String, Sendable, Codable, CaseIterable {
        case text, tool, command, error
    }

    public let kind: Kind
    public let text: String
    public let stream: AgentOutputLine.Stream

    public init(_ kind: Kind, _ text: String, stream: AgentOutputLine.Stream = .stdout) {
        self.kind = kind
        self.text = text
        self.stream = stream
    }

    /// Prefix of edits (`✎ Edit path`).
    public static let editSymbol = "✎"
    /// Prefix of other tools (`• Read path`).
    public static let toolSymbol = "•"
    /// Prefix of shell commands (`$ swift test`).
    public static let commandSymbol = "$"
    /// Prefix of errors (`✗ Exit code 1`).
    public static let errorSymbol = "✗"
}
