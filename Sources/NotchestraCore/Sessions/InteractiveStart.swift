import Foundation

/// How an interactive session of an agent starts beyond its `interactiveArguments`: extra arguments
/// (a system prompt, a conversation to resume, the first message) and, for CLIs that take no first
/// message as an argument, a message the app types once the program runs.
public struct InteractiveStart: Sendable, Equatable {
    /// Appended to the agent's `interactiveArguments`.
    public var arguments: [String]
    /// Typed into the terminal (as a paste, then Return) once the program is running. Nil for none.
    public var typedMessage: String?
    /// The session continues the agent's own conversation (`claude --resume`, `kiro-cli chat --resume`).
    public var resumes: Bool

    public init(arguments: [String] = [], typedMessage: String? = nil, resumes: Bool = false) {
        self.arguments = arguments
        self.typedMessage = typedMessage
        self.resumes = resumes
    }

    public static let plain = InteractiveStart()

    /// What the app writes for `typedMessage`, then Return: one bracketed paste (newlines kept) when the
    /// program turned it on, else a single line (a newline would send the message early). Control
    /// characters other than newlines are dropped, so the text cannot close the paste.
    public func typedPayload(bracketedPaste: Bool) -> String? {
        guard let message = typedMessage, !message.isEmpty else { return nil }
        let lines = message.components(separatedBy: .newlines).map(ReviewFeedback.clean)
        return bracketedPaste
            ? "\u{1B}[200~" + lines.joined(separator: "\n") + "\u{1B}[201~\r"
            : lines.filter { !$0.isEmpty }.joined(separator: " ") + "\r"
    }
}
