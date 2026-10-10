import Foundation

/// The orchestra drawn at the top of the stage (Palco): one musician per agent of this orchestra, on
/// its fixed seat (`SeatChart`), with a pose derived from the state of its tasks. Agents that play no
/// part in the score (executor or reviewer of no task) are not on the stage.
///
/// Poses, per task the agent is on:
/// - the executor working plays; the reviewer working listens, and so does the executor of a task
///   under review (it waits for the verdict);
/// - the executor of a task waiting for a decision raises its hand;
/// - the executor of a task merged less than `bowDuration` ago bows;
/// - anything else (waiting on a dependency, queued, taken over, failed, done) leaves it idle.
/// With several tasks the most urgent pose wins: hand raised, playing, listening, bowing.
public struct MusicianLayout: Sendable, Equatable {
    /// How long the bow after a merge lasts before the musician goes idle: as long as the merged
    /// tile stays green below.
    public static let bowDuration: TimeInterval = StageLayout.mergedHighlight

    public let musicians: [Musician]
    /// Lines per second of every agent together, for the maestro's baton.
    public let totalRate: Double

    public init(state: OrchestraState, stage: OrchestraStage = OrchestraStage(), catalog: [String] = [], now: Date = Date()) {
        let tiles = Dictionary(StageLayout(state: state, stage: stage, now: now).tiles.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var agents: [String] = []
        for task in state.orderedTasks {
            let progress = state.progress(of: task.id)
            for agent in [progress.executor ?? task.executor, progress.reviewer ?? task.reviewer, progress.activeAgent] {
                if let agent, !agents.contains(agent) { agents.append(agent) }
            }
        }
        let chart = SeatChart(catalog: catalog, extra: agents)

        var musicians: [Musician] = []
        var totalRate = 0.0
        for agent in agents {
            var parts: [(order: Int, part: Musician.Part)] = []
            var rate = 0.0
            for (order, task) in state.orderedTasks.enumerated() {
                let progress = state.progress(of: task.id)
                let log = stage.log(of: task.id)
                guard let pose = Self.pose(of: agent, task: task, progress: progress, tile: tiles[task.id], log: log, now: now) else { continue }
                if log.activeAgent == agent { rate += log.rate.rate(at: now) }
                let action = log.lastAction.flatMap { $0.agentId == agent ? $0.line.text : nil }
                parts.append((order, Musician.Part(
                    taskId: task.id, label: task.label, title: task.title, pose: pose,
                    lastAction: action, hasRun: progress.currentRunId != nil
                )))
            }
            let sorted = parts.sorted { a, b in
                a.part.pose.priority == b.part.pose.priority ? a.order < b.order : a.part.pose.priority < b.part.pose.priority
            }.map(\.part)
            let seat = chart.seat(of: agent) ?? 0
            totalRate += rate
            musicians.append(Musician(
                agentId: agent, seat: seat, instrument: Instrument.of(seat: seat), position: chart.position(of: seat),
                pose: sorted.first?.pose ?? .idle, parts: sorted, rate: rate, lineCount: stage.lineCount(of: agent)
            ))
        }
        self.musicians = musicians.sorted { $0.seat < $1.seat }
        self.totalRate = totalRate
    }

    public func musician(_ agentId: String) -> Musician? {
        musicians.first { $0.agentId == agentId }
    }

    /// The pose of `agent` on one task, nil when the task does not involve it now.
    static func pose(
        of agent: String, task: ScoreTask, progress: OrchestraState.TaskProgress, tile: StageTile?,
        log: OrchestraStage.TaskLog, now: Date
    ) -> Musician.Pose? {
        let executor = progress.executor ?? task.executor
        let reviewer = progress.reviewer ?? task.reviewer
        if progress.status == .merged {
            guard agent == executor, let mergedAt = log.mergedAt else { return nil }
            // A clock a moment behind the merge (the stage redraws once per second) still bows.
            return now.timeIntervalSince(mergedAt) < bowDuration ? .bowing : nil
        }
        guard let tile else { return nil }
        switch tile.status {
        case .decision:
            return agent == executor ? .handRaised : nil
        case .running, .resolvingConflict:
            return tile.activeAgent == agent ? .playing : nil
        case .reviewing:
            return agent == reviewer || agent == executor || tile.activeAgent == agent ? .listening : nil
        case .takenOver, .failed, .merged, .queued, .waiting:
            return nil
        }
    }
}
