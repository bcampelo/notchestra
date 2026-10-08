import Foundation

/// One line of the terminal view: agent output or a line added by the terminal itself.
public struct TerminalLine: Sendable, Equatable {
    public enum Kind: Sendable, Equatable {
        case stdout
        case stderr
        /// Start of an agent execution ("Rodada 2", "Rodada 1 · nova tentativa") or of a prompt.
        case header
        /// End of an agent execution that failed ("Saiu com código 1").
        case failure
        /// Text of a prompt sent to an agent.
        case prompt
    }

    public let kind: Kind
    public let text: String

    public init(_ kind: Kind, _ text: String) {
        self.kind = kind
        self.text = text
    }
}
