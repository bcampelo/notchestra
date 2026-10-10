#if DEBUG
import Foundation
import NotchestraCore

/// Debug only: fixed orchestras for the Fase 4 snapshots, built from events through the real
/// `OrchestraState` (no agent is called, nothing is written).
@MainActor
enum DemoOrchestra {
    static let runningId = "20261008-153000-orq1"
    static let finishedId = "20261007-101500-orq2"
    static let failedId = "20261006-174500-orq3"
    static let approvalId = "20261008-160500-orq4"
    /// Step 14: the cart orchestra finished (summary and pull request) and stuck on failing tests.
    static let summaryId = "20261010-091500-orq5"
    static let testsId = "20261010-101500-orq6"

    /// Run opened by clicking a card (one of the demo runs of `DemoFixtures`).
    nonisolated static let taskRunId = "20261007-180033-1109"

    /// The demo agents plus the model variants of the default agents.json.
    static let catalog = AgentCatalog(agents: DemoComposer.catalog.agents + [
        variant("kiro-opus", "Kiro · Opus", "kiro-cli", model: "claude-opus-5", family: "anthropic"),
        variant("kiro-sonnet", "Kiro · Sonnet", "kiro-cli", model: "claude-sonnet-5", family: "anthropic"),
        variant("kiro-haiku", "Kiro · Haiku", "kiro-cli", model: "claude-haiku-4.5", family: "anthropic"),
        variant("claude-opus", "Claude · Opus", "claude", model: "opus", family: "anthropic"),
        variant("claude-sonnet", "Claude · Sonnet", "claude", model: "sonnet", family: "anthropic"),
        variant("gemini-pro", "Gemini · Pro", "agy", model: "gemini-3.1-pro-high", family: "google"),
        variant("claude-haiku", "Claude · Haiku", "claude", model: "haiku", family: "anthropic"),
        variant("gemini-flash", "Gemini · Flash", "agy", model: "gemini-3.8-flash-medium", family: "google"),
        AgentDefinition(id: "gemini", name: "Gemini (Antigravity CLI)", executable: "agy", arguments: ["{prompt}"], timeoutSeconds: 900, family: "google"),
    ])

    private static func variant(_ id: String, _ name: String, _ executable: String, model: String, family: String) -> AgentDefinition {
        AgentDefinition(id: id, name: name, executable: executable, arguments: ["{prompt}"], timeoutSeconds: 900, model: model, family: family)
    }

    nonisolated static let directory = "/Users/breno/Projetos/loja-online"

    // MARK: Plans

    /// The real router with the default policy and model profiles. Codex is not installed in the
    /// demo, so tasks are reviewed by Gemini · Pro, and every reason on the cards is the router's own.
    static let router = Router(
        policy: .standard, catalog: catalog,
        statuses: DemoComposer.availability.mapValues { AgentStatus(isInstalled: $0.isInstalled) },
        profiles: .standard, history: history
    )

    /// Kiro Auto approved 2 of 5 past code tasks of complexity 2, so it counts one level lower there.
    static let history = RoutingHistory(buckets: [
        .init(agentId: "kiro", kind: .code, complexity: 2): .init(samples: 5, approved: 2, approvedFirstRound: 1, rounds: 13, failures: 1),
        .init(agentId: "kiro-sonnet", kind: .code, complexity: 2): .init(samples: 6, approved: 5, approvedFirstRound: 4, rounds: 9),
    ])

