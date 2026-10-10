/// The requests the orchestra opens and the ids of their options. Channels can show any request
/// generically; these ids let the orchestra read the answer.
public enum OrchestraApprovals {
    public enum PlanOption {
        public static let approve = "approve"
        public static let cancel = "cancel"
    }

    public enum TaskOption {
        /// Try the task again with another executor.
        public static let retry = "retry"
        /// Leave the task (and what depends on it) out and go on.
        public static let skip = "skip"
        /// Stop the whole orchestra.
        public static let cancel = "cancel"
        /// Work on the task by hand in an interactive session ("Assumir", `TaskHandBack` afterwards).
        public static let takeOver = "takeOver"
    }

    public enum FinalOption {
        /// Accept the integration branch as it is.
        public static let accept = "accept"
        /// One more correction wave.
        public static let anotherWave = "wave"
        public static let cancel = "cancel"
    }

    public enum TestsOption {
        /// Go on with the tests failing (to the final review, or to the end).
        public static let proceed = "proceed"
        /// One more correction wave for the tests.
        public static let anotherWave = "wave"
        public static let cancel = "cancel"
    }

    public static func plan(orchestraId: String, score: Score) -> ApprovalRequest {
        let count = score.tasks.count
        return ApprovalRequest(
            kind: .planApproval,
            title: "Plan ready · \(count) task\(count == 1 ? "" : "s")",
            detail: score.summary.isEmpty ? score.request : score.summary,
            options: [
                .init(id: PlanOption.approve, label: "Approve", role: .primary),
                .init(id: PlanOption.cancel, label: "Cancel", role: .destructive),
            ],
            context: ["orchestraId": orchestraId]
        )
    }

    public static func taskFailed(orchestraId: String, task: ScoreTask, detail: String, canRetry: Bool) -> ApprovalRequest {
        var options: [ApprovalRequest.Option] = []
        if canRetry { options.append(.init(id: TaskOption.retry, label: "Try another agent", role: .primary)) }
        options += [
            .init(id: TaskOption.skip, label: "Skip task"),
            .init(id: TaskOption.takeOver, label: "Take over"),
            .init(id: TaskOption.cancel, label: "Cancel everything", role: .destructive),
        ]
        return ApprovalRequest(
            kind: .taskFailed, title: "Task \(task.id) failed · \(task.title)", detail: detail,
            options: options, context: ["orchestraId": orchestraId, "taskId": task.id]
        )
    }

    public static func finalReview(orchestraId: String, summary: String, canAddWave: Bool) -> ApprovalRequest {
        var options: [ApprovalRequest.Option] = [.init(id: FinalOption.accept, label: "Keep the result", role: .primary)]
        if canAddWave { options.append(.init(id: FinalOption.anotherWave, label: "One more wave")) }
        options.append(.init(id: FinalOption.cancel, label: "Cancel", role: .destructive))
        return ApprovalRequest(
            kind: .finalReviewRejected, title: "Final review did not approve", detail: summary,
            options: options, context: ["orchestraId": orchestraId]
        )
    }

    public static func testsFailed(orchestraId: String, result: TestGateResult, canAddWave: Bool) -> ApprovalRequest {
        var options: [ApprovalRequest.Option] = [.init(id: TestsOption.proceed, label: "Go on anyway", role: .primary)]
        if canAddWave { options.append(.init(id: TestsOption.anotherWave, label: "One more wave")) }
        options.append(.init(id: TestsOption.cancel, label: "Cancel", role: .destructive))
        return ApprovalRequest(
            kind: .testsFailed, title: "Tests fail on the integration branch",
            detail: result.description + (result.lastLine.map { " \($0)" } ?? ""),
            options: options, context: ["orchestraId": orchestraId]
        )
    }
}
