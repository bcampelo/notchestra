import Foundation

/// Precondition failures of a review-once run, thrown before `runStarted`.
public enum ReviewOnceError: Error, Equatable, CustomStringConvertible {
    case invalidConfig([String])
    case workingDirectoryNotFound(String)
    case notAGitRepository(String)
    case noCommits(String)
    /// No uncommitted changes, or no commits after the base.
    case nothingToReview(ReviewScope)
    case unknownCommit(String)

    public var description: String {
        switch self {
        case .invalidConfig(let problems):
            "Invalid review-once config:\n" + problems.map { "  - \($0)" }.joined(separator: "\n")
        case .workingDirectoryNotFound(let path): "Working directory not found: \(path)"
        case .notAGitRepository(let path): "\(path) is not a git repository."
        case .noCommits(let path): "\(path) has no commits yet."
        case .nothingToReview(.uncommitted): "There are no uncommitted changes to review."
        case .nothingToReview(.commits(let base)): "There are no commits after \(base) to review."
        case .unknownCommit(let base): "Commit \(base) was not found."
        }
    }
}