    static func cartScore() -> Score {
        router.route(Score(
            request: "Adicionar carrinho de compras com cupom de desconto: modelo, API, tela, testes e documentação.",
            summary: "Modelo primeiro; API e tela em paralelo depois dele; cupom e docs sobre a API; testes de ponta a ponta no fim.",
            tasks: [
                task("t1", "Modelo de dados do carrinho", .code, 2, role: "Modelo", files: ["src/cart/model.ts"]),
                task("t2", "Endpoint POST /cart/items", .code, 2, role: "API", deps: ["t1"], files: ["src/api/cart.ts"]),
                task("t3", "Tela do carrinho", .ui, 3, role: "UI", deps: ["t1"], files: ["src/pages/cart.tsx"]),
                task("t4", "Testes do endpoint", .tests, 2, role: "Testes", suggested: "gemini-pro",
                     why: "Testes de API repetitivos, e o Gemini · Pro escreve rápido sem gastar a cota do Claude.",
                     deps: ["t2"], files: ["test/api/cart.test.ts"]),
                task("t5", "Cupom de desconto", .code, 2, role: "Cupom", deps: ["t2"], files: ["src/cart/coupon.ts"]),
                task("t6", "Documentação da API", .docs, 1, role: "Docs", deps: ["t2"], files: ["docs/api.md"]),
                task("t7", "Testes de ponta a ponta", .tests, 3, role: "E2E", deps: ["t3", "t4"], files: ["e2e/cart.spec.ts"]),
            ]
        ))
    }

    /// A task as the maestro writes it; `router.route` picks the agents and the reason.
    private static func task(
        _ id: String, _ title: String, _ kind: TaskKind, _ complexity: Int, role: String? = nil,
        suggested: String? = nil, why: String? = nil, deps: [String] = [], files: [String] = []
    ) -> ScoreTask {
        ScoreTask(
            id: id, title: title, description: "", criteria: ["Os testes passam", "Segue o padrão do projeto"],
            dependsOn: deps, kind: kind, complexity: complexity, files: files, suggestedAgent: suggested,
            role: role, why: why
        )
    }

    /// What one demo call used, as the CLIs report it: Claude with the price, agy with tokens
    /// (priced by the profile), Kiro and Codex with nothing.
    static func call(_ agentId: String, _ role: AgentRole?, round: Int, input: Int, output: Int) -> AgentCall {
        guard let agent = catalog.agents.first(where: { $0.id == agentId }) else {
            return AgentCall(agentId: agentId, role: role, round: round, usage: nil)
        }
        let executable = agent.executable.lowercased()
        guard executable.hasPrefix("claude") || executable.hasPrefix("agy") else {
            return AgentCall(agentId: agentId, role: role, round: round, usage: nil)
        }
        let cached = input * 6 / 10
        var usage = TokenUsage(inputTokens: input, cachedInputTokens: cached, outputTokens: output)
        if executable.hasPrefix("claude"), let profile = ModelProfiles.standard.profile(for: agent) {
            usage.reportedCostUSD = ModelProfiles.standard.cost(profile, input: usage.effectiveInputTokens, output: Double(output))
        }
        return .measured(agent: agent, role: role, round: round, usage: usage, profiles: .standard)
    }

    // MARK: States

    @MainActor private struct Builder {
        var state = OrchestraState()
        var clock: Date
        var runs = 0

        init(start: Date) { clock = start }

        mutating func add(_ event: OrchestraEvent, after seconds: TimeInterval = 5) {
            clock = clock.addingTimeInterval(seconds)
            state.apply(event, at: clock)
        }

        mutating func begin(_ id: String, request: String, maestro: String = "claude-opus") {
            add(.started(orchestraId: id, request: request, directory: DemoOrchestra.directory), after: 0)
            add(.planningStarted(agentId: maestro), after: 1)
        }

        mutating func approve(_ score: Score, id: String) {
            add(.planReady(score), after: 70)
            let request = OrchestraApprovals.plan(orchestraId: id, score: score)
            add(.approvalRequested(request), after: 0)
            add(.approvalResolved(ApprovalResponse(requestId: request.id, optionId: "approve", channel: "island")), after: 40)
            add(.planApproved(score), after: 0)
            add(.integrationReady(branch: "notchestra/orq-\(id)", baseCommit: "4f2a91c0d1", baseBranch: "main"), after: 1)
        }

        mutating func start(_ task: ScoreTask, attempt: Int = 1, runId: String? = nil) {
            runs += 1
            add(.taskStarted(taskId: task.id, runId: runId ?? DemoOrchestra.taskRunId, executor: task.executor!,
                             reviewer: task.reviewer!, attempt: attempt, purpose: .work), after: 2)
        }

