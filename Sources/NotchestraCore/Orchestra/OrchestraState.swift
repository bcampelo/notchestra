import Foundation

/// What a UI shows of an orchestra, computed from its events (live or replayed from disk).
public struct OrchestraState: Sendable, Equatable {
    public enum Phase: Sendable, Equatable {
        case idle
        case planning
        /// The plan is ready and waits for approval.
        case awaitingApproval
        case running
        /// The tests run on the integration branch (after wave N).
        case testing(wave: Int)
        /// The maestro reviews the result (after wave N).
        case reviewing(wave: Int)
        case finished(OrchestraOutcome)
    }

    public enum TaskStatus: String, Sendable, Equatable, Codable {
        case pending
        case running
        case resolvingConflict
        /// Failed; waits for a decision.
        case waitingDecision
        /// Someone took it over ("Assumir"): no agent runs, an interactive session works in its
        /// worktree until it is handed back (`TaskHandBack`).
        case takenOver
        case merged
        case skipped
        /// The orchestra ended before the task did.
        case cancelled

        public var isDone: Bool { self == .merged || self == .skipped }
    }

    /// One task on the plan screen.
    public struct TaskProgress: Sendable, Equatable {
        public var status: TaskStatus = .pending
        /// Every run of the task, oldest first (retries and conflict resolutions).
        public var runIds: [String] = []
        public var attempt = 0
        public var purpose: TaskRunPurpose = .work
        /// Agents of the current (or last) run.
        public var executor: String?
        public var reviewer: String?
        public var round = 0
        public var maxRounds = 0
        /// Agent working right now, and its role.
        public var activeAgent: String?
        public var activeRole: AgentRole?
        public var lastVerdict: Verdict?
        public var lastOutcome: RunOutcome?
        /// Merge commit (nil when merged without changes).
        public var commit: String?
        public var conflictFiles: [String] = []
        /// Why it failed or was skipped.
        public var detail: String?
        /// Skipped because this task was skipped.
        public var skippedBecause: String?
        /// 0 for the plan, N for correction wave N.
        public var wave = 0
        /// Agent calls of every run of the task, with what they used.
        public var calls: [AgentCall] = []
        /// While taken over: the worktree the interactive session works in, and its agent.
        public var takenOverDirectory: String?
        public var takenOverAgent: String?
        /// Rounds the task's reviewers rejected, and the issues they raised (a rejection without
        /// issues counts one), for "problemas pegos pelos revisores".
        public var rejectedRounds = 0
        public var caughtIssues = 0

        public var currentRunId: String? { runIds.last }
    }

    public private(set) var orchestraId: String?
    public private(set) var request = ""
    public private(set) var directory = ""
    public private(set) var phase: Phase = .idle
    public private(set) var maestro: String?
    /// The plan with the agents each task has now (waves appended).
    public private(set) var score: Score?
    public private(set) var tasks: [String: TaskProgress] = [:]
    /// The open approval request, if any (several may be open: oldest first).
    public private(set) var pendingApprovals: [ApprovalRequest] = []
    public private(set) var approvals: [ApprovalResponse] = []
    public private(set) var integrationBranch: String?
    public private(set) var baseCommit: String?
    /// The project's branch when the orchestra started: the pull request's base.
    public private(set) var baseBranch: String?
    /// Every run of the test gate, oldest first.
    public private(set) var testResults: [TestGateResult] = []
    /// The command of the test gate running now (or last).
    public private(set) var testCommand: TestCommand?
    /// Last non-empty lines of the tests running now.
    public private(set) var testLines: [String] = []
    public private(set) var wave = 0
    /// Final review verdicts by wave (nil verdict: the review failed, see `finalReviewDetail`).
    public private(set) var finalVerdicts: [Int: Verdict] = [:]
    public private(set) var finalReviewDetail: String?
    public private(set) var isPaused = false
    public private(set) var startedAt: Date?
    public private(set) var finishedAt: Date?
    public private(set) var detail: String?
    /// Last non-empty lines from the maestro (planning or review).
    public private(set) var maestroLines: [String] = []
    /// Calls of the maestro with what they used.
    public private(set) var maestroCalls: [AgentCall] = []

    public static let maestroLineLimit = 5

    public init() {}

