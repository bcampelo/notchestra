/// Where a run lives, for the detail header and its "Abrir pasta" and "Terminal" buttons.
///
/// An orchestra task works in a worktree that is removed when the orchestra ends, so its folder is the
/// orchestra's project and its branch the task's branch (`notchestra/orq-<id>-t2`), which stays.
public struct RunLocation: Sendable, Equatable {
    /// Absolute folder shown and opened: the project, never the worktree of a task.
    public let folder: String
    /// Project name (`site-pessoal`).
    public let projectName: String
    /// Branch with the round commits. Nil before the run created it.
    public let branch: String?
    /// First 7 characters of the base commit.
    public let base: String?
    /// Task of an orchestra (`T2`). Nil for a single run.
    public let taskLabel: String?

    public init(record: RunRecord) {
        folder = record.projectPath
        projectName = record.projectName
        branch = record.branch ?? record.config.branch
        base = record.baseCommit.map { String($0.prefix(7)) }
        taskLabel = record.orchestra.map { $0.taskId.uppercased() }
    }

    /// `4f2a91c → notchestra/20261008-2102`, or just the branch without a base. Nil without a branch.
    public var branchLine: String? {
        guard let branch else { return nil }
        guard let base else { return branch }
        return "\(base) → \(branch)"
    }
}