        mutating func round(_ task: ScoreTask, _ round: Int, of max: Int = 3, reviewing: Bool = false) {
            add(.taskRun(taskId: task.id, event: .roundStarted(round: round, maxRounds: max)), after: 3)
            add(.taskRun(taskId: task.id, event: .agentStarted(agentId: task.executor!, role: .executor)), after: 1)
            if reviewing {
                add(.taskRun(taskId: task.id, event: .agentFinished(agentId: task.executor!, exitCode: 0, duration: .seconds(80))), after: 80)
                add(.taskRun(taskId: task.id, event: .agentStarted(agentId: task.reviewer!, role: .reviewer)), after: 1)
            }
        }

        mutating func verdict(_ task: ScoreTask, _ round: Int, approved: Bool, _ summary: String, issues: [Verdict.Issue] = []) {
            add(.taskRun(taskId: task.id, event: .agentFinished(agentId: task.reviewer!, exitCode: 0, duration: .seconds(40))), after: 40)
            add(.taskRun(taskId: task.id, event: .verdict(round: round, Verdict(approved: approved, summary: summary, issues: issues))), after: 0)
        }

        mutating func merge(
            _ task: ScoreTask, rounds: Int = 1, summary: String = "Todos os critérios atendidos.", issues: [Verdict.Issue] = []
        ) {
            start(task)
            let size = 40_000 * task.complexity
            for r in 1...rounds {
                round(task, r, reviewing: true)
                add(.taskRun(taskId: task.id, event: .agentUsage(DemoOrchestra.call(
                    task.executor!, .executor, round: r, input: size * 3, output: size / 12
                ))), after: 0)
                add(.taskRun(taskId: task.id, event: .agentUsage(DemoOrchestra.call(
                    task.reviewer!, .reviewer, round: r, input: size, output: size / 25
                ))), after: 0)
                verdict(task, r, approved: r == rounds, r == rounds ? summary : "Faltou tratar a lista vazia.",
                        issues: r == rounds ? [] : issues)
            }
            add(.taskRun(taskId: task.id, event: .runFinished(.approved)), after: 0)
            add(.taskFinished(taskId: task.id, runId: DemoOrchestra.taskRunId, outcome: .approved, detail: nil), after: 0)
            add(.taskMerged(taskId: task.id, commit: "a1b2c3d4"), after: 1)
        }
    }

    /// 7 tasks, 4 merged, Kiro on T3 (round 2) and Gemini on T4 (reviewer working), T7 waiting.
    static func running(now: Date) -> OrchestraState {
        let score = cartScore()
        var b = Builder(start: now.addingTimeInterval(-23 * 60 - 40))
        b.begin(runningId, request: score.request)
        b.approve(score, id: runningId)
        let t = Dictionary(uniqueKeysWithValues: score.tasks.map { ($0.id, $0) })
        b.merge(t["t1"]!)
        b.merge(t["t2"]!, rounds: 2)
        b.start(t["t3"]!)
        b.round(t["t3"]!, 1, reviewing: true)
        b.verdict(t["t3"]!, 1, approved: false, "Botão de remover não atualiza o total.")
        b.round(t["t3"]!, 2)
        b.merge(t["t5"]!)
        b.merge(t["t6"]!, summary: "Exemplos conferem com a API.")
        b.start(t["t4"]!)
        b.round(t["t4"]!, 1, reviewing: true)
        return b.state
    }

