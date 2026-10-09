import Foundation

/// Reads a value from JSON text using a dot separated path (`result`, `data.items.0.text`).
enum JSONTextExtractor {
    /// Returns the string at `path`. Non-string values are returned as JSON. Nil when stdout has no matching JSON.
    static func extract(path: String, from output: String) -> String? {
        extractValue(path: path, from: output).flatMap(string)
    }

    /// A string as is; other values as compact JSON.
    static func string(_ value: Any) -> String? {
        if let string = value as? String { return string }
        if let data = try? JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed, .sortedKeys]) {
            return String(decoding: data, as: UTF8.self)
        }
        return nil
    }

    /// The raw JSON value at `path` (dictionary, array, string, number...). Nil when no JSON has it.
    static func extractValue(path: String, from output: String) -> Any? {
        for candidate in candidates(in: output) {
            guard let data = candidate.data(using: .utf8),
                  let root = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]),
                  let value = value(at: path, in: root)
            else { continue }
            return value
        }
        return nil
    }

    /// Whole output first, then each line from the end (some CLIs print logs before the JSON).
    private static func candidates(in output: String) -> [String] {
        let trimmed = output.trimmingCharacters(in: .whitespacesAndNewlines)
        let lines = trimmed.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.hasPrefix("{") || $0.hasPrefix("[") }
        return [trimmed] + lines.reversed()
    }

    /// The value at `path` inside an already parsed JSON value.
    static func value(at path: String, in root: Any) -> Any? {
        var current: Any = root
        for key in path.split(separator: ".").map(String.init) {
            if let dict = current as? [String: Any], let next = dict[key] {
                current = next
            } else if let array = current as? [Any], let index = Int(key), array.indices.contains(index) {
                current = array[index]
            } else {
                return nil
            }
        }
        return current
    }
}
