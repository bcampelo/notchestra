import Foundation

/// The lean approval screen: at the top the total estimated cost, the number of agents and the
/// estimated time; then one row per task with a short title, the executor and its cost. The details
/// of each row (criteria, why, reason, dependencies) come from the task itself.
public struct PlanOverview: Sendable, Equatable {
    public struct Row: Sendable, Equatable, Identifiable {
        public var id: String
        /// "T3 · UI".
        public var label: String
        /// The title cut to one short line (`PlanOverview.shortTitle`).
        public var title: String
        public var executor: String?
        public var reviewer: String?
        /// Estimated dollars of the task (executor and reviewer), nil without a price.
        public var costUSD: Double?
        /// Minutes of the task alone (`PlanDuration.minutes(for:speed:)`).
        public var minutes: Double
    }

    public var rows: [Row]
    /// Total estimated dollars, nil when no task has a price.
    public var estimatedUSD: Double?
    /// Different agents playing (executors and reviewers).
    public var agentCount: Int
    public var duration: PlanDuration

    public init(score: Score, maxParallel: Int, speed: (String) -> Double? = { _ in nil }) {
        let duration = PlanDuration(score: score, maxParallel: maxParallel, speed: speed)
        let summary = CostSummary.estimate(of: score)
        var agents: Set<String> = []
        for task in score.tasks {
            if let executor = task.executor { agents.insert(executor) }
            if let reviewer = task.reviewer { agents.insert(reviewer) }
        }
        rows = score.tasks.map { task in
            Row(
                id: task.id, label: task.label, title: Self.shortTitle(task.title), executor: task.executor,
                reviewer: task.reviewer, costUSD: task.estimate?.costUSD, minutes: duration.taskMinutes[task.id] ?? 0
            )
        }
        estimatedUSD = summary.estimatedUSD
        agentCount = agents.count
        self.duration = duration
    }

    /// Longest title kept whole on a row.
    public static let titleLimit = 60

    /// The title on one line, cut at a word before `limit` characters with "…".
    public static func shortTitle(_ title: String, limit: Int = titleLimit) -> String {
        let line = title.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard line.count > limit else { return line }
        let cut = line.prefix(limit)
        let head = cut.lastIndex(of: " ").map { cut[..<$0] } ?? cut
        return head.trimmingCharacters(in: .punctuationCharacters.union(.whitespaces)) + "…"
    }
}
