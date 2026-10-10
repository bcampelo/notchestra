import Foundation

/// The orchestra workflow: the maestro plans, the router assigns agents, someone approves the plan,
/// the scheduler runs the tasks in worktrees and merges them into the integration branch.
///
/// Errors thrown by the stream are preconditions (before `.started`). Everything after that ends
/// with `.finished`; git failures end as `.failed` with the reason.
public struct Orchestra: Sendable {
    public let orchestraId: String
    public let config: OrchestraConfig
    public let catalog: AgentCatalog
    public let policy: RoutingPolicy
    public let statuses: [String: AgentStatus]
    /// Level, cost and speed of each agent (`models.json`). `.none` keeps the routing.json order.
    public let profiles: ModelProfiles
    /// How the executors did on past tasks (`RoutingHistory.load()`).
    public let history: RoutingHistory
    public let runner: AgentRunner
    /// Where the task runs go. Nil keeps them in memory.
    public let store: RunStore?
    public let approvals: ApprovalCenter
    public let control: OrchestraControl
    /// Worktrees folder. Nil uses `WorktreeManager.defaultRoot/<orchestraId>`.
    public let worktreeRoot: URL?
    /// Where `orchestra.json`, `events.jsonl` and the maestro logs go. Nil keeps them in memory.
    public let orchestraStore: OrchestraStore?
    /// Tool folders (`.claude-flow/`) the guard skips and the checkpoints and merges leave out.
    public let ignoredPaths: IgnoredPaths

    public init(
        orchestraId: String = RunStore.makeRunId(), config: OrchestraConfig, catalog: AgentCatalog,
        policy: RoutingPolicy = .standard, statuses: [String: AgentStatus] = [:],
        profiles: ModelProfiles = .none, history: RoutingHistory = .empty, runner: AgentRunner = AgentRunner(),
        store: RunStore? = RunStore(), approvals: ApprovalCenter = ApprovalCenter(),
        control: OrchestraControl = OrchestraControl(), worktreeRoot: URL? = nil,
        orchestraStore: OrchestraStore? = OrchestraStore(), ignoredPaths: IgnoredPaths = .standard
    ) {
        self.ignoredPaths = ignoredPaths
        self.orchestraId = orchestraId
        self.config = config
        self.catalog = catalog
        self.policy = policy
        self.statuses = statuses
        self.profiles = profiles
        self.history = history
        self.runner = runner
        self.store = store
        self.approvals = approvals
        self.control = control
        self.worktreeRoot = worktreeRoot
        self.orchestraStore = orchestraStore
    }

