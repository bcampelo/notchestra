import Foundation

/// Runs the tasks of an approved score.
///
/// - A task starts when every dependency is merged, there are fewer than `maxParallel` runs and
///   its executor and reviewer are below their limit (`RoutingPolicy.limit(for:)`; a running task
///   counts for both of its agents). Tasks are tried in dependency order, plan order on ties.
/// - Each task runs the review-loop in its own worktree, on its own branch, from the integration
///   branch as it is when it starts.
/// - An approved task is merged right away (merges are serialized), so a dependency is always in
///   the integration branch before its dependents start.
/// - A merge conflict becomes a "resolve the conflict" run for `RoutingPolicy.conflictResolvers`, in
///   a worktree with the conflict committed. If that fails too, or conflicts again, the task fails.
/// - A failed task waits for a decision (another agent, skip, cancel everything). Independent tasks
///   go on meanwhile. Skipping a task skips everything that depends on it.
/// - Paused: nothing new starts; running tasks go on.
struct OrchestraScheduler: Sendable {
    let orchestraId: String
    let score: Score
    let manager: WorktreeManager
    let catalog: AgentCatalog
    let runner: AgentRunner
    let store: RunStore?
    let router: Router
    let maxParallel: Int
    let maxRounds: Int
    let autoApprove: Bool
    let approvals: ApprovalCenter
    let control: OrchestraControl
    let emit: @Sendable (OrchestraEvent) -> Void

    struct Result: Sendable, Equatable {
        /// Merged task ids, in merge order.
        var merged: [String] = []
        var skipped: [String] = []
        var cancelled = false
        /// Run ids of each task, oldest first (retries and conflict resolutions included).
        var runs: [String: [String]] = [:]
        /// The score with the agents each task ended with.
        var score: Score
    }

    enum Completion: Sendable {
        case run(taskId: String, purpose: TaskRunPurpose, outcome: RunOutcome?, detail: String?)
        /// Nil when the request was withdrawn (cancelled).
        case decision(taskId: String, optionId: String?)
        case resumed
        /// From `OrchestraControl`; nil when the wait was cancelled.
        case command(OrchestraControl.Command?)
    }

    enum Phase: Equatable {
        case pending, running, resolving, deciding, takenOver, merged, skipped
    }

    struct StuckError: Error, CustomStringConvertible {
        let tasks: [String]
        var description: String { "Orchestra is stuck: tasks \(tasks.joined(separator: ", ")) can never start." }
    }

    func run() async throws -> Result {
        let state = State(score: score)
        try await withThrowingTaskGroup(of: Completion.self) { group in
            listen(state, &group)
            try await startReady(state, &group)
            while !state.cancelled {
                // The command listener never ends on its own: nothing else running and nobody
                // working by hand means done, or stuck.
                if state.children == 0, !state.phase.values.contains(.takenOver) {
                    if state.allDone { break }
                    throw StuckError(tasks: state.order.filter { state.phase[$0] == .pending })
                }
                guard let completion = try await group.next() else { break }
                if case .command = completion { state.listening = false } else { state.children -= 1 }
                if Task.isCancelled {
                    state.cancelled = true
                    break
                }
                try await handle(completion, state, &group)
                if state.cancelled { break }
                listen(state, &group)
                try await startReady(state, &group)
                if state.allDone && state.active.isEmpty { break }
            }
            group.cancelAll()
        }
        if Task.isCancelled { state.cancelled = true }
        return Result(merged: state.merged, skipped: state.skipped, cancelled: state.cancelled, runs: state.runs, score: state.currentScore)
    }

    // MARK: State

