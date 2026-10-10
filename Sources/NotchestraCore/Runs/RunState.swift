import Foundation

/// What a UI shows about one run, computed only from `RunEvent`s. Pure value type: feed it events with `apply`.
public struct RunState: Sendable, Equatable {
    public enum Phase: Sendable, Equatable {
        /// Nothing started yet.
        case idle
        /// Start requested; waiting for preconditions (git, agents) and `runStarted`.
        case starting
        case running
        case finished(RunOutcome)
        /// The workflow threw: before `runStarted` a precondition (dirty repository, unknown agent...),
        /// later an infrastructure error (git, disk). Agent failures are `finished(.executorFailed)` etc.
        case failed(String)
    }

    public struct ActiveAgent: Sendable, Equatable {
        public let id: String
        public let role: AgentRole
    }

    public struct RoundVerdict: Sendable, Equatable {
        public let round: Int
        public let verdict: Verdict
    }

    /// How many output lines are kept in `recentOutput`.
    public let outputLimit: Int

    public private(set) var phase: Phase = .idle
    public private(set) var runId: String?
    /// Current round, 0 before the first one.
    public private(set) var round = 0
    public private(set) var maxRounds = 0
    /// Agent working right now; nil between agents and after the end.
    public private(set) var activeAgent: ActiveAgent?
    /// Last non-blank lines of the active agent (or of the last agent, once it finished).
    public private(set) var recentOutput: [String] = []
    public private(set) var lastVerdict: RoundVerdict?
    /// Human readable reason of the ending (`RunRecord.detail` or the start error).
    public private(set) var detail: String?
    public private(set) var startedAt: Date?
    public private(set) var finishedAt: Date?
    /// Cancel requested and the run has not finished yet.
    public private(set) var isCancelling = false

    public init(outputLimit: Int = 5) {
        self.outputLimit = max(1, outputLimit)
    }

    // MARK: Derived

    public var outcome: RunOutcome? {
        if case .finished(let outcome) = phase { outcome } else { nil }
    }

    public var isActive: Bool {
        phase == .starting || phase == .running
    }

    public var isFinished: Bool {
        switch phase {
        case .finished, .failed: true
        default: false
        }
    }

    public var lastOutputLine: String? { recentOutput.last }

    /// How the end of the run should look. Nil while the run is not finished.
    public enum Tone: Sendable, Equatable {
        /// Approved (green).
        case success
        /// Not approved or something failed (red).
        case failure
        /// Cancelled by the user (no color).
        case neutral
    }

    public var tone: Tone? {
        switch phase {
        case .idle, .starting, .running: nil
        case .failed: .failure
        case .finished(.approved): .success
        case .finished(.cancelled): .neutral
        case .finished: .failure
        }
    }

    /// Time since the start, frozen when the run ends.
    public func elapsed(at now: Date = Date()) -> TimeInterval {
        guard let startedAt else { return 0 }
        return max(0, (finishedAt ?? now).timeIntervalSince(startedAt))
    }

    // MARK: Updates

    /// Marks the start request, before the workflow emits anything.
    public mutating func start(at date: Date = Date()) {
        self = RunState(outputLimit: outputLimit)
        phase = .starting
        startedAt = date
    }

    public mutating func apply(_ event: RunEvent, at date: Date = Date()) {
        switch event {
        case .runStarted(let runId, _):
            self.runId = runId
            phase = .running
            if startedAt == nil { startedAt = date }
        case .roundStarted(let round, let maxRounds):
            self.round = round
            self.maxRounds = maxRounds
        case .agentStarted(let agentId, let role):
            activeAgent = ActiveAgent(id: agentId, role: role)
            recentOutput = []
        case .agentOutput(let agentId, let line, _, _):
            guard activeAgent?.id == agentId else { return }
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { return }
            recentOutput.append(trimmed)
            if recentOutput.count > outputLimit { recentOutput.removeFirst(recentOutput.count - outputLimit) }
        case .agentFinished(let agentId, _, _):
            if activeAgent?.id == agentId { activeAgent = nil }
        case .verdict(let round, let verdict):
            lastVerdict = RoundVerdict(round: round, verdict: verdict)
        case .warning, .agentUsage:
            break
        case .runFinished(let outcome):
            phase = .finished(outcome)
            activeAgent = nil
            isCancelling = false
            finishedAt = date
        }
    }

    /// The workflow stream threw. Ignored once the run already finished.
    public mutating func fail(_ message: String, at date: Date = Date()) {
        guard !isFinished else { return }
        phase = .failed(message)
        detail = message
        activeAgent = nil
        isCancelling = false
        finishedAt = date
        if startedAt == nil { startedAt = date }
    }

    public mutating func requestCancel() {
        if isActive { isCancelling = true }
    }

    /// Reason of the ending, read from `run.json` after `runFinished`.
    public mutating func setDetail(_ detail: String?) {
        self.detail = detail
    }
}
