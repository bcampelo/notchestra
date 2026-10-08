/// Precondition failures of an orchestra, thrown before `.started`. Nothing is created.
public enum OrchestraError: Error, Equatable, CustomStringConvertible {
    case invalidConfig([String])
    case workingDirectoryNotFound(String)
    case notAGitRepository(String)
    case noCommits(String)
    case noMaestro
    case unknownAgent(String)

    public var description: String {
        switch self {
        case .invalidConfig(let problems): "Invalid orchestra:\n" + problems.map { "  - \($0)" }.joined(separator: "\n")
        case .workingDirectoryNotFound(let path): "Working directory not found: \(path)"
        case .notAGitRepository(let path): "\(path) is not a git repository."
        case .noCommits(let path): "\(path) has no commits yet. Make a first commit."
        case .noMaestro: "No maestro available. Check routing.json (maestro) and agents.json."
        case .unknownAgent(let id): "Unknown agent '\(id)'."
        }
    }
}