    final class State {
        var tasks: [String: ScoreTask]
        let order: [String]
        let request: String
        let summary: String
        var phase: [String: Phase] = [:]
        var attempts: [String: Int] = [:]
        var tried: [String: Set<String>] = [:]
        /// Running runs: task id → (executor, reviewer).
        var active: [String: (executor: String, reviewer: String)] = [:]
        var conflicts: [String: Int] = [:]
        var merged: [String] = []
        var skipped: [String] = []
        var runs: [String: [String]] = [:]
        var cancelled = false
        var waitingForResume = false
        var announcedPause = false
        /// Group children other than the command listener (runs, decisions, the resume wait).
        var children = 0
        var listening = false
        /// Session of each running run, to stop one task's agent when it is taken over.
        var sessions: [String: RunSession] = [:]
        /// Taken over while running: the run's end turns the task over instead of the usual handling.
        var takingOver = Set<String>()
        /// Open decision of each failed task (the `takeOver` option answers it).
        var decisionRequests: [String: String] = [:]

        init(score: Score) {
            tasks = Dictionary(uniqueKeysWithValues: score.tasks.map { ($0.id, $0) })
            order = score.topologicalOrder ?? score.tasks.map(\.id)
            request = score.request
            summary = score.summary
            for task in score.tasks { phase[task.id] = .pending }
        }

        var allDone: Bool {
            phase.values.allSatisfy { $0 == .merged || $0 == .skipped }
        }

        var busy: [String: Int] {
            var counts: [String: Int] = [:]
            for agents in active.values {
                counts[agents.executor, default: 0] += 1
                counts[agents.reviewer, default: 0] += 1
            }
            return counts
        }

        var currentScore: Score {
            Score(request: request, summary: summary, tasks: order.compactMap { tasks[$0] })
        }
    }

    // MARK: Children

    /// Adds a child that counts for "something is still going on".
    private func add(_ state: State, _ group: inout ThrowingTaskGroup<Completion, Error>,
                     _ operation: @escaping @Sendable () async -> Completion) {
        state.children += 1
        group.addTask(operation: operation)
    }

    /// Keeps one child waiting for the next `OrchestraControl` command.
    private func listen(_ state: State, _ group: inout ThrowingTaskGroup<Completion, Error>) {
        guard !state.listening else { return }
        state.listening = true
        let control = control
        group.addTask { .command(await control.nextCommand()) }
    }

    // MARK: Starting

    private func startReady(_ state: State, _ group: inout ThrowingTaskGroup<Completion, Error>) async throws {
        if await control.isPaused {
            if !state.waitingForResume {
                state.waitingForResume = true
                let control = control
                add(state, &group) {
                    await control.waitUntilResumed()
                    return .resumed
                }
            }
            return
        }
        for id in state.order where state.phase[id] == .pending {
            guard state.active.count < maxParallel else { return }
            guard let task = state.tasks[id], let executor = task.executor, let reviewer = task.reviewer else { continue }
            guard task.dependsOn.allSatisfy({ state.phase[$0] == .merged }) else { continue }
            let busy = state.busy
            guard (busy[executor] ?? 0) < router.policy.limit(for: executor),
                  (busy[reviewer] ?? 0) < router.policy.limit(for: reviewer)
            else { continue }
            try await start(task, executor: executor, reviewer: reviewer, state, &group)
        }
    }

    private func start(
        _ task: ScoreTask, executor: String, reviewer: String, _ state: State,
        _ group: inout ThrowingTaskGroup<Completion, Error>
    ) async throws {
        let attempt = (state.attempts[task.id] ?? 0) + 1
        state.attempts[task.id] = attempt
        state.tried[task.id, default: []].insert(executor)
        state.phase[task.id] = .running
        state.active[task.id] = (executor, reviewer)
        let directory = try await manager.createTaskWorktree(task.id)
        let config = ReviewLoopConfig(
            executor: executor, reviewer: reviewer, maxRounds: maxRounds, workingDirectory: directory.path,
            task: OrchestraPrompts.task(task, in: state.currentScore), acceptanceCriteria: task.criteria,
            branch: manager.taskBranch(task.id)
        )
        launch(task.id, purpose: .work, config: config, executor: executor, reviewer: reviewer, attempt: attempt, state, &group)
    }

