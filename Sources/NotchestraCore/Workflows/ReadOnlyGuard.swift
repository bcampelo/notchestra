import Foundation

/// Keeps a project as it was while an agent that must only read it works in an interactive session
/// (the maestro in a conversation). Same rules as the `WorkspaceGuard` of the headless reviewer and
/// maestro: `start` records the project, `check` puts back whatever changed since and records again,
/// `finish` puts it back and stops.
public actor ReadOnlyGuard {
    public struct Report: Sendable, Equatable {
        public var changes: [WorkspaceChange] = []
        /// Lock files a build rewrote; put back too, but not a violation.
        public var tolerated: [WorkspaceChange] = []
        public var movedHead = false
        public var changedIndex = false
        public var notRestored: [String] = []

        public var isClean: Bool { changes.isEmpty && !movedHead && !changedIndex }

        public init() {}

        init(_ report: WorkspaceGuard.Report) {
            changes = report.changes
            tolerated = report.tolerated
            movedHead = report.movedHead
            changedIndex = report.changedIndex
            notRestored = report.notRestored
        }
    }

    private let workspace: WorkspaceGuard
    private var snapshot: WorkspaceGuard.Snapshot?

    public init(directory: URL, ignored: IgnoredPaths = .standard, runner: AgentRunner = AgentRunner()) {
        workspace = WorkspaceGuard(git: Git(runner: runner, directory: directory), ignored: ignored)
    }

    /// Records the project. Does nothing outside a git repository (nothing to compare against).
    public func start() async throws {
        if let snapshot { try? FileManager.default.removeItem(at: snapshot.backup) }
        snapshot = try await workspace.snapshot()
    }

    /// Undoes what changed since `start` (or the last check) and keeps watching.
    public func check() async throws -> Report {
        let report = try await restore()
        snapshot = try await workspace.snapshot()
        return report
    }

    /// Undoes what changed and stops watching.
    public func finish() async throws -> Report {
        try await restore()
    }

    private func restore() async throws -> Report {
        guard let current = snapshot else { return Report() }
        snapshot = nil
        return Report(try await workspace.restore(current))
    }
}
