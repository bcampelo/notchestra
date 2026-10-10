import Foundation

/// A task of an orchestra whose log is open in a window of its own ("Abrir terminal"). The window
/// follows the task, not one run: a retry with another agent starts a new run and the window moves
/// to it. Opening the same task again brings its window forward.
public struct TaskTerminalTarget: Codable, Sendable, Hashable {
    public var orchestraId: String
    public var taskId: String

    public init(orchestraId: String, taskId: String) {
        self.orchestraId = orchestraId
        self.taskId = taskId
    }

    /// The run to show now: the task's last run in the state, else in the record on disk.
    public func runId(state: OrchestraState?, record: OrchestraRecord? = nil) -> String? {
        if let id = state?.progress(of: taskId).currentRunId { return id }
        return record?.tasks[taskId]?.runIds.last
    }

    /// Window title: "T3 · UI · Telas de login e perfil".
    public func title(task: ScoreTask?) -> String {
        guard let task else { return taskId.uppercased() }
        let title = task.title.trimmingCharacters(in: .whitespacesAndNewlines)
        return title.isEmpty ? task.label : "\(task.label) · \(title)"
    }
}
