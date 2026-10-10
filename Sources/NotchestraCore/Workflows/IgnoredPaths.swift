import Foundation

/// Paths that agent tools write on their own wherever the agent runs. Editable in Settings.
///
/// Each entry is relative to the repository and matches at any depth:
/// - ending in `/` is a tool folder, like `.claude-flow/` of the claude-flow (ruflo) plugin:
///   `.claude-flow/` matches `.claude-flow/x` and `app/.claude-flow/x`. The workspace guard does not
///   check or undo it, and the round checkpoints and the orchestra merges never commit it;
/// - otherwise a file, like the lock files a build rewrites (`Package.resolved`, `package-lock.json`):
///   `Package.resolved` matches `Package.resolved` and `a/Package.resolved`. A reviewer or maestro
///   that changes only these does not fail: the guard puts them back and the run gets a warning.
///   They belong to the project, so the executor's changes to them are committed as usual.
/// No wildcards; entries with `*`, `?`, `[` or `\` are dropped.
public struct IgnoredPaths: Sendable, Equatable, Codable {
    /// Lock files that builds and package managers rewrite while a reviewer only checks the work.
    public static let lockFiles = ["Package.resolved", "package-lock.json", "yarn.lock", "pnpm-lock.yaml", "Podfile.lock"]
    public static let standard = IgnoredPaths([".claude-flow/"] + lockFiles)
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

    /// True when `path` (relative to the repository, as `git status` prints it) is ignored, as a
    /// tool folder or as a file.
    public func contains(_ path: String) -> Bool {
        isToolFolder(path) || isFile(path)
    }

    /// Inside a folder entry (`.claude-flow/`): never checked, undone or committed.
    public func isToolFolder(_ path: String) -> Bool {
        let path = Self.trim(path)
        return folders.contains { entry in
            // The path is inside it, or is it (`git status` prints `.claude-flow/`).
            path.hasPrefix(entry) || path.contains("/" + entry)
                || path == String(entry.dropLast()) || path.hasSuffix("/" + entry.dropLast())
        }
    }

    /// A file entry (`Package.resolved`): a reviewer may change it without failing the review.
    public func isFile(_ path: String) -> Bool {
        let path = Self.trim(path)
        return files.contains { entry in
            path == entry || path.hasSuffix("/" + entry)
                || path.hasPrefix(entry + "/") || path.contains("/" + entry + "/")
        }
    }

    /// Folder entries, ending in `/`.
    public var folders: [String] { entries.filter { $0.hasSuffix("/") } }
    /// File entries.
    public var files: [String] { entries.filter { !$0.hasSuffix("/") } }

    /// `paths` without the tool folders (what counts as uncommitted changes).
    public func removing(from paths: [String]) -> [String] {
        paths.filter { !isToolFolder($0) }
    }

    /// Exclude pathspecs for `git add -A -- :/ <these>`, so the tool folders are never staged.
    var excludePathspecs: [String] {
        folders.flatMap { entry -> [String] in
            let name = String(entry.dropLast())
            // `**/` also matches the top level. A folder needs its contents too.
            return ["**/\(name)", "**/\(name)/**"].map { ":(top,exclude,glob)\($0)" }
        }
    }

    private static func trim(_ path: String) -> String {
        path.hasPrefix("./") ? String(path.dropFirst(2)) : path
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