    /// Replays stored events.
    public static func replay(_ events: [StoredOrchestraEvent]) -> OrchestraState {
        var state = OrchestraState()
        for stored in events { state.apply(stored.event, at: stored.at) }
        return state
    }

    // MARK: Derived

    /// Tasks in plan order (waves last).
    public var orderedTasks: [ScoreTask] { score?.tasks ?? [] }

    public func progress(of taskId: String) -> TaskProgress {
        tasks[taskId] ?? TaskProgress()
    }

    /// Tasks done (merged or skipped) and the total, for "4/7".
    public var progress: (done: Int, total: Int) {
        let all = orderedTasks.map { progress(of: $0.id) }
        return (all.filter(\.status.isDone).count, all.count)
    }

    /// Tasks with an agent working now, in plan order.
    public var runningTasks: [ScoreTask] {
        orderedTasks.filter {
            let status = progress(of: $0.id).status
            return status == .running || status == .resolvingConflict
        }
    }

    /// Tasks someone took over, in plan order.
    public var takenOverTasks: [ScoreTask] {
        orderedTasks.filter { progress(of: $0.id).status == .takenOver }
    }

    /// "Assumir" is offered: the orchestra runs and the task's own work (not a conflict resolution)
    /// is running with no ending yet, or failed and waits for a decision.
    public func canTakeOver(_ taskId: String) -> Bool {
        guard !isFinished, phase != .awaitingApproval, phase != .planning else { return false }
        let task = progress(of: taskId)
        guard task.purpose == .work, task.currentRunId != nil else { return false }
        switch task.status {
        case .running: return task.lastOutcome == nil
        case .waitingDecision: return true
        default: return false
        }
    }

    /// The last test gate: what the summary and the pull request show.
    public var lastTestResult: TestGateResult? { testResults.last }

    public var isFinished: Bool {
        if case .finished = phase { true } else { false }
    }

    public var outcome: OrchestraOutcome? {
        if case .finished(let outcome) = phase { outcome } else { nil }
    }

    /// Estimated and real cost so far, per agent and per task.
    public var costSummary: CostSummary {
        CostSummary.make(score: score, taskCalls: tasks.mapValues(\.calls), maestroCalls: maestroCalls)
    }

    /// The plan request waiting for an answer, if any.
    public var pendingPlanApproval: ApprovalRequest? {
        pendingApprovals.first { $0.kind == .planApproval }
    }

    /// Time since start; frozen at the end.
    public func elapsed(now: Date = Date()) -> TimeInterval {
        guard let startedAt else { return 0 }
        return max(0, (finishedAt ?? now).timeIntervalSince(startedAt))
    }

    // MARK: Events

