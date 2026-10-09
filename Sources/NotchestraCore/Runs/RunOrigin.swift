import Foundation

/// Where a run came from when it is a task of an orchestra. The run itself works in a worktree
/// (`worktrees/<orchestraId>/t2`), but it belongs to the project the orchestra was started on.
public struct RunOrigin: Codable, Sendable, Equatable {
    public let orchestraId: String
    /// Task of the score (`t2`).
    public let taskId: String
    /// Absolute folder of the project the orchestra runs on.
    public let projectPath: String

    public init(orchestraId: String, taskId: String, projectPath: String) {
        self.orchestraId = orchestraId
        self.taskId = taskId
        self.projectPath = projectPath
    }

    // MARK: Runs recorded before `RunRecord.orchestra`

    /// Orchestra and task of a run recorded before the field existed, from its own fields: the worktree
    /// folder is `<worktrees>/<orchestraId>/<task>` (or `<task>-fix`) and the branch is
    /// `notchestra/orq-<orchestraId>-<task>`. Nil for a run that is not an orchestra task.
    static func taskOf(_ record: RunRecord) -> (orchestraId: String, taskId: String)? {
        let worktree = URL(fileURLWithPath: record.config.workingDirectory)
        let orchestraId = worktree.deletingLastPathComponent().lastPathComponent
        var taskId = worktree.lastPathComponent
        if taskId.hasSuffix("-fix") { taskId.removeLast(4) }
        guard !orchestraId.isEmpty, !taskId.isEmpty,
              record.branch == "notchestra/orq-\(orchestraId)-\(taskId)" || record.config.branch == "notchestra/orq-\(orchestraId)-\(taskId)"
        else { return nil }
        return (orchestraId, taskId)
    }

    /// Origin from `orchestra.json`, which lists the run under its task. Cheap: one file read.
    static func recovered(for record: RunRecord, orchestras: OrchestraStore) -> RunOrigin? {
        let worktree = URL(fileURLWithPath: record.config.workingDirectory)
        let orchestraId = worktree.deletingLastPathComponent().lastPathComponent
        guard !orchestraId.isEmpty, let orchestra = try? orchestras.record(id: orchestraId),
              let taskId = orchestra.tasks.first(where: { $0.value.runIds.contains(record.runId) })?.key
        else { return nil }
        let project = NotchestraPaths.resolve(orchestra.config.workingDirectory).path
        return RunOrigin(orchestraId: orchestraId, taskId: taskId, projectPath: project)
    }

    /// Origin of a task run whose `orchestra.json` is gone: the project is the one, among `candidates`,
    /// that has the run's base commit. Nil when none has it.
    static func recovered(
        for record: RunRecord, candidates: [String], hasCommit: (_ project: String, _ commit: String) -> Bool
    ) -> RunOrigin? {
        guard let task = taskOf(record), let commit = record.baseCommit,
              let project = candidates.first(where: { hasCommit($0, commit) })
        else { return nil }
        return RunOrigin(orchestraId: task.orchestraId, taskId: task.taskId, projectPath: project)
    }

    /// `git cat-file -e <commit>^{commit}` in the project. False when git is missing or fails.
    static func gitHasCommit(project: String, commit: String) -> Bool {
        guard FileManager.default.fileExists(atPath: project) else { return false }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        process.arguments = ["-C", project, "cat-file", "-e", "\(commit)^{commit}"]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return false }
        process.waitUntilExit()
        return process.terminationStatus == 0
    }
}
