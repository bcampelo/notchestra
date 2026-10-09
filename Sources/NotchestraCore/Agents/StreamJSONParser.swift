import Foundation

/// Turns the stdout of a `stream-json` agent (one JSON event per line) into display lines, while it
/// arrives. No vendor is special: the two event shapes the CLIs print today are recognized by their keys.
///
/// - `"type"` events (`claude -p --output-format stream-json --verbose`). `assistant` with `text` and
///   `tool_use` blocks, `user` with `tool_result` blocks (shown only when `is_error`), `result` at the
///   end (shown only when `is_error`). `system` and the other types are not shown.
/// - `"event"` events (`agy -p --output-format stream-json`). `step_update` with `text_delta` pieces
///   of the answer (joined until a newline), `tool` steps (shown when they start, and when they end in
///   `ERROR`), `result` at the end (shown only when the status is not `SUCCESS`).
///
/// A line that is not a JSON object (a log line, a broken event) becomes text, so nothing is lost and
/// the run goes on.
public struct StreamJSONParser: Sendable {
    /// Longest display line; longer ones end with "…".
    public static let maxLineLength = 200

    /// With a trailing slash, with and without `/private` (macOS shows `/var` and `/tmp` both ways).
    /// Tool paths inside the folder are shown relative to it.
    private let directoryPrefixes: [String]
    /// Text deltas not ended by a newline yet.
    private var pending = ""

    public init(workingDirectory: String? = nil) {
        guard let workingDirectory, !workingDirectory.isEmpty else {
            directoryPrefixes = []
            return
        }
        let prefix = workingDirectory.hasSuffix("/") ? workingDirectory : workingDirectory + "/"
        directoryPrefixes = prefix.hasPrefix("/private/") ? [prefix, String(prefix.dropFirst("/private".count))] : [prefix, "/private" + prefix]
    }

    /// Display lines for one stdout line.
    public mutating func consume(_ line: String) -> [AgentDisplayLine] {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        guard let event = Self.object(trimmed) else {
            return flush() + [AgentDisplayLine(.text, Self.trimTrailing(line))]
        }
        if let type = event["type"] as? String { return flush() + typeEvent(type, event) }
        if let name = event["event"] as? String { return eventEvent(name, event) }
        return flush()
    }

    /// What is left when the stream ends (an answer without a final newline).
    public mutating func finish() -> [AgentDisplayLine] {
        flush()
    }

    /// Every display line of a whole stdout.
    public static func lines(in output: String, workingDirectory: String? = nil) -> [AgentDisplayLine] {
        var parser = StreamJSONParser(workingDirectory: workingDirectory)
        return output.split(whereSeparator: \.isNewline).flatMap { parser.consume(String($0)) } + parser.finish()
    }

    // MARK: Result

    /// The last `result` event (`"type": "result"` or `"event": "result"`). Nil when the stream has none
    /// (the agent was killed, or the CLI changed its format).
    public static func resultEvent(in output: String) -> [String: Any]? {
        for line in output.split(whereSeparator: \.isNewline).reversed() {
            guard let event = object(line.trimmingCharacters(in: .whitespaces)) else { continue }
            if event["type"] as? String == "result" || event["event"] as? String == "result" { return event }
        }
        return nil
    }