    public func run() -> AsyncThrowingStream<OrchestraEvent, Error> {
        AsyncThrowingStream { continuation in
            let control = control
            let task = Task {
                let inner = Task { try await execute { continuation.yield($0) } }
                await control.setCancelHandler { inner.cancel() }
                do {
                    try await withTaskCancellationHandler {
                        try await inner.value
                    } onCancel: {
                        inner.cancel()
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    // MARK: Steps

    private func execute(_ send: @escaping @Sendable (OrchestraEvent) -> Void) async throws {
        let (directory, maestroAgent) = try await checkPreconditions()
        var resolved = config
        resolved.workingDirectory = directory.path
        let recorder = orchestraStore.map {
            OrchestraRecorder(store: $0, record: OrchestraRecord(orchestraId: orchestraId, config: resolved, startedAt: Date()))
        }
        let emit: @Sendable (OrchestraEvent) -> Void = { event in
            recorder?.record(event)
            send(event)
        }
        let router = Router(policy: policy, catalog: catalog, statuses: statuses, profiles: profiles, history: history)
        await control.setOnChange { emit($0 ? .paused : .resumed) }
        emit(.started(orchestraId: orchestraId, request: config.request, directory: directory.path))

        let manager = WorktreeManager(
            repository: directory, orchestraId: orchestraId, root: worktreeRoot, runner: runner, ignoredPaths: ignoredPaths
        )
        var prepared = false
        let ending: (OrchestraOutcome, String?)
        do {
            ending = try await phases(directory: directory, maestro: maestroAgent, router: router, manager: manager,
                                      recorder: recorder, prepared: &prepared, emit: emit)
        } catch is CancellationError {
            ending = (.cancelled, "Orchestra was cancelled. Branches were kept for inspection.")
        } catch {
            ending = (.failed, String(describing: error))
        }
        if prepared {
            // Detached: when cancelled, git calls in this task would stop right away.
            _ = try? await Task.detached { try await manager.cleanup() }.value
        }
        await control.setOnChange(nil)
        emit(.finished(ending.0, detail: ending.1))
    }

    private func checkPreconditions() async throws -> (URL, AgentDefinition) {
        let problems = config.problems
        guard problems.isEmpty else { throw OrchestraError.invalidConfig(problems) }
        let directory = NotchestraPaths.resolve(config.workingDirectory)
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: directory.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw OrchestraError.workingDirectoryNotFound(directory.path)
        }
        let git = Git(runner: runner, directory: directory)
        guard try await git.isRepository() else { throw OrchestraError.notAGitRepository(directory.path) }
        guard try await git.headCommit() != nil else { throw OrchestraError.noCommits(directory.path) }
        let maestroId: String
        if let chosen = config.maestro {
            maestroId = chosen
        } else {
            guard let picked = Router(policy: policy, catalog: catalog, statuses: statuses).maestro() else {
                throw OrchestraError.noMaestro
            }
            maestroId = picked
        }
        guard let agent = catalog.agents.first(where: { $0.id == maestroId }) else {
            throw OrchestraError.unknownAgent(maestroId)
        }
        return (directory, agent)
    }

    private func phases(
        directory: URL, maestro: AgentDefinition, router: Router, manager: WorktreeManager,
        recorder: OrchestraRecorder?, prepared: inout Bool, emit: @escaping @Sendable (OrchestraEvent) -> Void
    ) async throws -> (OrchestraOutcome, String?) {
        // 1. Plan (or the plan of the conversation with the maestro).
        emit(.planningStarted(agentId: maestro.id))
        let score: Score
        if let preset = config.plan {
            let problems = preset.problems
            guard problems.isEmpty else {
                return (.failed, "The plan of the conversation cannot run: " + problems.map(\.description).joined(separator: " "))
            }
            score = preset
        } else {
            let context = try await ProjectContext.gather(directory: directory, runner: runner)
            let planned = try await Maestro(agent: maestro, runner: runner, ignoredPaths: ignoredPaths).plan(
                request: config.request, directory: directory, context: context, agents: catalog.agents
            ) { line in emit(.maestroOutput(line: line.text, stream: line.stream)) }
            recorder?.writeMaestro(planned.attempts, prefix: "plan")
            emitUsage(of: planned.attempts, maestro: maestro, round: 0, emit: emit)
            switch planned.outcome {
            case .score(let parsed): score = parsed
            case .failed(let detail), .invalid(let detail): return (.failed, detail)
            }
        }
        let routed = router.route(score)
        emit(.planReady(routed))
        try Task.checkCancellation()

        // 2. Approve.
        guard let approved = try await approve(routed, router: router, emit: emit) else {
            return (.planCancelled, "The plan was not approved.")
        }
        emit(.planApproved(approved))

        // 3. Run.
        let baseBranch = try? await Git(runner: runner, directory: directory).run(["branch", "--show-current"])
        let base = try await manager.prepare()
        prepared = true
        emit(.integrationReady(
            branch: manager.integrationBranch, baseCommit: base, baseBranch: baseBranch.flatMap { $0.isEmpty ? nil : $0 }
        ))
        var result = try await schedule(approved, manager: manager, router: router, emit: emit)
        if result.cancelled {
            return (.cancelled, "Orchestra was cancelled. Branches were kept for inspection.")
        }
        guard !result.merged.isEmpty else {
            return Self.ending(result, branch: manager.integrationBranch)
        }

        // 4. Test gate, then the final review, and correction waves while it rejects.
        var tasks = approved.tasks
        var wave = 0
        var gates = 0
        // Waves asked by the final review (`maxWaves`); test waves do not count.
        var reviewWaves = 0
        while true {
            try Task.checkCancellation()
            let tests: TestGateResult
            switch try await testGate(
                wave: &wave, gates: &gates, result: &result, tasks: &tasks, manager: manager, router: router,
                recorder: recorder, emit: emit
            ) {
            case .proceed(let gate): tests = gate
            case .end(let ending): return ending
            }
            guard config.finalReview else {
                return Self.ending(result, branch: manager.integrationBranch)
            }
            emit(.finalReviewStarted(agentId: maestro.id, wave: wave))
            let review = try await Maestro(agent: maestro, runner: runner, ignoredPaths: ignoredPaths).review(
                request: config.request, directory: manager.integrationDirectory, baseCommit: base, tasks: tasks,
                skipped: result.skipped, diff: try await manager.integrationDiff(), wave: wave, tests: tests
            ) { line in emit(.maestroOutput(line: line.text, stream: line.stream)) }
            recorder?.writeMaestro(review.attempts, prefix: "review-\(wave)")
            emitUsage(of: review.attempts, maestro: maestro, round: wave + 1, emit: emit)
            let verdict: Verdict
            switch review.outcome {
            case .verdict(let parsed):
                verdict = parsed
                emit(.finalVerdict(wave: wave, verdict: parsed, detail: nil))
            case .failed(let detail), .invalid(let detail):
                emit(.finalVerdict(wave: wave, verdict: nil, detail: detail))
                return try await decideFinal(summary: "The final review could not run: \(detail)", result: result,
                                             manager: manager, emit: emit)
            }
            if verdict.approved {
                return (.approved, Self.ending(result, branch: manager.integrationBranch).1.map { "Final review approved: \(verdict.summary) \($0)" })
            }
            guard reviewWaves < config.maxWaves else {
                return try await decideFinal(summary: verdict.summary, result: result, manager: manager, emit: emit)
            }
            reviewWaves += 1
            wave += 1
            let fixes = router.route(Score(request: config.request, summary: verdict.summary, tasks: CorrectionWave.tasks(from: verdict, wave: wave)))
            emit(.waveStarted(wave: wave, tasks: fixes.tasks))
            tasks += fixes.tasks
            let waveResult = try await schedule(fixes, manager: manager, router: router, emit: emit)
            result.merged += waveResult.merged
            result.skipped += waveResult.skipped
            result.runs.merge(waveResult.runs) { $0 + $1 }
            if waveResult.cancelled {
                return (.cancelled, "Orchestra was cancelled. Branches were kept for inspection.")
            }
        }
    }

    enum GateOutcome {
        /// Go on (to the final review or to the end) with this result.
        case proceed(TestGateResult)
        /// Cancelled while the tests failed, or during their correction wave.
        case end((OrchestraOutcome, String?))
    }

    /// Runs the tests on the integration branch. When they fail, one correction wave fixes them and
    /// they run again; when they still fail (or could not run), the user decides: go on, one more
    /// wave, or cancel. With `autoApprove`, go on.
    private func testGate(
        wave: inout Int, gates: inout Int, result: inout OrchestraScheduler.Result, tasks: inout [ScoreTask],
        manager: WorktreeManager, router: Router, recorder: OrchestraRecorder?,
        emit: @escaping @Sendable (OrchestraEvent) -> Void
    ) async throws -> GateOutcome {
        guard config.runTests else {
            let skipped = TestGateResult(status: .skipped, wave: wave)
            emit(.testsFinished(skipped))
            return .proceed(skipped)
        }
        let directory = manager.integrationDirectory
        let path = await runner.searchPath()
        let command = TestCommand.resolve(configured: config.testCommand, in: directory) {
            AgentRunner.locate($0, searchPath: path) != nil
        }
        var automaticWave = true
        while true {
            try Task.checkCancellation()
            gates += 1
            emit(.testsStarted(command: command, wave: wave))
            let run = try await TestGate(runner: runner).run(command, in: directory, wave: wave) { line in
                emit(.testOutput(line: line.text, stream: line.stream))
            }
            recorder?.writeTests(run.output, file: "tests-\(gates).log")
            emit(.testsFinished(run.result))
            if run.result.letsThrough { return .proceed(run.result) }

            var fix = run.result.status == .failed && automaticWave
            if !fix {
                let request = OrchestraApprovals.testsFailed(
                    orchestraId: orchestraId, result: run.result, canAddWave: run.result.status == .failed
                )
                emit(.approvalRequested(request))
                let response = config.autoApprove
                    ? ApprovalResponse(requestId: request.id, optionId: OrchestraApprovals.TestsOption.proceed, channel: "auto")
                    : try await approvals.ask(request)
                emit(.approvalResolved(response))
                switch response.optionId {
                case OrchestraApprovals.TestsOption.proceed: return .proceed(run.result)
                case OrchestraApprovals.TestsOption.anotherWave: fix = true
                default: return .end((.cancelled, "Cancelled after the tests failed. Branches were kept for inspection."))
                }
            }
            automaticWave = false
            wave += 1
            let fixes = router.route(Score(
                request: config.request, summary: run.result.description,
                tasks: [CorrectionWave.testTask(from: run.result, wave: wave)]
            ))
            emit(.waveStarted(wave: wave, tasks: fixes.tasks))
            tasks += fixes.tasks
            let waveResult = try await schedule(fixes, manager: manager, router: router, emit: emit)
            result.merged += waveResult.merged
            result.skipped += waveResult.skipped
            result.runs.merge(waveResult.runs) { $0 + $1 }
            if waveResult.cancelled {
                return .end((.cancelled, "Orchestra was cancelled. Branches were kept for inspection."))
            }
        }
    }

    /// One `.maestroUsage` per call that ran, priced like the task calls.
    private func emitUsage(of attempts: [Maestro.Attempt], maestro: AgentDefinition, round: Int, emit: (OrchestraEvent) -> Void) {
        for attempt in attempts where attempt.launched {
            emit(.maestroUsage(.measured(agent: maestro, role: nil, round: round, usage: attempt.usage, profiles: profiles)))
        }
    }

    private func schedule(
        _ score: Score, manager: WorktreeManager, router: Router, emit: @escaping @Sendable (OrchestraEvent) -> Void
    ) async throws -> OrchestraScheduler.Result {
        try await OrchestraScheduler(
            orchestraId: orchestraId, score: score, manager: manager, catalog: catalog, runner: runner,
            store: store, router: router, maxParallel: config.maxParallel ?? policy.maxParallel,
            maxRounds: config.maxRounds, autoApprove: config.autoApprove, approvals: approvals,
            control: control, emit: emit
        ).run()
    }

    /// The final review did not approve and there are no waves left: keep the result or cancel.
    private func decideFinal(
        summary: String, result: OrchestraScheduler.Result, manager: WorktreeManager,
        emit: @Sendable (OrchestraEvent) -> Void
    ) async throws -> (OrchestraOutcome, String?) {
        let request = OrchestraApprovals.finalReview(orchestraId: orchestraId, summary: summary, canAddWave: false)
        emit(.approvalRequested(request))
        let response = config.autoApprove
            ? ApprovalResponse(requestId: request.id, optionId: OrchestraApprovals.FinalOption.accept, channel: "auto")
            : try await approvals.ask(request)
        emit(.approvalResolved(response))
        guard response.optionId == OrchestraApprovals.FinalOption.accept else {
            return (.cancelled, "Cancelled after the final review. Branches were kept for inspection.")
        }
        let merged = Self.ending(result, branch: manager.integrationBranch).1 ?? ""
        return (.notApproved, "The final review did not approve: \(summary) \(merged)")
    }

    static func ending(_ result: OrchestraScheduler.Result, branch: String) -> (OrchestraOutcome, String?) {
        let merged = result.merged.count
        if result.skipped.isEmpty {
            return (.completed, "\(merged) task\(merged == 1 ? "" : "s") merged into \(branch).")
        }
        return (.partial, "\(merged) task\(merged == 1 ? "" : "s") merged into \(branch); skipped: \(result.skipped.joined(separator: ", ")).")
    }

    /// Asks for the plan approval (or approves it, with `autoApprove`). Returns the plan to run, the
    /// user's edited version when one was submitted, or nil when it was cancelled.
    private func approve(_ routed: Score, router: Router, emit: @Sendable (OrchestraEvent) -> Void) async throws -> Score? {
        let request = OrchestraApprovals.plan(orchestraId: orchestraId, score: routed)
        emit(.approvalRequested(request))
        let response: ApprovalResponse
        if config.plan != nil {
            // Approved next to the conversation, before the orchestra started.
            response = ApprovalResponse(requestId: request.id, optionId: OrchestraApprovals.PlanOption.approve, channel: "window")
        } else if config.autoApprove {
            response = ApprovalResponse(requestId: request.id, optionId: OrchestraApprovals.PlanOption.approve, channel: "auto")
        } else {
            response = try await approvals.ask(request)
        }
        emit(.approvalResolved(response))
        guard response.optionId == OrchestraApprovals.PlanOption.approve else { return nil }
        let edited = await control.takeEditedScore() ?? routed
        let editor = ScoreEditor(score: edited, router: router)
        guard editor.canApprove else {
            throw PlanError(blockers: editor.blockers)
        }
        return edited
    }

    struct PlanError: Error, CustomStringConvertible {
        let blockers: [ScoreEditor.Blocker]
        var description: String { "The approved plan cannot run: \(blockers)" }
    }
}