    private func launch(
        _ taskId: String, purpose: TaskRunPurpose, config: ReviewLoopConfig, executor: String, reviewer: String,
        attempt: Int, _ state: State, _ group: inout ThrowingTaskGroup<Completion, Error>
    ) {
        let runId = RunStore.makeRunId()
        state.runs[taskId, default: []].append(runId)
        emit(.taskStarted(taskId: taskId, runId: runId, executor: executor, reviewer: reviewer, attempt: attempt, purpose: purpose))
        let origin = RunOrigin(orchestraId: orchestraId, taskId: taskId, projectPath: manager.repository.path)
        let context = RunContext(
            runId: runId, agents: catalog, runner: runner, store: store, ignoredPaths: manager.ignoredPaths, origin: origin,
            profiles: router.profiles
        )
        let session = RunSession(workflow: ReviewLoop(config: config), context: context)
        state.sessions[taskId] = session
        let scheduler = self
        add(state, &group) {
            await scheduler.runLoop(taskId, purpose: purpose, runId: runId, session: session)
        }
    }

    /// One review-loop, its events forwarded as `taskRun`.
    private func runLoop(_ taskId: String, purpose: TaskRunPurpose, runId: String, session: RunSession) async -> Completion {
        let updates = session.start()
        let emit = emit
        let (outcome, detail) = await withTaskCancellationHandler { () async -> (RunOutcome?, String?) in
            var outcome: RunOutcome?
            var detail: String?
            for await update in updates {
                switch update {
                case .event(let event):
                    emit(.taskRun(taskId: taskId, event: event))
                    if case .runFinished(let finished) = event { outcome = finished }
                case .detail(let text): detail = text
                case .failed(let message): detail = message
                }
            }
            return (outcome, detail)
        } onCancel: {
            session.cancel()
        }
        if Task.isCancelled {
            // Let the agent really stop before the worktree goes away.
            if let store {
                _ = await Task.detached { await store.waitForEnd(runId: runId) }.value
            }
            emit(.taskFinished(taskId: taskId, runId: runId, outcome: .cancelled, detail: "Orchestra was cancelled."))
            return .run(taskId: taskId, purpose: purpose, outcome: .cancelled, detail: nil)
        }
        emit(.taskFinished(taskId: taskId, runId: runId, outcome: outcome, detail: detail))
        return .run(taskId: taskId, purpose: purpose, outcome: outcome, detail: detail)
    }

    // MARK: Completions

    private func handle(_ completion: Completion, _ state: State, _ group: inout ThrowingTaskGroup<Completion, Error>) async throws {
        switch completion {
        case .resumed:
            state.waitingForResume = false

        case .decision(let taskId, let optionId):
            state.decisionRequests[taskId] = nil
            try await decide(taskId, optionId: optionId, state)

        case .command(let command):
            switch command {
            case .takeOver(let taskId)?: try await takeOver(taskId, state)
            case .handBack(let taskId, let choice)?: try await handBack(taskId, choice, state, &group)
            case nil: break
            }

        case .run(let taskId, let purpose, let outcome, let detail):
            state.active[taskId] = nil
            state.sessions[taskId] = nil
            guard let task = state.tasks[taskId] else { return }
            if state.takingOver.remove(taskId) != nil {
                // Stopped for "Assumir": whatever the run ended with, the worktree is the user's now.
                try await turnOver(task, state)
                return
            }
            guard outcome == .approved else {
                let what = purpose == .work ? "Task \(taskId)" : "Resolving the conflict of \(taskId)"
                try await fail(task, detail: detail ?? "\(what) ended with \(outcome?.rawValue ?? "an error").", state, &group)
                return
            }
            try await mergeApproved(task, purpose: purpose, state, &group)
        }
    }

    /// Merges an approved task (or its resolved conflict); a conflict starts the resolution.
    private func mergeApproved(
        _ task: ScoreTask, purpose: TaskRunPurpose, _ state: State, _ group: inout ThrowingTaskGroup<Completion, Error>
    ) async throws {
        let result = purpose == .work
            ? try await manager.merge(task.id, title: task.title)
            : try await manager.mergeResolved(task.id, title: task.title)
        switch result {
        case .merged(let commit):
            try await markMerged(task.id, commit: commit, state)
        case .nothingToMerge:
            try await markMerged(task.id, commit: nil, state)
        case .conflict(let files):
            emit(.taskConflict(taskId: task.id, files: files))
            try await resolveConflict(task, files: files, state, &group)
        }
    }

