import Foundation

/// Read-only git queries for the UI: state of a project folder, files changed by a run, diff of a file.
/// Uses the same process rules as the agents (login shell PATH, null stdin, timeout).
public struct GitInspector: Sendable {
    public struct Status: Sendable, Equatable {
        public let isRepository: Bool
        /// Top folder of the repository (may be a parent of the chosen folder).
        public let root: String?
        /// Current branch; nil on a detached HEAD or outside a repository.
        public let branch: String?
        public let hasCommits: Bool
        /// Paths with uncommitted changes, including untracked files, minus the ignored tool folders.
        public let dirtyFiles: [String]

        public var isClean: Bool { isRepository && dirtyFiles.isEmpty }

        public static let notARepository = Status(isRepository: false, root: nil, branch: nil, hasCommits: false, dirtyFiles: [])

        public init(isRepository: Bool, root: String?, branch: String?, hasCommits: Bool, dirtyFiles: [String]) {
            self.isRepository = isRepository
            self.root = root
            self.branch = branch
            self.hasCommits = hasCommits
            self.dirtyFiles = dirtyFiles
        }
    }

    public let directory: URL
    /// Left out of `Status.dirtyFiles`: tool folders the runs never commit (`.claude-flow/`).
    public let ignoredPaths: IgnoredPaths
    private let git: Git

    public init(directory: URL, runner: AgentRunner = AgentRunner(), ignoredPaths: IgnoredPaths = .standard) {
        self.directory = directory
        self.ignoredPaths = ignoredPaths
        git = Git(runner: runner, directory: directory)
    }

    public func status() async -> Status {
        guard (try? await git.isRepository()) == true else { return .notARepository }
        let root = try? await git.run(["rev-parse", "--show-toplevel"])
        let branch = try? await git.run(["symbolic-ref", "--short", "-q", "HEAD"])
        let hasCommits = (try? await git.headCommit()) != nil
        let dirty = (try? await git.dirtyFiles(ignoring: ignoredPaths)) ?? []
        return Status(
            isRepository: true, root: root, branch: branch?.isEmpty == false ? branch : nil,
            hasCommits: hasCommits, dirtyFiles: dirty
        )
    }

    /// Files changed between two commits (or branch names). Renames show as one deletion plus one addition.
    public func changedFiles(from base: String, to head: String) async throws -> [ChangedFile] {
        let range = [base, head, "--"]
        let numstat = try await git.runRaw(["diff", "--numstat", "-z", "--no-renames"] + range)
        let nameStatus = try await git.runRaw(["diff", "--name-status", "-z", "--no-renames"] + range)
        return ChangedFile.parse(numstat: numstat, nameStatus: nameStatus)
    }

    /// Uncommitted changes against HEAD: staged, unstaged and untracked files, with +/- counts.
    /// Untracked files count every line as added (nil for binary files).
    public func workingChanges() async throws -> [ChangedFile] {
        let numstat = try await git.runRaw(["diff", "--numstat", "-z", "--no-renames", "HEAD", "--"])
        let nameStatus = try await git.runRaw(["diff", "--name-status", "-z", "--no-renames", "HEAD", "--"])
        var files = ChangedFile.parse(numstat: numstat, nameStatus: nameStatus)
        let untracked = try await git.runRaw(["ls-files", "--others", "--exclude-standard", "-z"])
            .split(separator: "\0", omittingEmptySubsequences: true).map(String.init)
        let root = URL(fileURLWithPath: (try? await git.run(["rev-parse", "--show-toplevel"])) ?? directory.path)
        for path in untracked {
            let lines = Self.lineCount(of: root.appendingPathComponent(path))
            files.append(ChangedFile(path: path, status: .added, additions: lines, deletions: lines.map { _ in 0 }))
        }
        return files.sorted { $0.path < $1.path }
    }

    /// Lines of a text file; nil for binary (a NUL byte in the first 8 KB) or unreadable files.
    static func lineCount(of url: URL) -> Int? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        if data.prefix(8192).contains(0) { return nil }
        let newlines = data.reduce(0) { $1 == 0x0A ? $0 + 1 : $0 }
        return newlines + (data.last.map { $0 == 0x0A ? 0 : 1 } ?? 0)
    }

    /// Latest commits of HEAD, newest first (the base commit picker of "Mandar para revisão").
    public func recentCommits(limit: Int = 30) async throws -> [CommitSummary] {
        let log = try await git.runRaw(["log", "-n", String(limit), "--format=%H%x1f%h%x1f%s%x1f%cI%x1e"])
        return CommitSummary.parse(log)
    }

    /// Unified diff of one file between two commits.
    public func diff(from base: String, to head: String, path: String) async throws -> FileDiff {
        let text = try await git.runRaw(["diff", "--no-color", "--no-renames", "--no-ext-diff", base, head, "--", path])
        return FileDiff.parse(text, path: path)
    }

    /// Commits made by `ReviewLoop` on the run branch, by round ("notchestra: round N").
    /// Lets the UI show what changed in a single round (`commit[N-1]` or base → `commit[N]`).
    public func roundCommits(base: String, branch: String) async throws -> [Int: String] {
        let log = try await git.run(["log", "--format=%H %s", "\(base)..\(branch)"])
        return Self.parseRoundCommits(log)
    }

    static func parseRoundCommits(_ log: String) -> [Int: String] {
        var commits: [Int: String] = [:]
        for line in log.split(separator: "\n") {
            let parts = line.split(separator: " ", maxSplits: 1)
            guard parts.count == 2 else { continue }
            let subject = parts[1]
            let prefix = "notchestra: round "
            guard subject.hasPrefix(prefix), let round = Int(subject.dropFirst(prefix.count)) else { continue }
            // `git log` is newest first; keep the newest commit of each round.
            if commits[round] == nil { commits[round] = String(parts[0]) }
        }
        return commits
    }

    /// Commit range of one round, or of the whole run when `round` is nil. Nil when the round has no commit.
    public static func range(
        round: Int?, base: String, branch: String, commits: [Int: String]
    ) -> (from: String, to: String)? {
        guard let round else { return (base, branch) }
        guard let to = commits[round] else { return nil }
        let from = round == 1 ? base : (commits[round - 1] ?? base)
        return (from, to)
    }
}
