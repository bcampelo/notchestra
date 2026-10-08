import Foundation

/// What a single review looks at.
public enum ReviewScope: Codable, Sendable, Equatable, Hashable {
    /// Uncommitted changes (staged, unstaged and untracked files) against HEAD.
    case uncommitted
    /// Commits made after `base` (a commit hash or any name git understands), up to HEAD.
    case commits(since: String)

    private enum CodingKeys: String, CodingKey { case kind, base }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        switch try c.decode(String.self, forKey: .kind) {
        case "commits": self = .commits(since: try c.decode(String.self, forKey: .base))
        default: self = .uncommitted
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .uncommitted:
            try c.encode("uncommitted", forKey: .kind)
        case .commits(let base):
            try c.encode("commits", forKey: .kind)
            try c.encode(base, forKey: .base)
        }
    }
}
