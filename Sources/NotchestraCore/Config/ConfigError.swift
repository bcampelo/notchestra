import Foundation

public enum ConfigError: Error, Equatable, CustomStringConvertible {
    case unreadable(path: String, reason: String)
    case invalidJSON(path: String, reason: String)
    case invalid(path: String, problems: [String])
    case unknownAgent(String, available: [String])
    case unwritable(path: String, reason: String)

    public var description: String {
        switch self {
        case .unreadable(let path, let reason):
            "Could not read \(path): \(reason)"
        case .invalidJSON(let path, let reason):
            "\(path) is not valid: \(reason)"
        case .invalid(let path, let problems):
            "\(path) has problems:\n" + problems.map { "  - \($0)" }.joined(separator: "\n")
        case .unknownAgent(let id, let available):
            "Unknown agent '\(id)'. Available: \(available.joined(separator: ", "))"
        case .unwritable(let path, let reason):
            "Could not write \(path): \(reason)"
        }
    }
}
