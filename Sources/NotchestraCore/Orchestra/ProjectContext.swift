import Foundation

/// What the maestro sees of the project: the file list and the start of README and AGENTS.md.
public struct ProjectContext: Sendable, Equatable {
    public static let maxFiles = 300
    public static let maxDocumentCharacters = 4_000

    public var files: [String]
    /// Files left out of `files` because of `maxFiles`.
    public var omittedFiles: Int
    /// File name and the start of its text (README.md, AGENTS.md or CLAUDE.md).
    public var documents: [(name: String, text: String)]

    public init(files: [String], omittedFiles: Int = 0, documents: [(name: String, text: String)] = []) {
        self.files = files
        self.omittedFiles = omittedFiles
        self.documents = documents
    }

    public static func == (lhs: ProjectContext, rhs: ProjectContext) -> Bool {
        lhs.files == rhs.files && lhs.omittedFiles == rhs.omittedFiles
            && lhs.documents.map(\.name) == rhs.documents.map(\.name)
            && lhs.documents.map(\.text) == rhs.documents.map(\.text)
    }

    /// Tracked files from `git ls-files` and the guides in the repository root.
    public static func gather(directory: URL, runner: AgentRunner = AgentRunner()) async throws -> ProjectContext {
        let git = Git(runner: runner, directory: directory)
        let all = try await git.runRaw(["ls-files", "-z"]).split(separator: "\0").map(String.init)
        var documents: [(String, String)] = []
        for name in ["README.md", "AGENTS.md", "CLAUDE.md"] {
            let url = directory.appendingPathComponent(name)
            guard let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            // CLAUDE.md usually only points to AGENTS.md; skip it when AGENTS.md is there.
            if name == "CLAUDE.md", documents.contains(where: { $0.0 == "AGENTS.md" }) { continue }
            documents.append((name, String(trimmed.prefix(maxDocumentCharacters))))
        }
        return ProjectContext(
            files: Array(all.prefix(maxFiles)), omittedFiles: max(0, all.count - maxFiles), documents: documents
        )
    }
}
