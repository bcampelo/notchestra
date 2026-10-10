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
    /// The reviewer changed only files of `IgnoredPaths` (lock files a build rewrote). They were put
    /// back and the review went on.
    case reviewerChangedIgnoredFiles(agentId: String, round: Int, changes: [WorkspaceChange])
    /// The agent CLI failed with a service error (`TransientAgentError`); the same call ran again
    /// after a wait. `attempt` is the call that is about to run (2 or 3).
    case agentRetried(agentId: String, role: AgentRole, round: Int, attempt: Int, reason: String)

    public var round: Int {
        switch self {
        case .permissionDenied(_, _, let round, _), .noChanges(let round), .reviewerChangedFiles(_, let round, _, _, _),
             .reviewerChangedIgnoredFiles(_, let round, _), .agentRetried(_, _, let round, _, _): round
        }
    }
}

extension RunWarning: Codable {
    private enum CodingKeys: String, CodingKey {
        case kind, agentId, role, round, denials, changes, movedHead, notRestored, attempt, reason
    }
    private enum Kind: String, Codable { case permissionDenied, noChanges, reviewerChangedFiles, reviewerChangedIgnoredFiles, agentRetried }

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
        case .reviewerChangedIgnoredFiles(let agentId, let round, let changes):
            try c.encode(Kind.reviewerChangedIgnoredFiles, forKey: .kind)
            try c.encode(agentId, forKey: .agentId)
            try c.encode(round, forKey: .round)
            try c.encode(changes, forKey: .changes)
        case .agentRetried(let agentId, let role, let round, let attempt, let reason):
            try c.encode(Kind.agentRetried, forKey: .kind)
            try c.encode(agentId, forKey: .agentId)
            try c.encode(role, forKey: .role)
            try c.encode(round, forKey: .round)
            try c.encode(attempt, forKey: .attempt)
            try c.encode(reason, forKey: .reason)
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
        case .reviewerChangedIgnoredFiles:
            self = .reviewerChangedIgnoredFiles(
                agentId: try c.decode(String.self, forKey: .agentId),
                round: try c.decode(Int.self, forKey: .round),
                changes: try c.decode([WorkspaceChange].self, forKey: .changes)
            )
        case .agentRetried:
            self = .agentRetried(
                agentId: try c.decode(String.self, forKey: .agentId),
                role: try c.decode(AgentRole.self, forKey: .role),
                round: try c.decode(Int.self, forKey: .round),
                attempt: try c.decode(Int.self, forKey: .attempt),
                reason: try c.decode(String.self, forKey: .reason)
            )
        }
    }
}
