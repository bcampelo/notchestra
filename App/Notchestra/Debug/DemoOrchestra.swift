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
        variant("gemini-flash", "Gemini · Flash", "agy", model: "gemini-3.8-flash-medium", family: "google"),
    ])

    private static func variant(_ id: String, _ name: String, _ executable: String, model: String, family: String) -> AgentDefinition {
        AgentDefinition(id: id, name: name, executable: executable, arguments: ["{prompt}"], timeoutSeconds: 900, model: model, family: family)
    }

    nonisolated static let directory = "/Users/breno/Projetos/loja-online"

    // MARK: Plans

    static func cartScore() -> Score {
        Score(
            request: "Adicionar carrinho de compras com cupom de desconto: modelo, API, tela, testes e documentação.",
            summary: "Modelo primeiro; API e tela em paralelo depois dele; cupom e docs sobre a API; testes de ponta a ponta no fim.",
            tasks: [
                task("t1", "Modelo de dados do carrinho", .code, 2, "kiro-sonnet", "claude-sonnet", files: ["src/cart/model.ts"]),
                task("t2", "Endpoint POST /cart/items", .code, 2, "kiro-sonnet", "gemini-pro", deps: ["t1"], files: ["src/api/cart.ts"]),
                task("t3", "Tela do carrinho", .ui, 3, "kiro-opus", "gemini-pro", deps: ["t1"], files: ["src/pages/cart.tsx"]),
                task("t4", "Testes do endpoint", .tests, 2, "gemini-pro", "claude-sonnet", deps: ["t2"], files: ["test/api/cart.test.ts"]),
                task("t5", "Cupom de desconto", .code, 2, "kiro-sonnet", "gemini-pro", deps: ["t2"], files: ["src/cart/coupon.ts"]),
                task("t6", "Documentação da API", .docs, 1, "gemini-flash", "claude-sonnet", deps: ["t2"], files: ["docs/api.md"]),
                task("t7", "Testes de ponta a ponta", .tests, 3, "kiro-opus", "gemini-pro", deps: ["t3", "t4"], files: ["e2e/cart.spec.ts"]),
            ]
        )
    }

    private static func task(
        _ id: String, _ title: String, _ kind: TaskKind, _ complexity: Int, _ executor: String, _ reviewer: String,
        deps: [String] = [], files: [String] = [], source: RoutingReason.Source = .policy, skipped: [RoutingReason.Skip] = []
    ) -> ScoreTask {
        ScoreTask(
            id: id, title: title, description: "", criteria: ["Os testes passam", "Segue o padrão do projeto"],
            dependsOn: deps, kind: kind, complexity: complexity, files: files, executor: executor, reviewer: reviewer,
            routing: RoutingReason(executorSource: source, reviewerSource: .policy, reviewerOtherFamily: true, skipped: skipped)
        )
    }

    // MARK: States

    private struct Builder {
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
            add(.integrationReady(branch: "notchestra/orq-\(id)", baseCommit: "4f2a91c0d1"), after: 1)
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

        mutating func verdict(_ task: ScoreTask, _ round: Int, approved: Bool, _ summary: String) {
            add(.taskRun(taskId: task.id, event: .agentFinished(agentId: task.reviewer!, exitCode: 0, duration: .seconds(40))), after: 40)
            add(.taskRun(taskId: task.id, event: .verdict(round: round, Verdict(approved: approved, summary: summary, issues: []))), after: 0)
        }

        mutating func merge(_ task: ScoreTask, rounds: Int = 1, summary: String = "Todos os critérios atendidos.") {
            start(task)
            for r in 1...rounds {
                round(task, r, reviewing: true)
                verdict(task, r, approved: r == rounds, r == rounds ? summary : "Faltou tratar a lista vazia.")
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
        let score = Score(
            request: "Criar calc.py com add e subtract, testes unittest e uma seção Usage no README.",
            summary: "Módulo e docs em paralelo; testes depois do módulo.",
            tasks: [
                task("t1", "Criar calc.py com add e subtract", .code, 1, "kiro-haiku", "gemini-pro", files: ["calc.py"]),
                task("t2", "Testes unittest em test_calc.py", .tests, 1, "kiro-haiku", "gemini-pro", deps: ["t1"], files: ["test_calc.py"]),
                task("t3", "Seção Usage no README", .docs, 1, "gemini-flash", "claude-sonnet", files: ["README.md"]),
            ]
        )
        var b = Builder(start: now.addingTimeInterval(-26 * 3600))
        b.begin(finishedId, request: score.request)
        b.approve(score, id: finishedId)
        for task in score.tasks { b.merge(task) }
        b.add(.finalReviewStarted(agentId: "claude-opus", wave: 0), after: 2)
        b.add(.finalVerdict(wave: 0, verdict: Verdict(approved: true, summary: "O pedido está completo: módulo, 10 testes passando e README com exemplos.", issues: []), detail: nil), after: 60)
        b.add(.finished(.approved, detail: "Final review approved: O pedido está completo. 3 tasks merged into notchestra/orq-\(finishedId)."), after: 2)
        return b.state
    }

    /// T2 failed and waits for a decision; T4 depends on it. T3 merged.
    static func failed(now: Date) -> OrchestraState {
        let score = Score(
            request: "Trocar o login por senha por login com link mágico por e-mail.",
            tasks: [
                task("t1", "Tabela de tokens de login", .code, 2, "kiro-sonnet", "claude-sonnet"),
                task("t2", "Envio do e-mail com o link", .code, 3, "kiro-opus", "gemini-pro", deps: ["t1"]),
                task("t3", "Tela \"Confira seu e-mail\"", .ui, 1, "kiro-haiku", "gemini-pro"),
                task("t4", "Remover o formulário de senha", .refactor, 2, "kiro-sonnet", "claude-sonnet", deps: ["t2", "t3"]),
            ]
        )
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
        var score = cartScore()
        score.tasks[0].routing = RoutingReason(executorSource: .maestro, reviewerSource: .policy, reviewerOtherFamily: true)
        score.tasks[2].routing = RoutingReason(
            executorSource: .policy, reviewerSource: .policy, reviewerOtherFamily: true,
            skipped: [.init(agentId: "claude-opus", reason: .notAnExecutor)]
        )
        score.tasks[3].routing = RoutingReason(
            executorSource: .policy, reviewerSource: .policy, reviewerOtherFamily: true,
            skipped: [.init(agentId: "kiro-sonnet", reason: .overQuota(percent: 86, window: .month))]
        )
        var b = Builder(start: now.addingTimeInterval(-95))
        b.begin(approvalId, request: score.request)
        b.add(.planReady(score), after: 80)
        b.add(.approvalRequested(OrchestraApprovals.plan(orchestraId: approvalId, score: score)), after: 0)
        return b.state
    }

    // MARK: Model

    enum Variant { case running, approval, decision }

    static func configure(_ model: MainWindowModel, variant: Variant = .running, now: Date = Date()) {
        model.run.setCatalog(catalog)
        let states: [String: OrchestraState] = [
            runningId: running(now: now), finishedId: finished(now: now), failedId: failed(now: now),
            approvalId: awaitingApproval(now: now),
        ]
        let shown: [String] = variant == .approval ? [approvalId, runningId, finishedId, failedId] : [runningId, finishedId, failedId]
        let records = shown.compactMap { id -> OrchestraRecord? in
            guard let state = states[id], let started = state.startedAt else { return nil }
            var record = OrchestraRecord(
                orchestraId: id, config: OrchestraConfig(request: state.request, workingDirectory: state.directory), startedAt: started
            )
            record.update(from: state)
            return record
        }
        let live: String = switch variant {
        case .approval: approvalId
        case .running: runningId
        case .decision: failedId
        }
        model.orchestras.setDemo(records: records, states: states, live: live, router: Router(policy: .standard, catalog: catalog))
        model.run.setOrchestra(states[live]!)
    }
}
#endif
