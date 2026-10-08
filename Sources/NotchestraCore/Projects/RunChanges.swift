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

    public static func load(record: RunRecord, round: Int?, inspector: GitInspector) async -> Result {
        guard let base = record.baseCommit, let branch = record.branch else { return .notStarted }
        do {
            let commits = round == nil ? [:] : try await inspector.roundCommits(base: base, branch: branch)
            guard let range = GitInspector.range(round: round, base: base, branch: branch, commits: commits) else {
                return .noCommit(round: round ?? 0)
            }
            return .files(try await inspector.changedFiles(from: range.from, to: range.to))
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
