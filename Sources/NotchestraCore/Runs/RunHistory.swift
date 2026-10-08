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

    /// Groups runs by project folder, the project with the most recent run first.
    public static func groupByProject(_ records: [RunRecord]) -> [ProjectGroup] {
        var order: [String] = []
        var byPath: [String: [RunRecord]] = [:]
        for record in records.sorted(by: newestFirst) {
            let path = record.config.workingDirectory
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

    private static func newestFirst(_ a: RunRecord, _ b: RunRecord) -> Bool {
        a.startedAt != b.startedAt ? a.startedAt > b.startedAt : a.runId > b.runId
    }
}