    // MARK: Taken over

    /// "Assumir": stops the running agent (the run's end turns the task over) or answers the open
    /// decision with `takeOver`. Anything else (pending, a conflict resolution, done) is ignored.
    private func takeOver(_ taskId: String, _ state: State) async throws {
        switch state.phase[taskId] {
        case .running?:
            guard let session = state.sessions[taskId], !state.takingOver.contains(taskId) else { return }
            state.takingOver.insert(taskId)
            session.cancel()
        case .deciding?:
            guard let requestId = state.decisionRequests[taskId] else { return }
            // The decision child gets the answer and comes back as `.decision(takeOver)`.
            _ = try? await approvals.respond(
                to: requestId, option: OrchestraApprovals.TaskOption.takeOver, channel: "window", respondedBy: nil
            )
        default:
            return
        }
    }

    /// The task waits for the user's session in its worktree; no agent is busy with it.
    private func turnOver(_ task: ScoreTask, _ state: State) async throws {
        guard let directory = await manager.taskDirectory(task.id) else {
            throw WorktreeManager.WorktreeError.notPrepared
        }
        state.phase[task.id] = .takenOver
        emit(.taskTakenOver(taskId: task.id, agentId: task.executor ?? "", directory: directory.path))
    }

    /// The session closed: review what is in the worktree, merge it as done, or throw the uncommitted
    /// part away and give the task back to its executor.
    private func handBack(
        _ taskId: String, _ choice: TaskHandBack, _ state: State, _ group: inout ThrowingTaskGroup<Completion, Error>
    ) async throws {
        guard state.phase[taskId] == .takenOver, let task = state.tasks[taskId],
              let executor = task.executor, let reviewer = task.reviewer
        else { return }
        emit(.taskHandedBack(taskId: taskId, choice: choice))
        state.phase[taskId] = .running
        switch choice {
        case .done:
            try await manager.commitWorktree(taskId, message: "notchestra: \(taskId) done by hand")
            try await mergeApproved(task, purpose: .work, state, &group)
        case .review, .discard:
            if choice == .review {
                try await manager.commitWorktree(taskId, message: "notchestra: \(taskId) worked on by hand")
            } else {
                try await manager.discardWorktreeChanges(taskId)
            }
            guard let directory = await manager.taskDirectory(taskId) else { throw WorktreeManager.WorktreeError.notPrepared }
            state.active[taskId] = (executor, reviewer)
            // A review covers the whole task, from where its branch left the integration.
            let base = choice == .review ? try await manager.taskBase(taskId) : nil
            let config = ReviewLoopConfig(
                executor: executor, reviewer: reviewer, maxRounds: maxRounds, workingDirectory: directory.path,
                task: OrchestraPrompts.task(task, in: state.currentScore), acceptanceCriteria: task.criteria,
                branch: manager.taskBranch(taskId), reviewFirst: choice == .review, baseCommit: base
            )
            launch(taskId, purpose: .work, config: config, executor: executor, reviewer: reviewer,
                   attempt: state.attempts[taskId] ?? 1, state, &group)
        }
    }

    private func markMerged(_ taskId: String, commit: String?, _ state: State) async throws {
        state.phase[taskId] = .merged
        state.merged.append(taskId)
        emit(.taskMerged(taskId: taskId, commit: commit))
        try await manager.removeTaskWorktree(taskId)
        try await manager.removeTaskWorktree("\(taskId)-fix")
    }

