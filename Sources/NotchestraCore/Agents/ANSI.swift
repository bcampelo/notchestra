import Foundation

/// Cleans terminal output so it can be logged and parsed.
public enum ANSI {
    // CSI sequences (colors, cursor), OSC sequences (titles, links) and single-character escapes.
    private static let pattern = "\u{1B}(?:\\[[0-?]*[ -/]*[@-~]|\\][^\u{07}\u{1B}]*(?:\u{07}|\u{1B}\\\\)|[@-Z\\\\-_])"
    private static let regex = try! NSRegularExpression(pattern: pattern)

    /// Removes ANSI escape sequences.
    public static func strip(_ text: String) -> String {
        guard text.contains("\u{1B}") else { return text }
        let range = NSRange(text.startIndex..., in: text)
        return regex.stringByReplacingMatches(in: text, range: range, withTemplate: "")
    }

    /// Cleans a single line: strips ANSI and keeps only what a terminal would show after carriage returns.
    static func cleanLine(_ line: String) -> String {
        let stripped = strip(line)
        guard stripped.contains("\r") else { return stripped }
        let parts = stripped.split(separator: "\r", omittingEmptySubsequences: true)
        return parts.last.map(String.init) ?? ""
    }
}
