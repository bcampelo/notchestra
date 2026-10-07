import Foundation

/// Precondition failures of a review loop. Thrown before `runStarted`, except `gitFailed`,
/// which can also happen mid-run (the run is then saved with `detail` and no outcome).
public enum ReviewLoopError: Error, Equatable, CustomStringConvertible {
    case invalidConfig([String])
    case workingDirectoryNotFound(String)
    case notAGitRepository(String)
    case noCommits(String)
    case dirtyWorkingTree(String, files: [String])
    case gitFailed(command: String, output: String)

    public var description: String {
        switch self {
        case .invalidConfig(let problems):
            "Invalid review-loop config:\n" + problems.map { "  - \($0)" }.joined(separator: "\n")
        case .workingDirectoryNotFound(let path):
            "Working directory not found: \(path)"
        case .notAGitRepository(let path):
            "\(path) is not a git repository. Run `git init` and commit, or disable gitCheckpoints."
        case .noCommits(let path):
            "\(path) has no commits yet. Make a first commit so the reviewer has a base to diff against."
        case .dirtyWorkingTree(let path, let files):
            "\(path) has uncommitted changes. Commit or stash them first:\n"
                + files.prefix(10).map { "  \($0)" }.joined(separator: "\n")
                + (files.count > 10 ? "\n  ... and \(files.count - 10) more" : "")
        case .gitFailed(let command, let output):
            "`\(command)` failed: \(output)"
        }
    }
}