    private func resolveConflict(
        _ task: ScoreTask, files: [String], _ state: State, _ group: inout ThrowingTaskGroup<Completion, Error>
    ) async throws {
        let tries = (state.conflicts[task.id] ?? 0) + 1
        state.conflicts[task.id] = tries
        guard tries == 1 else {
            try await fail(task, detail: "Task \(task.id) conflicts with the integration branch again: \(files.joined(separator: ", ")).", state, &group)
            return
        }
        guard let resolver = router.conflictResolver(),
              let reviewer = router.reviewer(for: task, executor: resolver)
        else {
            try await fail(task, detail: "Task \(task.id) conflicts with the integration branch (\(files.joined(separator: ", "))) and no agent can resolve it.", state, &group)
            return
        }
        let (directory, conflicted) = try await manager.createConflictWorktree(task.id)
        state.phase[task.id] = .resolving
        state.active[task.id] = (resolver, reviewer)
        let config = ReviewLoopConfig(
            executor: resolver, reviewer: reviewer, maxRounds: maxRounds, workingDirectory: directory.path,
            task: OrchestraPrompts.resolveConflict(task, files: conflicted.isEmpty ? files : conflicted),
            acceptanceCriteria: OrchestraPrompts.conflictCriteria(task), branch: manager.fixBranch(task.id)
        )
        launch(task.id, purpose: .resolveConflict, config: config, executor: resolver, reviewer: reviewer,
               attempt: state.attempts[task.id] ?? 1, state, &group)
    }

    // MARK: Failures

    private func fail(_ task: ScoreTask, detail: String, _ state: State, _ group: inout ThrowingTaskGroup<Completion, Error>) async throws {
        state.phase[task.id] = .deciding
        emit(.taskFailed(taskId: task.id, detail: detail))
        let canRetry = router.route(task, busy: state.busy, excluding: state.tried[task.id] ?? []).executor != nil
        let request = OrchestraApprovals.taskFailed(orchestraId: orchestraId, task: task, detail: detail, canRetry: canRetry)
        emit(.approvalRequested(request))
        if autoApprove {
            // One retry with another agent, then skip.
            let option = canRetry && (state.attempts[task.id] ?? 0) < 2
                ? OrchestraApprovals.TaskOption.retry : OrchestraApprovals.TaskOption.skip
            emit(.approvalResolved(ApprovalResponse(requestId: request.id, optionId: option, channel: "auto")))
            try await decide(task.id, optionId: option, state)
            return
        }
        state.decisionRequests[task.id] = request.id
        let approvals = approvals
        let emit = emit
        add(state, &group) {
            do {
                let response = try await approvals.ask(request)
                emit(.approvalResolved(response))
                return .decision(taskId: task.id, optionId: response.optionId)
            } catch {
                return .decision(taskId: task.id, optionId: nil)
            }
        }
    }

    private func decide(_ taskId: String, optionId: String?, _ state: State) async throws {
        guard let task = state.tasks[taskId], state.phase[taskId] == .deciding else { return }
        switch optionId {
        case OrchestraApprovals.TaskOption.takeOver:
            try await turnOver(task, state)
        case OrchestraApprovals.TaskOption.retry:
            let decision = router.route(task, busy: state.busy, excluding: state.tried[taskId] ?? [])
            guard let executor = decision.executor, let reviewer = decision.reviewer else {
                try await skip(taskId, dependency: nil, state)
                return
            }
            var updated = task
            updated.executor = executor
            updated.reviewer = reviewer
            updated.routing = decision.reason
            state.tasks[taskId] = updated
            state.conflicts[taskId] = nil
            state.phase[taskId] = .pending
            emit(.taskRerouted(taskId: taskId, executor: executor, reviewer: reviewer, routing: decision.reason))
        case OrchestraApprovals.TaskOption.skip:
            try await skip(taskId, dependency: nil, state)
        default:
            // Cancel, or the request was withdrawn because the orchestra is stopping.
            state.cancelled = true
        }
    }

    /// Skips the task and, recursively, every task that depends on it.
    private func skip(_ taskId: String, dependency: String?, _ state: State) async throws {
        guard state.phase[taskId] != .skipped, state.phase[taskId] != .merged else { return }
        state.phase[taskId] = .skipped
        state.skipped.append(taskId)
        emit(.taskSkipped(taskId: taskId, dependency: dependency))
        try await manager.removeTaskWorktree(taskId)
        try await manager.removeTaskWorktree("\(taskId)-fix")
        for id in state.order where state.tasks[id]?.dependsOn.contains(taskId) == true {
            try await skip(id, dependency: taskId, state)
        }
    }
}
