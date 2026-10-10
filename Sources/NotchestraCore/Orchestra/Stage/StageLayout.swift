import Foundation

/// What the stage (Palco) draws: the tiles in their order (needs a decision, taken over, running,
/// reviewing, waiting on a dependency) and the finished tasks of the "Concluídas" strip. Plan order inside each
/// group.
public struct StageLayout: Sendable, Equatable {
    /// A merged task stays on the stage with a green outline this long, then becomes a chip.
    public static let mergedHighlight: TimeInterval = 2

    public let tiles: [StageTile]
    public let done: [StageChip]

    public init(state: OrchestraState, stage: OrchestraStage = OrchestraStage(), now: Date = Date()) {
        var tiles: [StageTile] = []
        var done: [StageChip] = []
        for task in state.orderedTasks {
            let progress = state.progress(of: task.id)
            let log = stage.log(of: task.id)
            let status: StageTile.Status
            switch progress.status {
            case .waitingDecision:
                status = .decision
            case .takenOver:
                status = .takenOver
            case .running, .resolvingConflict:
                if let outcome = progress.lastOutcome, outcome != .approved {
                    status = .failed
                } else if progress.activeAgent != nil, progress.activeRole == .reviewer {
                    status = .reviewing
                } else {
                    status = progress.status == .resolvingConflict ? .resolvingConflict : .running
                }
            case .merged:
                if let mergedAt = log.mergedAt, now.timeIntervalSince(mergedAt) < Self.mergedHighlight {
                    status = .merged
                } else {
                    done.append(StageChip(task: task, status: .merged, commit: progress.commit))
                    continue
                }
            case .skipped:
                done.append(StageChip(task: task, status: .skipped, commit: nil))
                continue
            case .cancelled:
                if progress.detail != nil || Self.isFailure(progress.lastOutcome) {
                    status = .failed
                } else {
                    done.append(StageChip(task: task, status: .cancelled, commit: nil))
                    continue
                }
            case .pending:
                let waiting = task.dependsOn.filter { !state.progress(of: $0).status.isDone }
                status = waiting.isEmpty ? .queued : .waiting(on: waiting)
            }
            tiles.append(StageTile(
                task: task, status: status,
                executor: progress.executor ?? task.executor, reviewer: progress.reviewer ?? task.reviewer,
                activeAgent: status.isActive ? (progress.activeAgent ?? progress.executor ?? task.executor) : nil,
                round: progress.round, maxRounds: progress.maxRounds, attempt: progress.attempt,
                pips: Self.pips(progress: progress, verdicts: log.verdicts, isActive: status.isActive),
                detail: progress.detail,
                verdictSummary: progress.lastVerdict?.summary,
                issue: Self.mainIssue(progress.lastVerdict)
            ))
        }
        // Stable: plan order inside each group.
        self.tiles = tiles.enumerated().sorted { a, b in
            a.element.status.order == b.element.status.order ? a.offset < b.offset : a.element.status.order < b.element.status.order
        }.map(\.element)
        self.done = done
    }

    /// Columns of the stage grid for a width: 3 when every tile gets at least `minTileWidth`, 2 below.
    public static func columns(width: Double, minTileWidth: Double = 300, spacing: Double = 12) -> Int {
        width >= 3 * minTileWidth + 2 * spacing ? 3 : 2
    }

    /// One pip per round: approved, rejected, the one playing now and the ones left. Rounds before the
    /// current one were rejected (a run only goes on after a rejection) unless a verdict says otherwise.
    static func pips(progress: OrchestraState.TaskProgress, verdicts: [Int: Bool], isActive: Bool) -> [RoundPip] {
        guard progress.maxRounds > 0 else { return [] }
        return (1...progress.maxRounds).map { round in
            if let approved = verdicts[round] { return approved ? .approved : .rejected }
            if round < progress.round { return .rejected }
            if round == progress.round {
                if progress.status == .merged { return .approved }
                if let verdict = progress.lastVerdict, !isActive { return verdict.approved ? .approved : .rejected }
                return isActive ? .current : .upcoming
            }
            return .upcoming
        }
    }

    private static func isFailure(_ outcome: RunOutcome?) -> Bool {
        guard let outcome else { return false }
        return outcome != .approved && outcome != .cancelled
    }

    private static func mainIssue(_ verdict: Verdict?) -> Verdict.Issue? {
        guard let verdict, !verdict.approved else { return nil }
        let rank: [Verdict.Severity: Int] = [.high: 0, .medium: 1, .low: 2]
        return verdict.issues.enumerated().min { a, b in
            let ra = rank[a.element.severity] ?? 3, rb = rank[b.element.severity] ?? 3
            return ra == rb ? a.offset < b.offset : ra < rb
        }?.element
    }
}