    /// 3 tasks, all merged, final review approved.
    static func finished(now: Date) -> OrchestraState {
        let score = router.route(Score(
            request: "Criar calc.py com add e subtract, testes unittest e uma seção Usage no README.",
            summary: "Módulo e docs em paralelo; testes depois do módulo.",
            tasks: [
                task("t1", "Criar calc.py com add e subtract", .code, 1, role: "Módulo", files: ["calc.py"]),
                task("t2", "Testes unittest em test_calc.py", .tests, 1, role: "Testes", deps: ["t1"], files: ["test_calc.py"]),
                task("t3", "Seção Usage no README", .docs, 1, role: "Docs", files: ["README.md"]),
            ]
        ))
        var b = Builder(start: now.addingTimeInterval(-26 * 3600))
        b.begin(finishedId, request: score.request)
        b.add(.maestroUsage(call("claude-opus", nil, round: 0, input: 38_000, output: 2_400)), after: 60)
        b.approve(score, id: finishedId)
        for task in score.tasks { b.merge(task) }
        b.add(.finalReviewStarted(agentId: "claude-opus", wave: 0), after: 2)
        b.add(.maestroUsage(call("claude-opus", nil, round: 1, input: 52_000, output: 1_800)), after: 60)
        b.add(.finalVerdict(wave: 0, verdict: Verdict(approved: true, summary: "O pedido está completo: módulo, 10 testes passando e README com exemplos.", issues: []), detail: nil), after: 60)
        b.add(.finished(.approved, detail: "Final review approved: O pedido está completo. 3 tasks merged into notchestra/orq-\(finishedId)."), after: 2)
        return b.state
    }

    /// The cart orchestra from start to end (step 14): reviewers caught problems, the tests passed,
    /// the final review sent one correction wave, then approved. `testsFail`: the tests still fail
    /// after their correction wave and wait for a decision.
    static func published(now: Date, testsFail: Bool = false) -> OrchestraState {
        let id = testsFail ? testsId : summaryId
        let score = cartScore()
        var b = Builder(start: now.addingTimeInterval(-38 * 60 - 12))
        b.begin(id, request: score.request)
        b.add(.maestroUsage(call("claude-opus", nil, round: 0, input: 64_000, output: 3_800)), after: 60)
        b.approve(score, id: id)
        let t = Dictionary(uniqueKeysWithValues: score.tasks.map { ($0.id, $0) })
        b.merge(t["t1"]!)
        b.merge(t["t2"]!, rounds: 2, issues: [
            .init(severity: .high, description: "Quantidade negativa passa pela validação.", file: "src/api/cart.ts"),
            .init(severity: .medium, description: "Falta o 404 para produto inexistente.", file: "src/api/cart.ts"),
        ])
        b.merge(t["t3"]!, rounds: 2, issues: [
            .init(severity: .medium, description: "Botão de remover sem rótulo de acessibilidade.", file: "src/pages/cart.tsx"),
        ])
        b.merge(t["t4"]!)
        b.merge(t["t5"]!, rounds: 2, issues: [
            .init(severity: .high, description: "Cupom expirado ainda dá desconto.", file: "src/cart/coupon.ts"),
        ])
        b.merge(t["t6"]!, summary: "Exemplos conferem com a API.")
        b.merge(t["t7"]!)
        let npm = TestCommand(arguments: ["npm", "test"], detectedFrom: "package.json")
        b.add(.testsStarted(command: npm, wave: 0), after: 2)
        if testsFail {
            let tail = ["FAIL e2e/cart.spec.ts", "  ● carrinho › aplica o cupom no total", "    expected 90 to be 81",
                        "Tests: 1 failed, 63 passed, 64 total"]
            let failed = TestGateResult(status: .failed, command: npm, exitCode: 1, durationSeconds: 51, outputTail: tail)
            b.add(.testsFinished(failed), after: 51)
            let fix = router.route(Score(request: score.request, tasks: [CorrectionWave.testTask(from: failed, wave: 1)]))
            b.add(.waveStarted(wave: 1, tasks: fix.tasks), after: 1)
            b.merge(fix.tasks[0], summary: "Ajustou o arredondamento do cupom.")
            b.add(.testsStarted(command: npm, wave: 1), after: 2)
            let again = TestGateResult(status: .failed, command: npm, exitCode: 1, durationSeconds: 49, outputTail: tail, wave: 1)
            b.add(.testsFinished(again), after: 49)
            b.add(.approvalRequested(OrchestraApprovals.testsFailed(orchestraId: id, result: again, canAddWave: true)), after: 0)
            return b.state
        }
        b.add(.testsFinished(TestGateResult(
            status: .passed, command: npm, exitCode: 0, durationSeconds: 48, outputTail: ["Tests: 64 passed, 64 total"]
        )), after: 48)
        b.add(.finalReviewStarted(agentId: "claude-opus", wave: 0), after: 2)
        b.add(.maestroUsage(call("claude-opus", nil, round: 1, input: 120_000, output: 2_600)), after: 60)
        let rejected = Verdict(approved: false, summary: "Falta mostrar o desconto do cupom na tela do carrinho.", issues: [
            .init(severity: .medium, description: "O total não mostra a linha do desconto.", file: "src/pages/cart.tsx"),
        ])
        b.add(.finalVerdict(wave: 0, verdict: rejected, detail: nil), after: 0)
        let fixes = router.route(Score(request: score.request, tasks: CorrectionWave.tasks(from: rejected, wave: 1)))
        b.add(.waveStarted(wave: 1, tasks: fixes.tasks), after: 1)
        b.merge(fixes.tasks[0], summary: "Linha do desconto aparece no total.")
        b.add(.testsStarted(command: npm, wave: 1), after: 2)
        b.add(.testsFinished(TestGateResult(
            status: .passed, command: npm, exitCode: 0, durationSeconds: 47, outputTail: ["Tests: 65 passed, 65 total"], wave: 1
        )), after: 47)
        b.add(.finalReviewStarted(agentId: "claude-opus", wave: 1), after: 2)
        b.add(.maestroUsage(call("claude-opus", nil, round: 2, input: 90_000, output: 1_400)), after: 50)
        b.add(.finalVerdict(wave: 1, verdict: Verdict(
            approved: true, summary: "Carrinho, cupom, tela, testes e docs completos e funcionando juntos.", issues: []
        ), detail: nil), after: 0)
        b.add(.finished(.approved, detail: "Final review approved. 8 tasks merged into notchestra/orq-\(id)."), after: 2)
        return b.state
    }

