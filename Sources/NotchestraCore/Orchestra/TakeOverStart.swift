import Foundation

/// How the interactive session of a taken over task ("Assumir") starts: the task's executor in its
/// worktree, continuing the executor's own conversation when the CLI allows it
/// (`AgentConversation.resumeArguments`), otherwise a new session whose first message sums up the
/// task and the last verdict.
public enum TakeOverStart {
    /// `executorOutput` is the raw output of the executor's last call in the task (stream-json),
    /// where Claude and agy print the conversation id.
    public static func make(
        agent: AgentDefinition, task: ScoreTask, directory: String, verdict: Verdict?, executorOutput: String?
    ) -> InteractiveStart {
        let cli = AgentConversation.of(agent)
        let id = executorOutput.flatMap { cli.conversationId(inRawOutput: $0) }
        if let resume = cli.resumeArguments(conversationId: id) {
            return InteractiveStart(arguments: resume, resumes: true)
        }
        let message = briefing(task: task, directory: directory, verdict: verdict)
        if let arguments = cli.firstMessageArguments(message) {
            return InteractiveStart(arguments: arguments)
        }
        return InteractiveStart(typedMessage: message)
    }

    /// First message of a new session: the task, its criteria and what the reviewer said last.
    public static func briefing(task: ScoreTask, directory: String, verdict: Verdict?) -> String {
        var lines = [
            "The user took this task over from an orchestra of agents and will work on it with you here: \(directory)",
            "Task \(task.id): \(task.title)",
        ]
        if !task.description.isEmpty { lines.append(task.description) }
        if !task.criteria.isEmpty {
            lines.append("Acceptance criteria:")
            lines += task.criteria.map { "- \($0)" }
        }
        if let verdict {
            lines.append("Last review (\(verdict.approved ? "approved" : "rejected")): \(verdict.summary)")
            lines += verdict.issues.map { issue in
                "- [\(issue.severity.rawValue)] \(issue.description)" + (issue.file.map { " (\($0))" } ?? "")
            }
        }
        lines.append("Wait for the user's instructions. Do not commit: Notchestra commits the folder when the session closes.")
        return lines.joined(separator: "\n")
    }
}
