import Foundation

/// Everything the run detail screen shows: summary state, full transcript, per-round progress and warnings.
/// Built the same way for the live run (events as they arrive) and for past runs (`RunStore.detail`).
public struct RunDetail: Sendable, Equatable {
    /// Contents of `run.json`: config (task, folder, agents), branch and base commit.
    /// Nil for a live run until it is read from disk after `runStarted`.
    public var record: RunRecord?
    public private(set) var state: RunState
    public private(set) var transcript = RunTranscript()
    public private(set) var rounds: [RoundProgress] = []
    public private(set) var warnings: [RunWarning] = []
    /// Every agent call with what it used, in order (`RunEvent.agentUsage`).
    public private(set) var calls: [AgentCall] = []

    public init(record: RunRecord? = nil, outputLimit: Int = 5) {
        self.record = record
        state = RunState(outputLimit: outputLimit)
    }

    public var runId: String? { state.runId ?? record?.runId }

    // MARK: Updates

    /// Start requested (live run), before the workflow emits anything.
    public mutating func start(at date: Date = Date()) {
        self = RunDetail(outputLimit: state.outputLimit)
        state.start(at: date)
    }

    public mutating func apply(_ event: RunEvent, at date: Date = Date()) {
        state.apply(event, at: date)
        transcript.apply(event, at: date)
        switch event {
        case .roundStarted(let round, _):
            if !rounds.contains(where: { $0.round == round }) { rounds.append(RoundProgress(round: round)) }
        case .agentStarted(_, let role):
            updateCurrentRound { $0.set(role, .running) }
        case .agentFinished(let agentId, let exitCode, _):
            // The transcript already closed the segment; the same agent can be executor and reviewer.
            guard let role = transcript.segments.last(where: { $0.agentId == agentId })?.role else { return }
            updateCurrentRound { $0.set(role, exitCode == 0 ? .succeeded : .failed) }
        case .verdict(let round, let verdict):
            update(round: round) {
                $0.verdict = verdict
                $0.reviewer = verdict.approved ? .approved : .rejected
            }
        case .warning(let warning):
            warnings.append(warning)
            update(round: warning.round) { $0.warnings.append(warning) }
        case .runFinished(let outcome):
            updateCurrentRound { round in
                switch outcome {
                case .executorFailed: round.executor = .failed
                case .reviewerFailed, .invalidVerdict: round.reviewer = .failed
                case .cancelled:
                    for role in [AgentRole.executor, .reviewer] where round.step(role) == .running {
                        round.set(role, .cancelled)
                    }
                case .approved, .maxRoundsReached:
                    break
                }
            }
        case .agentUsage(let call):
            calls.append(call)
        case .runStarted, .agentOutput:
            break
        }
    }

    /// Tokens and dollars of the run so far.
    public var usage: CallTotals { CallTotals(calls) }

    /// The workflow threw (precondition or infrastructure error).
    public mutating func fail(_ message: String, at date: Date = Date()) {
        state.fail(message, at: date)
        transcript.stopAll()
        updateCurrentRound { round in
            for role in [AgentRole.executor, .reviewer] where round.step(role) == .running { round.set(role, .failed) }
        }
    }

    public mutating func requestCancel() {
        state.requestCancel()
    }

    public mutating func setDetail(_ detail: String?) {
        state.setDetail(detail)
    }

    // MARK: Replay

    /// Rebuilds a past run from `run.json` and `events.jsonl`. A run that ended with an infrastructure
    /// error (closed without outcome) becomes `.failed(detail)`. A run without `finishedAt` stays running:
    /// it may still be going on in another process, or it was interrupted (see `RunRecord.isOpen`).
    public static func replay(record: RunRecord, events: [StoredEvent]) -> RunDetail {
        var detail = RunDetail(record: record)
        for stored in events { detail.apply(stored.event, at: stored.at) }
        if let finishedAt = record.finishedAt, record.outcome == nil {
            detail.fail(record.detail ?? "The run stopped without an outcome.", at: finishedAt)
        } else {
            detail.setDetail(record.detail)
        }
        return detail
    }

    // MARK: Helpers

    private mutating func updateCurrentRound(_ change: (inout RoundProgress) -> Void) {
        guard !rounds.isEmpty else { return }
        change(&rounds[rounds.count - 1])
    }

    private mutating func update(round: Int, _ change: (inout RoundProgress) -> Void) {
        guard let index = rounds.firstIndex(where: { $0.round == round }) else { return }
        change(&rounds[index])
    }
}
