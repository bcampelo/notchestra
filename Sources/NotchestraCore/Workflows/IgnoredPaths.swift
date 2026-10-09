import Foundation

/// Paths that agent tools write on their own wherever the agent runs, like the `.claude-flow/`
/// folder of the claude-flow (ruflo) plugin. The workspace guard does not check or undo them, and
/// the round checkpoint and the orchestra merges do not commit them. Editable in Settings.
///
/// Each entry is relative to the repository and matches at any depth:
/// - ending in `/` is a folder: `.claude-flow/` matches `.claude-flow/x` and `app/.claude-flow/x`;
/// - otherwise a file or folder name or path: `.DS_Store` matches `.DS_Store` and `a/.DS_Store`.
/// No wildcards; entries with `*`, `?`, `[` or `\` are dropped.
public struct IgnoredPaths: Sendable, Equatable, Codable {
    public static let standard = IgnoredPaths([".claude-flow/"])
    public static let none = IgnoredPaths([])

    public let entries: [String]

    /// Blank entries are dropped, leading `./` and `/` removed, duplicates kept once.
    public init(_ entries: [String]) {
        var seen = Set<String>()
        self.entries = entries.compactMap { Self.normalize($0) }.filter { seen.insert($0).inserted }
    }

    public init(from decoder: any Decoder) throws {
        self.init(try decoder.singleValueContainer().decode([String].self))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(entries)
    }

    public var isEmpty: Bool { entries.isEmpty }

    /// One entry per line, as edited in Settings.
    public var text: String { entries.joined(separator: "\n") }

    public init(text: String) {
        self.init(text.components(separatedBy: .newlines))
    }

    /// True when `path` (relative to the repository, as `git status` prints it) is ignored.
    public func contains(_ path: String) -> Bool {
        let path = path.hasPrefix("./") ? String(path.dropFirst(2)) : path
        return entries.contains { entry in
            if entry.hasSuffix("/") {
                // A folder: the path is inside it, or is it (`git status` prints `.claude-flow/`).
                return path.hasPrefix(entry) || path.contains("/" + entry)
                    || path == String(entry.dropLast()) || path.hasSuffix("/" + entry.dropLast())
            }
            return path == entry || path.hasSuffix("/" + entry)
                || path.hasPrefix(entry + "/") || path.contains("/" + entry + "/")
        }
    }

    public func removing(from paths: [String]) -> [String] {
        paths.filter { !contains($0) }
    }

    /// Exclude pathspecs for `git add -A -- :/ <these>`, so the ignored paths are never staged.
    var excludePathspecs: [String] {
        entries.flatMap { entry -> [String] in
            let name = entry.hasSuffix("/") ? String(entry.dropLast()) : entry
            // `**/` also matches the top level. A folder needs its contents too.
            return ["**/\(name)", "**/\(name)/**"].map { ":(top,exclude,glob)\($0)" }
        }
    }

    private static func normalize(_ entry: String) -> String? {
        var value = entry.trimmingCharacters(in: .whitespaces)
        while value.hasPrefix("./") { value.removeFirst(2) }
        while value.hasPrefix("/") { value.removeFirst() }
        while value.hasSuffix("//") { value.removeLast() }
        // No wildcards: entries are compared literally, and the git pathspecs would read them as globs.
        guard !value.isEmpty, value != "/", !value.contains(where: { "*?[]\\".contains($0) }) else { return nil }
        return value
    }
}
