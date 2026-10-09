import Foundation

/// What a workflow shows of an agent's output, by `OutputSpec`. Used by the review-loop, the
/// review-once and the maestro, so every agent looks the same in the terminal and in the logs.
///
/// - `text`: every line, live.
/// - `json`: stdout is held back (usually one huge line at the end); the extracted text is shown,
///   line by line, when the agent finishes.
/// - `streamJSON`: each stdout event becomes display lines live (`StreamJSONParser`).
///
/// stderr is always shown live. The raw stdout is not touched: `AgentResult.rawOutput` keeps it.
/// Thread safe: the runner calls `live` from its pipe handlers.
final class AgentOutputFormatter: @unchecked Sendable {
    private let spec: OutputSpec
    private let lock = NSLock()
    private var parser: StreamJSONParser

    init(spec: OutputSpec, workingDirectory: URL) {
        self.spec = spec
        parser = StreamJSONParser(workingDirectory: workingDirectory.path)
    }

    /// Lines to show now for one line the agent printed.
    func live(_ line: AgentOutputLine) -> [AgentDisplayLine] {
        guard line.stream == .stdout else { return [AgentDisplayLine(.text, line.text, stream: line.stream)] }
        switch spec {
        case .text: return [AgentDisplayLine(.text, line.text)]
        case .json: return []
        case .streamJSON: return lock.withLock { parser.consume(line.text) }
        }
    }

    /// Lines to show when the agent stopped: the extracted text for `json`, what the parser still holds
    /// for `streamJSON`. `text` is the extracted text (`AgentResult.text`, or the partial one on timeout).
    func finish(text: String) -> [AgentDisplayLine] {
        switch spec {
        case .text: return []
        case .json: return text.split(separator: "\n", omittingEmptySubsequences: false).map { AgentDisplayLine(.text, String($0)) }
        case .streamJSON: return lock.withLock { parser.finish() }
        }
    }
}
