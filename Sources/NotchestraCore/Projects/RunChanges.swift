/// Files changed by a run (whole run or one round), for the "Arquivos alterados" panel.
/// Reads the commits `ReviewLoop` makes on the run branch; uncommitted edits of a round in progress
/// show up once the round is committed.
public enum RunChanges {
    public enum Result: Sendable, Equatable {
        case files([ChangedFile])
        /// The run has no branch or base commit yet (it failed before the first checkpoint).
        case notStarted
        /// The round has no commit yet (still running) or never got one (the run ended before).
        case noCommit(round: Int)
        /// Git failed: folder moved, branch deleted, not a repository anymore.
        case unavailable(String)
    }

    public struct Totals: Sendable, Equatable {
        public let additions: Int
        public let deletions: Int
    }

    /// Diff of one file over the same range as `load` (whole run or one round).
    public enum DiffResult: Sendable, Equatable {
        /// May have no hunks: the file did not change in this range (or only its mode changed).
        case diff(FileDiff)
        case notStarted
        case noCommit(round: Int)
        case unavailable(String)
    }

    public static func load(record: RunRecord, round: Int?, inspector: GitInspector) async -> Result {
        switch await resolve(record: record, round: round, inspector: inspector, { from, to in
            try await inspector.changedFiles(from: from, to: to)
        }) {
        case .value(let files): .files(files)
        case .notStarted: .notStarted
        case .noCommit(let round): .noCommit(round: round)
        case .unavailable(let message): .unavailable(message)
        }
    }

    public static func diff(record: RunRecord, round: Int?, path: String, inspector: GitInspector) async -> DiffResult {
        switch await resolve(record: record, round: round, inspector: inspector, { from, to in
            try await inspector.diff(from: from, to: to, path: path)
        }) {
        case .value(let diff): .diff(diff)
        case .notStarted: .notStarted
        case .noCommit(let round): .noCommit(round: round)
        case .unavailable(let message): .unavailable(message)
        }
    }

    private enum Resolved<Value> {
        case value(Value)
        case notStarted
        case noCommit(Int)
        case unavailable(String)
    }

    /// Finds the commit range of the run or round and runs `query` on it.
    private static func resolve<Value>(
        record: RunRecord, round: Int?, inspector: GitInspector,
        _ query: (_ from: String, _ to: String) async throws -> Value
    ) async -> Resolved<Value> {
        guard let base = record.baseCommit, let branch = record.branch else { return .notStarted }
        do {
            let commits = round == nil ? [:] : try await inspector.roundCommits(base: base, branch: branch)
            guard let range = GitInspector.range(round: round, base: base, branch: branch, commits: commits) else {
                return .noCommit(round ?? 0)
            }
            return .value(try await query(range.from, range.to))
        } catch {
            return .unavailable(String(describing: error))
        }
    }

    /// Sum of added and removed lines. Binary files count as zero.
    public static func totals(_ files: [ChangedFile]) -> Totals {
        Totals(
            additions: files.reduce(0) { $0 + ($1.additions ?? 0) },
            deletions: files.reduce(0) { $0 + ($1.deletions ?? 0) }
        )
    }
}
