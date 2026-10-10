import Foundation
import NotchestraCore
import Observation

/// "Assumir": the interactive session working in a task's worktree, and what to do with it once the
/// session closes (`TaskHandBack`).
@MainActor
@Observable
final class TakeOverSession {
    let orchestraId: String
    let task: ScoreTask
    let agentId: String
    /// The session continues the executor's own conversation.
    let resumes: Bool
    let lastVerdict: Verdict?
    private(set) var choice: TaskHandBack?

    /// Sends the choice to the orchestra.
    @ObservationIgnored var onChoice: ((TaskHandBack) -> Void)?

    init(orchestraId: String, task: ScoreTask, agentId: String, resumes: Bool, lastVerdict: Verdict?) {
        self.orchestraId = orchestraId
        self.task = task
        self.agentId = agentId
        self.resumes = resumes
        self.lastVerdict = lastVerdict
    }

    var taskId: String { task.id }

    func choose(_ choice: TaskHandBack) {
        guard self.choice == nil else { return }
        self.choice = choice
        onChoice?(choice)
    }
}
