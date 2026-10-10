import Foundation

/// Git side of an orchestra: the integration branch, one worktree per task, merges and cleanup.
///
/// The project's own checkout is never switched or changed. Everything happens in worktrees under
/// `root` (by default `Application Support/Notchestra/worktrees/<orchestraId>/`):
/// - `integration/` on `notchestra/orq-<id>`, created from the project's HEAD. Merges happen here.
/// - `<taskId>/` on `notchestra/orq-<id>-<taskId>`, created from the integration branch when the
///   task starts, so merged dependencies are included. (Git cannot have both `orq-<id>` and
///   `orq-<id>/t1` as branches, hence the dash.)
/// - `<taskId>-fix/` for a merge conflict: the task branch merged into the integration with the
///   conflict markers committed, for an agent to resolve.
///
/// Calls are serialized: git locks the repository during worktree and merge commands.
public actor WorktreeManager {
    public nonisolated let repository: URL
    public nonisolated let orchestraId: String
    public nonisolated let root: URL
    /// Tool folders (`.claude-flow/`) that the conflict commit leaves out. Task runs get the same list.
    public nonisolated let ignoredPaths: IgnoredPaths
    private let git: Git
    private var locked = false
    private var lockWaiters: [CheckedContinuation<Void, Never>] = []

    public private(set) var baseCommit: String?
    /// Task worktrees that exist now, by task id (the `-fix` ones under `<taskId>-fix`).
    public private(set) var worktrees: [String: URL] = [:]

    public init(
        repository: URL, orchestraId: String, root: URL? = nil, runner: AgentRunner = AgentRunner(),
        ignoredPaths: IgnoredPaths = .standard
    ) {
        self.repository = repository
        self.orchestraId = orchestraId
        self.ignoredPaths = ignoredPaths
        self.root = root ?? Self.defaultRoot.appendingPathComponent(orchestraId, isDirectory: true)
        git = Git(runner: runner, directory: repository)
    }

    public static var defaultRoot: URL {
        NotchestraPaths.applicationSupport.appendingPathComponent("worktrees", isDirectory: true)
    }

    public nonisolated var integrationBranch: String { "notchestra/orq-\(orchestraId)" }
    public nonisolated var integrationDirectory: URL { root.appendingPathComponent("integration", isDirectory: true) }

    public nonisolated func taskBranch(_ taskId: String) -> String { "\(integrationBranch)-\(taskId)" }
    public nonisolated func fixBranch(_ taskId: String) -> String { "\(integrationBranch)-\(taskId)-fix" }

    public enum WorktreeError: Error, Equatable, CustomStringConvertible {
        case notAGitRepository(String)
        case noCommits(String)
        case notPrepared
        case branchExists(String)

        public var description: String {
            switch self {
            case .notAGitRepository(let path): "\(path) is not a git repository."
            case .noCommits(let path): "\(path) has no commits yet. Make a first commit."
            case .notPrepared: "The integration branch was not created yet."
            case .branchExists(let branch): "Branch \(branch) already exists."
            }
        }
    }

    public enum MergeResult: Sendable, Equatable {
        /// The integration branch now points to this commit.
        case merged(commit: String)
        /// The task branch has no commits beyond the integration branch.
        case nothingToMerge
        /// Conflicting paths. The merge was aborted; the integration branch is unchanged.
        case conflict(files: [String])
    }

    // MARK: Setup

    /// Creates the integration branch from HEAD and its worktree. Returns the base commit.
    @discardableResult
    public func prepare() async throws -> String {
        try await serialized {
            guard try await git.isRepository() else { throw WorktreeError.notAGitRepository(repository.path) }
            guard let head = try await git.headCommit() else { throw WorktreeError.noCommits(repository.path) }
            if try await branchExists(integrationBranch) { throw WorktreeError.branchExists(integrationBranch) }
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            try await git.run(["worktree", "add", "-q", "-b", integrationBranch, integrationDirectory.path, head])
            setBase(head)
            return head
        }
    }

    /// Reattaches to an existing orchestra (after a restart): the integration worktree must exist.
    public func attach(baseCommit: String) {
        self.baseCommit = baseCommit
    }

    /// Current commit of the integration branch.
    public func integrationHead() async throws -> String {
        try await git.run(["rev-parse", integrationBranch])
    }

    // MARK: Tasks

    /// New worktree for the task on its own branch, from the integration branch as it is now.
    /// A previous worktree of the same task (a retry) is replaced and its branch reset.
    public func createTaskWorktree(_ taskId: String) async throws -> URL {
        try await serialized {
            guard baseCommit != nil else { throw WorktreeError.notPrepared }
            let directory = root.appendingPathComponent(taskId, isDirectory: true)
            try await removeWorktree(at: directory)
            // -B: a retry starts again from the integration branch.
            try await git.run(["worktree", "add", "-q", "-B", taskBranch(taskId), directory.path, integrationBranch])
            setWorktree(taskId, directory)
            return directory
        }
    }

    /// Merges the task branch into the integration branch (`--no-ff`, one merge commit per task).
    /// On conflict the merge is aborted and the conflicting paths are returned.
    public func merge(_ taskId: String, title: String) async throws -> MergeResult {
        try await merge(branch: taskBranch(taskId), message: "notchestra: merge \(taskId) · \(title)")
    }

    /// Worktree for resolving a conflict: from the integration branch, merges the task branch and
    /// commits the result with the conflict markers. Returns the directory and the files with
    /// conflicts. Merging this branch afterwards brings the task in, resolved.
    public func createConflictWorktree(_ taskId: String) async throws -> (directory: URL, files: [String]) {
        try await serialized {
            guard baseCommit != nil else { throw WorktreeError.notPrepared }
            let key = "\(taskId)-fix"
            let directory = root.appendingPathComponent(key, isDirectory: true)
            try await removeWorktree(at: directory)
            try await git.run(["worktree", "add", "-q", "-B", fixBranch(taskId), directory.path, integrationBranch])
            setWorktree(key, directory)
            let fix = Git(runner: git.runner, directory: directory)
            var files: [String] = []
            do {
                try await fix.run(identity(fix) + ["merge", "--no-ff", "--no-verify", "--no-edit", taskBranch(taskId)])
            } catch is ReviewLoopError {
                files = try await conflictedFiles(fix)
            }
            try await fix.addAll(ignoring: ignoredPaths)
            try await fix.run(identity(fix) + [
                "commit", "--no-verify", "-q", "--allow-empty", "-m", "notchestra: merge \(taskId) with conflicts to resolve",
            ])
            return (directory, files)
        }
    }

    // MARK: Taken over

    /// The task's worktree, while it exists.
    public func taskDirectory(_ taskId: String) -> URL? {
        worktrees[taskId]
    }

    /// Where the task branch left the integration branch: what a review of the whole task diffs against.
    public func taskBase(_ taskId: String) async throws -> String {
        try await serialized {
            try await git.run(["merge-base", integrationBranch, taskBranch(taskId)])
        }
    }

    /// Commits whatever is in the task's worktree (someone worked there by hand), without the tool
    /// folders. Returns false when there was nothing to commit.
    @discardableResult
    public func commitWorktree(_ taskId: String, message: String) async throws -> Bool {
        try await serialized {
            guard let directory = worktrees[taskId] else { throw WorktreeError.notPrepared }
            let work = Git(runner: git.runner, directory: directory)
            guard try await !work.dirtyFiles(ignoring: ignoredPaths).isEmpty else { return false }
            try await work.addAll(ignoring: ignoredPaths)
            try await work.run(identity(work) + ["commit", "--no-verify", "-q", "-m", message])
            return true
        }
    }

    /// Throws away what is not committed in the task's worktree (back to its last commit). Tool
    /// folders are left alone.
    public func discardWorktreeChanges(_ taskId: String) async throws {
        try await serialized {
            guard let directory = worktrees[taskId] else { throw WorktreeError.notPrepared }
            let work = Git(runner: git.runner, directory: directory)
            try await work.run(["reset", "--hard", "-q", "HEAD"])
            let keep = ignoredPaths.folders.flatMap { ["-e", $0] }
            try await work.run(["clean", "-fdq"] + keep)
        }
    }

    /// Merges the resolved conflict branch (see `createConflictWorktree`).
    public func mergeResolved(_ taskId: String, title: String) async throws -> MergeResult {
        try await merge(branch: fixBranch(taskId), message: "notchestra: merge \(taskId) · \(title) (conflict resolved)")
    }

    /// Diff of the whole orchestra (base to integration), for the final review.
    public func integrationDiff() async throws -> String {
        guard let baseCommit else { throw WorktreeError.notPrepared }
        return try await git.runRaw(["diff", baseCommit, integrationBranch])
    }

    /// Files changed by the orchestra so far.
    public func changedFiles() async throws -> [String] {
        guard let baseCommit else { throw WorktreeError.notPrepared }
        return try await git.run(["diff", "--name-only", baseCommit, integrationBranch])
            .split(separator: "\n").map(String.init)
    }

    // MARK: Cleanup

    /// Removes one task's worktree (the branch stays).
    public func removeTaskWorktree(_ taskId: String) async throws {
        try await serialized {
            if let directory = worktrees[taskId] {
                try await removeWorktree(at: directory)
                setWorktree(taskId, nil)
            }
        }
    }

    /// Removes every worktree of this orchestra, the integration one included. Branches stay, so
    /// the user can inspect and merge `integrationBranch`.
    public func cleanup() async throws {
        try await serialized {
            for directory in worktrees.values { try await removeWorktree(at: directory) }
            try await removeWorktree(at: integrationDirectory)
            clearWorktrees()
            try? await git.run(["worktree", "prune"])
            try? FileManager.default.removeItem(at: root)
        }
    }

    // MARK: Helpers

    private func merge(branch: String, message: String) async throws -> MergeResult {
        try await serialized {
            guard baseCommit != nil else { throw WorktreeError.notPrepared }
            let integration = Git(runner: git.runner, directory: integrationDirectory)
            let ahead = try await integration.run(["rev-list", "--count", "\(integrationBranch)..\(branch)"])
            if ahead == "0" { return .nothingToMerge }
            do {
                try await integration.run(identity(integration) + ["merge", "--no-ff", "--no-verify", "-m", message, branch])
            } catch is ReviewLoopError {
                let files = try await conflictedFiles(integration)
                try? await integration.run(["merge", "--abort"])
                if files.isEmpty { throw MergeFailure(branch: branch) }
                return .conflict(files: files)
            }
            return .merged(commit: try await integration.run(["rev-parse", "HEAD"]))
        }
    }

    struct MergeFailure: Error, CustomStringConvertible {
        let branch: String
        var description: String { "Merging \(branch) failed without conflicts (check the integration worktree)." }
    }

    private func conflictedFiles(_ git: Git) async throws -> [String] {
        try await git.run(["diff", "--name-only", "--diff-filter=U"]).split(separator: "\n").map(String.init)
    }

    private func branchExists(_ branch: String) async throws -> Bool {
        (try? await git.run(["rev-parse", "--verify", "--quiet", "refs/heads/\(branch)"])) != nil
    }

    private func removeWorktree(at directory: URL) async throws {
        if FileManager.default.fileExists(atPath: directory.path) {
            try? await git.run(["worktree", "remove", "--force", directory.path])
            try? FileManager.default.removeItem(at: directory)
        }
        try? await git.run(["worktree", "prune"])
    }

    /// A neutral identity when the repository has none, so merge commits do not fail.
    private func identity(_ git: Git) async -> [String] {
        if let email = try? await git.run(["config", "user.email"]), !email.isEmpty { return [] }
        return ["-c", "user.name=Notchestra", "-c", "user.email=notchestra@localhost"]
    }

    private func setBase(_ commit: String) { baseCommit = commit }
    private func setWorktree(_ key: String, _ url: URL?) { worktrees[key] = url }
    private func clearWorktrees() { worktrees = [:] }

    /// Runs `operation` after the previous one finished, even across suspension points (actor
    /// methods can interleave at every `await`).
    private func serialized<T: Sendable>(_ operation: () async throws -> T) async throws -> T {
        if locked {
            await withCheckedContinuation { lockWaiters.append($0) }
        } else {
            locked = true
        }
        defer {
            if lockWaiters.isEmpty { locked = false } else { lockWaiters.removeFirst().resume() }
        }
        return try await operation()
    }
}
