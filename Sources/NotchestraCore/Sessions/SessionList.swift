import Foundation

/// Open sessions in the order they were opened (the sidebar order).
public struct SessionList: Sendable, Equatable {
    public private(set) var sessions: [TerminalSession]

    public init(_ sessions: [TerminalSession] = []) {
        self.sessions = sessions
    }

    public subscript(id: UUID) -> TerminalSession? {
        sessions.first { $0.id == id }
    }

    public var isEmpty: Bool { sessions.isEmpty }

    /// Sessions whose process is still there (quitting asks before killing them).
    public var alive: [TerminalSession] { sessions.filter(\.isAlive) }

    public mutating func add(_ session: TerminalSession) {
        sessions.append(session)
    }

    /// Applies `change` to the session with `id`. Does nothing for a closed session.
    public mutating func update(_ id: UUID, _ change: (inout TerminalSession) -> Void) {
        guard let index = sessions.firstIndex(where: { $0.id == id }) else { return }
        change(&sessions[index])
    }

    /// Removes the session from the list. Returns the one to select next: the one below, or above
    /// when it was the last.
    @discardableResult
    public mutating func remove(_ id: UUID) -> UUID? {
        guard let index = sessions.firstIndex(where: { $0.id == id }) else { return nil }
        sessions.remove(at: index)
        guard !sessions.isEmpty else { return nil }
        return sessions[min(index, sessions.count - 1)].id
    }

    /// Sessions of the same agent in the same folder get a number in the sidebar ("Claude Code 2").
    public func displayName(of session: TerminalSession) -> String {
        let same = sessions.filter { $0.agentId == session.agentId && $0.workingDirectory == session.workingDirectory }
        guard same.count > 1, let position = same.firstIndex(where: { $0.id == session.id }), position > 0 else {
            return session.agentName
        }
        return "\(session.agentName) \(position + 1)"
    }
}