    /// T2 failed and waits for a decision; T4 depends on it. T3 merged.
    static func failed(now: Date) -> OrchestraState {
        let score = router.route(Score(
            request: "Trocar o login por senha por login com link mágico por e-mail.",
            tasks: [
                task("t1", "Tabela de tokens de login", .code, 2, role: "Banco"),
                task("t2", "Envio do e-mail com o link", .code, 3, role: "E-mail", deps: ["t1"]),
                task("t3", "Tela \"Confira seu e-mail\"", .ui, 1, role: "UI"),
                task("t4", "Remover o formulário de senha", .refactor, 2, role: "Limpeza", deps: ["t2", "t3"]),
            ]
        ))
        var b = Builder(start: now.addingTimeInterval(-2 * 3600))
        b.begin(failedId, request: score.request)
        b.approve(score, id: failedId)
        b.merge(score.tasks[0])
        b.merge(score.tasks[2])
        let t2 = score.tasks[1]
        b.start(t2)
        for r in 1...3 {
            b.round(t2, r, reviewing: true)
            b.verdict(t2, r, approved: false, "O link não expira depois de usado.")
        }
        b.add(.taskRun(taskId: "t2", event: .runFinished(.maxRoundsReached)), after: 0)
        let detail = "Not approved after 3 rounds. Last summary: O link não expira depois de usado."
        b.add(.taskFinished(taskId: "t2", runId: taskRunId, outcome: .maxRoundsReached, detail: detail), after: 0)
        b.add(.taskFailed(taskId: "t2", detail: detail), after: 0)
        b.add(.approvalRequested(OrchestraApprovals.taskFailed(orchestraId: failedId, task: t2, detail: detail, canRetry: true)), after: 0)
        return b.state
    }

