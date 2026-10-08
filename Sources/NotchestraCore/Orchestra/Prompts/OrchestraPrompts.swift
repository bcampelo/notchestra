/// Task texts the orchestra gives to each review-loop.
public enum OrchestraPrompts {
    /// The task for the executor (and the reviewer), with the overall request as context.
    public static func task(_ task: ScoreTask, in score: Score) -> String {
        var parts = [task.prompt]
        let others = score.tasks.filter { $0.id != task.id }.map { "- \($0.id): \($0.title)" }
        var context = [
            "Context: this task (\(task.id)) is one part of a larger request that other agents are working on in parallel.",
            "Request: \(score.request)",
        ]
        if !others.isEmpty {
            context += ["Other tasks (do not do them):"] + others
        }
        context.append("Do only this task and commit nothing yourself; the Notchestra commits your changes.")
        parts.append(context.joined(separator: "\n"))
        return parts.joined(separator: "\n\n")
    }

    /// The task for the agent that resolves a merge conflict.
    public static func resolveConflict(_ task: ScoreTask, files: [String]) -> String {
        [
            "Resolve the git merge conflicts left in this working directory.",
            "The branch of task \(task.id) (\(task.title)) was merged into the integration branch and these files have conflict markers:",
            files.map { "- \($0)" }.joined(separator: "\n"),
            "Keep the intent of both sides: what the integration branch already had and what the task added.",
            "Task \(task.id) was:",
            task.prompt,
        ].joined(separator: "\n")
    }

    public static func conflictCriteria(_ task: ScoreTask) -> [String] {
        ["No conflict markers (<<<<<<<, =======, >>>>>>>) are left in any file.",
         "The changes of both sides are kept and work together."] + task.criteria
    }
}