    public mutating func apply(_ event: OrchestraEvent, at date: Date = Date()) {
        switch event {
        case .started(let id, let request, let directory):
            orchestraId = id
            self.request = request
            self.directory = directory
            startedAt = date
            phase = .planning
        case .planningStarted(let agent):
            maestro = agent
            phase = .planning
        case .maestroOutput(let line, _):
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { return }
            maestroLines.append(trimmed)
            if maestroLines.count > Self.maestroLineLimit { maestroLines.removeFirst(maestroLines.count - Self.maestroLineLimit) }
        case .maestroUsage(let call):
            maestroCalls.append(call)
        case .planReady(let plan):
            score = plan
            for task in plan.tasks where tasks[task.id] == nil {
                tasks[task.id] = TaskProgress(executor: task.executor, reviewer: task.reviewer)
            }
            maestroLines = []
            phase = .awaitingApproval
        case .approvalRequested(let request):
            if !pendingApprovals.contains(where: { $0.id == request.id }) { pendingApprovals.append(request) }
        case .approvalResolved(let response):
            pendingApprovals.removeAll { $0.id == response.requestId }
            approvals.append(response)
        case .planApproved(let plan):
            score = plan
            let ids = Set(plan.tasks.map(\.id))
            tasks = tasks.filter { ids.contains($0.key) }
            for task in plan.tasks {
                var progress = tasks[task.id] ?? TaskProgress()
                progress.executor = task.executor
                progress.reviewer = task.reviewer
                tasks[task.id] = progress
            }
            phase = .running
        case .integrationReady(let branch, let base, let baseBranch):
            integrationBranch = branch
            baseCommit = base
            self.baseBranch = baseBranch
        case .taskRerouted(let id, let executor, let reviewer, let routing):
            updateTask(id) { task in
                task.executor = executor
                task.reviewer = reviewer
                task.routing = routing
            }
            tasks[id, default: TaskProgress()].executor = executor
            tasks[id, default: TaskProgress()].reviewer = reviewer
            tasks[id, default: TaskProgress()].status = .pending
            tasks[id, default: TaskProgress()].detail = nil
        case .taskStarted(let id, let runId, let executor, let reviewer, let attempt, let purpose):
            var task = tasks[id] ?? TaskProgress()
            task.status = purpose == .resolveConflict ? .resolvingConflict : .running
            task.runIds.append(runId)
            task.attempt = attempt
            task.purpose = purpose
            task.executor = executor
            task.reviewer = reviewer
            task.round = 0
            task.activeAgent = nil
            task.activeRole = nil
            task.lastOutcome = nil
            task.detail = nil
            if purpose == .work { task.lastVerdict = nil }
            tasks[id] = task
            if phase != .running, !isFinished { phase = .running }
        case .taskRun(let id, let runEvent):
            applyRun(runEvent, to: id)
        case .taskFinished(let id, _, let outcome, let detail):
            tasks[id, default: TaskProgress()].lastOutcome = outcome
            tasks[id, default: TaskProgress()].activeAgent = nil
            tasks[id, default: TaskProgress()].activeRole = nil
            if outcome != .approved { tasks[id, default: TaskProgress()].detail = detail }
            if outcome == .cancelled { tasks[id, default: TaskProgress()].status = .cancelled }
        case .taskMerged(let id, let commit):
            tasks[id, default: TaskProgress()].status = .merged
            tasks[id, default: TaskProgress()].commit = commit
            tasks[id, default: TaskProgress()].detail = nil
        case .taskConflict(let id, let files):
            tasks[id, default: TaskProgress()].conflictFiles = files
        case .taskFailed(let id, let detail):
            tasks[id, default: TaskProgress()].status = .waitingDecision
            tasks[id, default: TaskProgress()].detail = detail
        case .taskSkipped(let id, let dependency):
            tasks[id, default: TaskProgress()].status = .skipped
            tasks[id, default: TaskProgress()].skippedBecause = dependency
        case .taskTakenOver(let id, let agent, let directory):
            var task = tasks[id] ?? TaskProgress()
            task.status = .takenOver
            task.takenOverDirectory = directory
            task.takenOverAgent = agent
            task.activeAgent = nil
            task.activeRole = nil
            task.detail = nil
            tasks[id] = task
        case .taskHandedBack(let id, _):
            // Running until the review starts, or the merge (or its conflict) arrives.
            tasks[id, default: TaskProgress()].status = .running
            tasks[id, default: TaskProgress()].takenOverDirectory = nil
            tasks[id, default: TaskProgress()].takenOverAgent = nil
            tasks[id, default: TaskProgress()].lastOutcome = nil
        case .testsStarted(let command, let wave):
            testCommand = command
            testLines = []
            self.wave = wave
            phase = .testing(wave: wave)
        case .testOutput(let line, _):
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { return }
            testLines.append(trimmed)
            if testLines.count > Self.maestroLineLimit { testLines.removeFirst(testLines.count - Self.maestroLineLimit) }
        case .testsFinished(let result):
            testResults.append(result)
        case .finalReviewStarted(let agent, let wave):
            maestro = agent
            self.wave = wave
            maestroLines = []
            phase = .reviewing(wave: wave)
        case .finalVerdict(let wave, let verdict, let detail):
            if let verdict { finalVerdicts[wave] = verdict }
            finalReviewDetail = detail
        case .waveStarted(let wave, let fixes):
            self.wave = wave
            var plan = score ?? Score(request: request, tasks: [])
            plan.tasks += fixes
            score = plan
            for task in fixes {
                tasks[task.id] = TaskProgress(executor: task.executor, reviewer: task.reviewer, wave: wave)
            }
            phase = .running
        case .paused:
            isPaused = true
        case .resumed:
            isPaused = false
        case .finished(let outcome, let detail):
            phase = .finished(outcome)
            self.detail = detail
            finishedAt = date
            isPaused = false
            pendingApprovals = []
            for (id, task) in tasks where task.status == .running || task.status == .resolvingConflict
                || task.status == .waitingDecision || task.status == .takenOver {
                tasks[id]?.status = .cancelled
                tasks[id]?.activeAgent = nil
                tasks[id]?.activeRole = nil
            }
        }
    }

