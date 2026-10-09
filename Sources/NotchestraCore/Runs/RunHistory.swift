import Foundation

/// Groupings of past runs for the sidebar and the run list.
public enum RunHistory {
    public struct ProjectGroup: Sendable, Equatable, Identifiable {
        /// Absolute folder of the project.
        public let path: String
        /// Folder name. Two projects with the same folder name keep separate groups (different paths).
        public let name: String
        /// Newest first.
        public let runs: [RunRecord]

        public var id: String { path }
    }

    /// Groups runs by project folder, the project with the most recent run first. Orchestra tasks count
    /// in the orchestra's project, not in their worktree.
    public static func groupByProject(_ records: [RunRecord]) -> [ProjectGroup] {
        var order: [String] = []
        var byPath: [String: [RunRecord]] = [:]
        for record in records.sorted(by: newestFirst) {
            let path = record.projectPath
            if byPath[path] == nil { order.append(path) }
            byPath[path, default: []].append(record)
        }
        return order.map { path in
            ProjectGroup(path: path, name: URL(fileURLWithPath: path).lastPathComponent, runs: byPath[path] ?? [])
        }
    }

    /// Runs not closed yet, newest first.
    public static func open(_ records: [RunRecord]) -> [RunRecord] {
        records.filter(\.isOpen).sorted(by: newestFirst)
    }

    /// How long an open run can stay silent before it counts as interrupted. Longer than the default
    /// executor timeout (30 min), since a working agent can print nothing for a long time.
    public static let staleAfter: TimeInterval = 35 * 60

    /// Where a run stands for the list, without knowing which process runs it.
    public enum Status: Sendable, Equatable {
        /// Open and with recent activity (here or in another process, like the CLI).
        case running
        /// Open but silent for longer than `staleAfter`: the app or CLI was killed.
        case interrupted
        case finished(RunOutcome)
        /// Closed without outcome: infrastructure error (git, disk). Reason in `detail`.
        case failed
    }

    /// - Parameter lastActivity: last write to the run folder (`RunStore.lastActivity`).
    public static func status(of record: RunRecord, lastActivity: Date?, now: Date = Date()) -> Status {
        if let outcome = record.outcome { return .finished(outcome) }
        if record.finishedAt != nil { return .failed }
        let last = max(lastActivity ?? record.startedAt, record.startedAt)
        return now.timeIntervalSince(last) > staleAfter ? .interrupted : .running
    }

    private static func newestFirst(_ a: RunRecord, _ b: RunRecord) -> Bool {
        a.startedAt != b.startedAt ? a.startedAt > b.startedAt : a.runId > b.runId
    }
}
