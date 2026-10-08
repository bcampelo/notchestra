import Foundation

/// Something the user should know about a run that is not a failure. Emitted as `RunEvent.warning`.
public enum RunWarning: Sendable, Equatable {
    /// The agent CLI refused some tool calls (the reviewer could not run a test, for example).
    case permissionDenied(agentId: String, role: AgentRole, round: Int, denials: [PermissionDenial])
    /// The executor finished the round without changing any file.
    case noChanges(round: Int)
    /// The reviewer changed the project (files, HEAD or index). Its changes were undone, except
    /// `notRestored`, and the review failed.
    case reviewerChangedFiles(agentId: String, round: Int, changes: [WorkspaceChange], movedHead: Bool, notRestored: [String])

    public var round: Int {
        switch self {
        case .permissionDenied(_, _, let round, _), .noChanges(let round), .reviewerChangedFiles(_, let round, _, _, _): round
        }
    }
}

extension RunWarning: Codable {
    private enum CodingKeys: String, CodingKey { case kind, agentId, role, round, denials, changes, movedHead, notRestored }
    private enum Kind: String, Codable { case permissionDenied, noChanges, reviewerChangedFiles }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .permissionDenied(let agentId, let role, let round, let denials):
            try c.encode(Kind.permissionDenied, forKey: .kind)
            try c.encode(agentId, forKey: .agentId)
            try c.encode(role, forKey: .role)
            try c.encode(round, forKey: .round)
            try c.encode(denials, forKey: .denials)
        case .noChanges(let round):
            try c.encode(Kind.noChanges, forKey: .kind)
            try c.encode(round, forKey: .round)
        case .reviewerChangedFiles(let agentId, let round, let changes, let movedHead, let notRestored):
            try c.encode(Kind.reviewerChangedFiles, forKey: .kind)
            try c.encode(agentId, forKey: .agentId)
            try c.encode(round, forKey: .round)
            try c.encode(changes, forKey: .changes)
            try c.encode(movedHead, forKey: .movedHead)
            try c.encode(notRestored, forKey: .notRestored)
        }
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        switch try c.decode(Kind.self, forKey: .kind) {
        case .permissionDenied:
            self = .permissionDenied(
                agentId: try c.decode(String.self, forKey: .agentId),
                role: try c.decode(AgentRole.self, forKey: .role),
                round: try c.decode(Int.self, forKey: .round),
                denials: try c.decode([PermissionDenial].self, forKey: .denials)
            )
        case .noChanges:
            self = .noChanges(round: try c.decode(Int.self, forKey: .round))
        case .reviewerChangedFiles:
            self = .reviewerChangedFiles(
                agentId: try c.decode(String.self, forKey: .agentId),
                round: try c.decode(Int.self, forKey: .round),
                changes: try c.decode([WorkspaceChange].self, forKey: .changes),
                movedHead: try c.decode(Bool.self, forKey: .movedHead),
                notRestored: try c.decode([String].self, forKey: .notRestored)
            )
        }
    }
}