    /// The text lines of the stream, joined. The answer when the result event is missing.
    public static func displayedText(in output: String) -> String {
        lines(in: output).filter { $0.kind == .text }.map(\.text).joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: "type" events

    private func typeEvent(_ type: String, _ event: [String: Any]) -> [AgentDisplayLine] {
        switch type {
        case "assistant":
            return Self.blocks(of: event).flatMap { block -> [AgentDisplayLine] in
                switch block["type"] as? String {
                case "text": Self.textLines(block["text"] as? String ?? "")
                case "tool_use": [toolLine(name: block["name"] as? String ?? "?", input: block["input"] as? [String: Any] ?? [:])]
                default: []
                }
            }
        case "user":
            return Self.blocks(of: event).compactMap { block in
                guard block["type"] as? String == "tool_result", Self.isTrue(block["is_error"]) else { return nil }
                return Self.errorLine(Self.firstText(block["content"]) ?? "Tool failed")
            }
        case "result":
            guard Self.isTrue(event["is_error"]) else { return [] }
            return [Self.errorLine(Self.firstText(event["result"]) ?? (event["subtype"] as? String) ?? "Error")]
        default:
            return []
        }
    }

    private static func blocks(of event: [String: Any]) -> [[String: Any]] {
        let content = (event["message"] as? [String: Any])?["content"] as? [Any] ?? []
        return content.compactMap { $0 as? [String: Any] }
    }

    // MARK: "event" events

    private mutating func eventEvent(_ name: String, _ event: [String: Any]) -> [AgentDisplayLine] {
        switch name {
        case "step_update":
            guard let step = event["step_update"] as? [String: Any] else { return flush() }
            let state = (step["state"] as? String ?? "").uppercased()
            switch step["step_type"] as? String {
            case "agent_response":
                var lines = append(delta: step["text_delta"] as? String ?? "")
                if state == "DONE" { lines += flush() }
                return lines
            case "tool":
                let info = step["tool_info"] as? [String: Any] ?? [:]
                let tool = step["tool_name"] as? String ?? info["name"] as? String ?? "?"
                let before = flush()
                if state == "ACTIVE" {
                    return before + [toolLine(name: tool, input: info["parameters"] as? [String: Any] ?? [:])]
                }
                if state == "ERROR" || state == "FAILED" {
                    let message = Self.firstText((info["error"] as? [String: Any])?["message"]) ?? "\(tool) failed"
                    return before + [Self.errorLine(message)]
                }
                return before
            default:
                return flush()
            }
        case "result":
            let before = flush()
            let result = event["result"] as? [String: Any] ?? [:]
            let status = (result["status"] as? String ?? "SUCCESS").uppercased()
            guard status != "SUCCESS" else { return before }
            return before + [Self.errorLine(Self.firstText(result["error"]) ?? "Status \(status)")]
        default:
            return flush()
        }
    }

    private mutating func append(delta: String) -> [AgentDisplayLine] {
        pending += delta
        var lines: [AgentDisplayLine] = []
        while let newline = pending.firstIndex(where: \.isNewline) {
            lines.append(AgentDisplayLine(.text, Self.trimTrailing(String(pending[..<newline]))))
            pending = String(pending[pending.index(after: newline)...])
        }
        return lines
    }

    private mutating func flush() -> [AgentDisplayLine] {
        defer { pending = "" }
        let text = Self.trimTrailing(pending)
        return text.trimmingCharacters(in: .whitespaces).isEmpty ? [] : [AgentDisplayLine(.text, text)]
    }

    // MARK: Lines

    /// Text of a block, without the blank lines around it.
    private static func textLines(_ text: String) -> [AgentDisplayLine] {
        var lines = text.split(separator: "\n", omittingEmptySubsequences: false).map { trimTrailing(String($0)) }
        while lines.first?.isEmpty == true { lines.removeFirst() }
        while lines.last?.isEmpty == true { lines.removeLast() }
        return lines.map { AgentDisplayLine(.text, $0) }
    }

    /// Input keys that say what a tool works on, most telling first.
    private static let summaryKeys = [
        "file_path", "notebook_path", "TargetFile", "AbsolutePath", "pattern", "Pattern", "query", "Query",
        "path", "DirectoryPath", "SearchPath", "url", "Url", "description", "prompt",
    ]
    private static let commandKeys = ["command", "CommandLine", "cmd"]

    /// `$ swift test` for shell tools, `✎ Edit Sources/A.swift` for edits, `• Read README.md` for the rest.
    private func toolLine(name: String, input: [String: Any]) -> AgentDisplayLine {
        let lower = name.lowercased()
        let isShell = lower == "bash" || lower.contains("command") || lower.contains("shell")
        if isShell, let command = Self.firstString(in: input, keys: Self.commandKeys) {
            return AgentDisplayLine(.command, Self.limit("\(AgentDisplayLine.commandSymbol) \(Self.oneLine(command))"))
        }
        // Claude's Edit, Write, MultiEdit, NotebookEdit; agy's write_to_file, replace_file_content.
        let isEdit = ["edit", "write", "multiedit", "notebookedit"].contains(lower)
            || (lower.contains("file") && ["edit", "write", "replace"].contains { lower.contains($0) })
        let symbol = isEdit ? AgentDisplayLine.editSymbol : AgentDisplayLine.toolSymbol
        var text = "\(symbol) \(name)"
        if let summary = Self.firstString(in: input, keys: Self.summaryKeys) { text += " " + relative(Self.oneLine(summary)) }
        return AgentDisplayLine(.tool, Self.limit(text))
    }

    private func relative(_ path: String) -> String {
        guard let prefix = directoryPrefixes.first(where: { path.hasPrefix($0) && path.count > $0.count }) else { return path }
        return String(path.dropFirst(prefix.count))
    }

    private static func errorLine(_ message: String) -> AgentDisplayLine {
        AgentDisplayLine(.error, limit("\(AgentDisplayLine.errorSymbol) \(oneLine(message))"))
    }

    // MARK: Helpers

    private static func object(_ text: String) -> [String: Any]? {
        guard text.hasPrefix("{"), let data = text.data(using: .utf8) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    private static func isTrue(_ value: Any?) -> Bool {
        (value as? Bool) == true
    }

    private static func firstString(in input: [String: Any], keys: [String]) -> String? {
        keys.lazy.compactMap { input[$0] as? String }.first { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    /// A string, or the first text of a list of `{"type": "text", "text": ...}` blocks.
    private static func firstText(_ value: Any?) -> String? {
        if let string = value as? String, !string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return string }
        if let list = value as? [Any] {
            return list.lazy.compactMap { ($0 as? [String: Any])?["text"] as? String ?? $0 as? String }
                .first { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        }
        return nil
    }

    /// First non-blank line, with "…" when more lines follow.
    private static func oneLine(_ text: String) -> String {
        let lines = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard let first = lines.first else { return "" }
        return lines.count > 1 ? first + " …" : first
    }

    private static func limit(_ text: String) -> String {
        text.count > maxLineLength ? String(text.prefix(maxLineLength - 1)) + "…" : text
    }

    private static func trimTrailing(_ text: String) -> String {
        var text = Substring(text)
        while let last = text.last, last.isWhitespace { text.removeLast() }
        return String(text)
    }
}
