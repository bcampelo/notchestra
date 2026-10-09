import Foundation

/// A tool call the agent CLI refused to run (for example `permission_denials` in `claude -p --output-format json`).
/// Not a failure: the agent kept going without it, but the user should know the review was partial.
public struct PermissionDenial: Codable, Sendable, Equatable {
    /// Tool name as reported by the CLI ("Bash", "Edit"...).
    public let tool: String
    /// What it tried to do: the command, the file, or the input as compact JSON.
    public let detail: String

    public init(tool: String, detail: String) {
        self.tool = tool
        self.detail = detail
    }

    /// Reads the list at `path` from the agent's JSON stdout. Unknown shapes are kept as compact JSON,
    /// so a CLI that changes its format still shows something.
    public static func extract(path: String, from output: String) -> [PermissionDenial] {
        guard let list = JSONTextExtractor.extractValue(path: path, from: ANSI.strip(output)) else { return [] }
        return from(list)
    }

    /// Items of an already parsed list (the `result` event of a stream-json agent). Not a list: none.
    static func from(_ value: Any) -> [PermissionDenial] {
        guard let list = value as? [Any] else { return [] }
        return list.map { item in
            guard let dict = item as? [String: Any] else { return PermissionDenial(tool: "?", detail: compact(item)) }
            // `claude`: tool_name and tool_input. `agy`: display_name ("RunCommand") and action ("command").
            let tool = (dict["tool_name"] ?? dict["tool"] ?? dict["name"] ?? dict["display_name"]) as? String ?? "?"
            let input = (dict["tool_input"] ?? dict["input"]) as? [String: Any]
            let detail = ["command", "file_path", "path", "url", "pattern"].lazy
                .compactMap { input?[$0] as? String }.first
                ?? input.map(compact) ?? (dict["action"] as? String) ?? compact(dict)
            return PermissionDenial(tool: tool, detail: detail)
        }
    }

    private static func compact(_ value: Any) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed, .sortedKeys]) else {
            return String(describing: value)
        }
        return String(decoding: data, as: UTF8.self)
    }
}
