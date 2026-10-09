import Foundation

/// State of the project folder chosen in the composer: name, branch, whether it is clean, and what
/// blocks or deserves a warning before the run starts. Mirrors the preconditions of `ReviewLoop`.
public struct ProjectReadiness: Sendable, Equatable {
    public enum State: Sendable, Equatable {
        case notFound
        case notARepository
        case noCommits
        /// Uncommitted changes, including untracked files.
        case dirty(files: [String])
        case clean
    }

    /// Folder as chosen (resolved to an absolute path).
    public let path: String
    public let state: State
    /// Current branch; nil on a detached HEAD or outside a repository.
    public let branch: String?
    /// The folder is (inside) the Notchestra repository itself: the agents would change the app's code.
    public let isNotchestraRepository: Bool

    public init(path: String, state: State, branch: String? = nil, isNotchestraRepository: Bool = false) {
        self.path = path
        self.state = state
        self.branch = branch
        self.isNotchestraRepository = isNotchestraRepository
    }

    public var name: String { URL(fileURLWithPath: path).lastPathComponent }

    /// True when the state stops the run from starting.
    public var blocksStart: Bool { state != .clean }

    /// Builds the readiness from a git status (pure, so the UI rules can be tested without git).
    public init(path: String, exists: Bool, status: GitInspector.Status, isNotchestraRepository: Bool) {
        let state: State
        if !exists {
            state = .notFound
        } else if !status.isRepository {
            state = .notARepository
        } else if !status.hasCommits {
            state = .noCommits
        } else if !status.dirtyFiles.isEmpty {
            state = .dirty(files: status.dirtyFiles)
        } else {
            state = .clean
        }
        self.init(path: path, state: state, branch: status.branch, isNotchestraRepository: isNotchestraRepository)
    }

    /// Reads the folder on disk and its git state.
    /// `ignoredPaths` do not count as uncommitted changes (the run leaves them out of its commits).
    public static func check(
        _ directory: String, runner: AgentRunner = AgentRunner(), ignoredPaths: IgnoredPaths = .standard
    ) async -> ProjectReadiness {
        let url = NotchestraPaths.resolve(directory.trimmingCharacters(in: .whitespaces))
        var isDir: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue
        guard exists else { return ProjectReadiness(path: url.path, state: .notFound) }
        let status = await GitInspector(directory: url, runner: runner, ignoredPaths: ignoredPaths).status()
        let notchestra = ProjectCheck.isNotchestraRepository(url)
            || status.root.map { ProjectCheck.isNotchestraRepository(URL(fileURLWithPath: $0)) } == true
        return ProjectReadiness(path: url.path, exists: true, status: status, isNotchestraRepository: notchestra)
    }
}
