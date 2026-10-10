import Foundation

/// What happens to a task someone took over ("Assumir") once its interactive session closes.
public enum TaskHandBack: String, Codable, Sendable, CaseIterable {
    /// "Mandar para revisão": commit the worktree and go on with the review-loop from there, starting
    /// with the reviewer (a rejection goes back to the task's executor, as usual).
    case review
    /// "Marcar como pronta": commit the worktree and merge it like an approved task.
    case done
    /// "Descartar mudanças": throw away what is not committed in the worktree (back to the agent's
    /// last checkpoint) and give the task back to its executor.
    case discard
}