    private mutating func applyRun(_ event: RunEvent, to id: String) {
        var task = tasks[id] ?? TaskProgress()
        switch event {
        case .roundStarted(let round, let max):
            task.round = round
            task.maxRounds = max
        case .agentStarted(let agent, let role):
            task.activeAgent = agent
            task.activeRole = role
        case .agentFinished:
            task.activeAgent = nil
            task.activeRole = nil
        case .verdict(_, let verdict):
            task.lastVerdict = verdict
            if !verdict.approved {
                task.rejectedRounds += 1
                task.caughtIssues += max(1, verdict.issues.count)
            }
        case .runFinished(let outcome):
            task.lastOutcome = outcome
            task.activeAgent = nil
            task.activeRole = nil
        case .agentUsage(let call):
            task.calls.append(call)
        case .runStarted, .agentOutput, .warning:
            return
        }
        tasks[id] = task
    }

    private mutating func updateTask(_ id: String, _ change: (inout ScoreTask) -> Void) {
        guard var plan = score, let index = plan.tasks.firstIndex(where: { $0.id == id }) else { return }
        change(&plan.tasks[index])
        score = plan
    }

    // MARK: Island

    /// One line for the island: "Orquestra 4/7 · Kiro T3 · Claude revisando T5" while tasks run, the phase
    /// otherwise. `agentName` gives display names.
    public func islandLine(agentName: (String) -> String) -> String {
        switch phase {
        case .idle, .planning: return "Maestro planejando"
        case .awaitingApproval: return islandApprovalTitle ?? "Plano pronto"
        case .testing: return "Orquestra \(progress.done)/\(progress.total) · testes"
        case .reviewing: return "Orquestra \(progress.done)/\(progress.total) · revisão final"
        case .finished: return "Orquestra \(progress.done)/\(progress.total)"
        case .running:
            let agents = islandAgents(agentName: agentName)
            return agents.isEmpty ? islandHeadline : "\(islandHeadline) · \(agents)"
        }
    }

    /// "Orquestra 4/7": the part of `islandLine` that is never truncated while tasks run.
    public var islandHeadline: String {
        "Orquestra \(progress.done)/\(progress.total)"
    }

    /// "Kiro · Opus T3 · Claude · Sonnet revisando T4": who works on each running task, and
    /// "pausada". The part of `islandLine` that may be truncated.
    public func islandAgents(agentName: (String) -> String) -> String {
        var parts = runningTasks.compactMap { workingLabel(for: $0.id, agentName: agentName) }
        if isPaused { parts.append("pausada") }
        return parts.joined(separator: " · ")
    }

    /// Who works on the task now: "Kiro · Opus T3" for the executor (or the task's executor
    /// between agents), "Claude · Sonnet revisando T4" for the reviewer. Nil without an agent.
    public func workingLabel(for taskId: String, agentName: (String) -> String) -> String? {
        let item = progress(of: taskId)
        let id = taskId.uppercased()
        if let agent = item.activeAgent, item.activeRole == .reviewer {
            return "\(agentName(agent)) revisando \(id)"
        }
        guard let agent = item.activeAgent ?? item.executor ?? score?.tasks.first(where: { $0.id == taskId })?.executor else {
            return nil
        }
        return "\(agentName(agent)) \(id)"
    }

    /// Title of the oldest open decision: "Plano pronto · 7 tarefas", "T2 precisa de decisão",
    /// "Revisão final reprovou". Nil when nothing waits.
    public var islandApprovalTitle: String? {
        guard let request = pendingApprovals.first else { return nil }
        switch request.kind {
        case .planApproval:
            let count = score?.tasks.count ?? 0
            return "Plano pronto · \(count) \(count == 1 ? "tarefa" : "tarefas")"
        case .taskFailed:
            return "\((request.context["taskId"] ?? "Tarefa").uppercased()) precisa de decisão"
        case .finalReviewRejected:
            return "Revisão final reprovou"
        case .testsFailed:
            return "Testes falharam"
        }
    }
}