    /// Plan ready, waiting for approval (step 10).
    static func awaitingApproval(now: Date) -> OrchestraState {
        // The maestro suggested agents for two tasks: one the policy accepts, one it does not.
        var plan = cartScore()
        plan.tasks[0].suggestedAgent = "kiro-sonnet"
        plan.tasks[0].why = "Modelo pequeno num arquivo só; o Kiro · Sonnet segue o padrão do projeto."
        plan.tasks[2].suggestedAgent = "claude-opus"
        plan.tasks[2].why = "Tela com estado e acessibilidade, pede o modelo mais forte."
        for index in plan.tasks.indices { plan.tasks[index].routing = nil }
        let score = router.route(plan)
        var b = Builder(start: now.addingTimeInterval(-95))
        b.begin(approvalId, request: score.request)
        b.add(.planReady(score), after: 80)
        b.add(.approvalRequested(OrchestraApprovals.plan(orchestraId: approvalId, score: score)), after: 0)
        return b.state
    }

    // MARK: Model

    enum Variant {
        case running, approval, decision
        /// Step 14: the finished cart orchestra with this "Abrir PR" state.
        case summary(OrchestraModel.PullRequestStatus)
        /// Step 14: the tests still fail after their wave and wait for a decision.
        case testsFailed
        /// The stage orchestra (`DemoStage`) at one moment, live with its fake log.
        case stage(DemoStage.Moment)
    }

    /// Step 15: the demo mode at one moment of its script, as the live (demo) orchestra. The capture
    /// happens about 2.3 s after the setup, so the frame is dated for then (lines per second and the
    /// bow are those of the moment).
    static func configureDemoMode(_ model: MainWindowModel, at moment: DemoOrchestraScript.Moment) {
        let id = DemoOrchestraScript.orchestraId
        let offset = moment.offset
        let start = Date().addingTimeInterval(2.3 - offset)
        let (state, stage) = DemoOrchestraScript.frame(at: offset, start: start)
        model.run.setCatalog(DemoOrchestraScript.catalog)
        var record = OrchestraRecord(
            orchestraId: id, config: OrchestraConfig(request: state.request, workingDirectory: state.directory),
            startedAt: state.startedAt ?? start
        )
        record.update(from: state)
        model.orchestras.setDemo(records: [record], states: [id: state], live: id, stage: stage, demoMode: true)
        model.run.setOrchestra(state)
        model.run.setOrchestraStage(stage)
        model.showOrchestra(id)
    }

    static func configure(_ model: MainWindowModel, variant: Variant = .running, now: Date = Date()) {
        model.run.setCatalog(catalog)
        var states: [String: OrchestraState] = [
            runningId: running(now: now), finishedId: finished(now: now), failedId: failed(now: now),
            approvalId: awaitingApproval(now: now),
        ]
        var stage = OrchestraStage()
        var shown: [String] = [runningId, finishedId, failedId]
        var pullRequests: [String: OrchestraModel.PullRequestStatus] = [:]
        let live: String
        switch variant {
        case .summary(let status):
            states[summaryId] = published(now: now)
            shown.insert(summaryId, at: 0)
            pullRequests[summaryId] = status
            live = summaryId
        case .testsFailed:
            states[testsId] = published(now: now, testsFail: true)
            shown.insert(testsId, at: 0)
            live = testsId
        case .approval:
            shown.insert(approvalId, at: 0)
            live = approvalId
        case .running: live = runningId
        case .decision: live = failedId
        case .stage(let moment):
            let (state, log) = DemoStage.make(moment, now: now)
            states[DemoStage.id] = state
            stage = log
            shown.insert(DemoStage.id, at: 0)
            live = DemoStage.id
        }
        let records = shown.compactMap { id -> OrchestraRecord? in
            guard let state = states[id], let started = state.startedAt else { return nil }
            var record = OrchestraRecord(
                orchestraId: id, config: OrchestraConfig(request: state.request, workingDirectory: state.directory), startedAt: started
            )
            record.update(from: state)
            return record
        }
        model.orchestras.setDemo(records: records, states: states, live: live, router: router, stage: stage, pullRequests: pullRequests)
        model.run.setOrchestra(states[live]!)
        model.run.setOrchestraStage(stage)
    }
}
#endif
