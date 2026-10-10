#if DEBUG
import Foundation
import NotchestraCore

/// Debug only: the stage (Palco) with a fake live log, for the Fase 4 snapshots. One orchestra
/// ("Área de membros", like `Palco.dc.html`) at four moments, built from events through the real
/// `OrchestraState` and `OrchestraStage` (no agent is called, nothing is written).
@MainActor
enum DemoStage {
    static let id = "20261009-021500-orq5"

    enum Moment {
        /// T1 merged; T2 to T5 executing; T6 and T7 wait.
        case running
        /// T2 and T3 under review (T3 in round 2); T4 and T5 executing.
        case reviewing
        /// T5 failed after 3 rounds and waits for a decision; the rest plays on.
        case decision
        /// Four tasks merged ("Concluídas"), T3 merged a moment ago, T6 and T7 playing.
        case done
        /// The maestro is still planning: no task on the stage yet.
        case planning
        /// Like `decision`, but T5 was taken over ("Assumir"): its agent stopped and the user works in it.
        case takenOver
        /// Fase 4.2, step 12: the orchestra on top with agents in every pose. T2 plays (Kiro Sonnet,
        /// also reviewing T3: two badges), T3 is reviewed (Gemini Pro listens), T4 merged a moment
        /// ago (Kiro bows), T5 waits for a decision (Claude Sonnet raises its hand).
        case orchestra
    }

    /// Worktree of a task of the demo orchestra.
    static func worktree(_ taskId: String) -> String {
        "/Users/breno/Library/Application Support/Notchestra/worktrees/\(id)/\(taskId)"
    }

    static func score() -> Score {
        DemoOrchestra.router.route(Score(
            request: "Área de membros com login, perfil e testes",
            summary: "Modelo primeiro; API, telas, testes e migração em paralelo; docs e ponta a ponta no fim.",
            tasks: [
                task("t1", "Modelo de usuário", .code, 2, role: "Modelo", files: ["src/db/user.ts"]),
                task("t2", "Rotas de login, logout e sessão", .code, 2, role: "API", deps: ["t1"], files: ["src/api/auth/"]),
                task("t3", "Telas de login e perfil", .ui, 3, role: "UI", suggested: "gemini-pro", deps: ["t1"],
                     files: ["src/pages/login.tsx", "src/pages/profile.tsx"]),
                task("t4", "Testes do modelo de usuário", .tests, 2, role: "Testes", suggested: "gemini-flash", deps: ["t1"],
                     files: ["tests/db/user.test.ts"]),
                task("t5", "Migração do banco para a tabela users", .code, 3, role: "Migração", deps: ["t1"],
                     files: ["migrations/004_users.sql"]),
                task("t6", "Documentar a API de sessão no README", .docs, 1, role: "Docs", deps: ["t2"],
                     description: "Rotas, formato do cookie e exemplos com curl.",
                     why: "Tarefa simples de texto, o modelo mais leve basta."),
                task("t7", "Teste ponta a ponta do login ao perfil", .tests, 3, role: "E2E", deps: ["t2", "t3"],
                     description: "Playwright cobrindo login, sessão expirada e edição do perfil.",
                     why: "Junta API e UI, pede um modelo forte."),
            ]
        ))
    }

    private static func task(
        _ id: String, _ title: String, _ kind: TaskKind, _ complexity: Int, role: String, suggested: String? = nil,
        deps: [String] = [], files: [String] = [], description: String = "", why: String? = nil
    ) -> ScoreTask {
        ScoreTask(
            id: id, title: title, description: description, criteria: ["Os testes passam"], dependsOn: deps, kind: kind,
            complexity: complexity, files: files, suggestedAgent: suggested, role: role, why: why
        )
    }

    // MARK: Logs

    nonisolated private static let executorLogs: [String: [(AgentDisplayLine.Kind, String)]] = [
        "t2": [
            (.text, "Lendo src/db/user.ts para usar o modelo da T1"),
            (.tool, "• Read src/db/user.ts"),
            (.tool, "• Grep \"session\" src/"),
            (.text, "Vou criar login, logout e a sessão com cookie"),
            (.tool, "✎ Write src/api/auth/login.ts"),
            (.tool, "✎ Write src/api/auth/logout.ts"),
            (.tool, "✎ Write src/api/auth/session.ts"),
            (.command, "$ npm test -- auth"),
            (.error, "✗ session.test.ts · cookie sem httpOnly"),
            (.tool, "✎ Edit src/api/auth/session.ts"),
            (.command, "$ npm test -- auth"),
        ],
        "t3": [
            (.text, "Lendo o design system em src/ui/"),
            (.tool, "• Read src/ui/Field.tsx"),
            (.tool, "✎ Write src/pages/login.tsx"),
            (.tool, "✎ Write src/components/LoginForm.tsx"),
            (.tool, "✎ Write src/pages/profile.tsx"),
            (.text, "Erro do formulário anunciado com aria-live"),
            (.tool, "✎ Edit src/components/LoginForm.tsx"),
            (.command, "$ npm run lint"),
            (.text, "sem erros"),
            (.tool, "✎ Edit src/styles/forms.css"),
            (.command, "$ npm test -- pages"),
        ],
        "t4": [
            (.text, "Vou cobrir criação, e-mail duplicado e hash"),
            (.tool, "• Read src/db/user.ts"),
            (.tool, "✎ Write tests/db/user.test.ts"),
            (.command, "$ npm test -- user"),
            (.text, "9 testes passaram"),
            (.text, "Faltou o caso de senha vazia"),
            (.tool, "✎ Edit tests/db/user.test.ts"),
            (.command, "$ npm test -- user"),
            (.text, "10 testes passaram"),
            (.text, "Conferindo a cobertura do hash"),
            (.command, "$ npm test -- user --coverage"),
        ],
        "t5": [
            (.text, "A tabela users precisa de email_verified e created_at"),
            (.tool, "• Read migrations/003_accounts.sql"),
            (.tool, "✎ Write migrations/004_users.sql"),
            (.command, "$ npm run db:migrate -- --dry-run"),
            (.text, "Migração aplicada no banco de teste"),
            (.tool, "✎ Edit migrations/004_users.sql"),
            (.command, "$ npm run db:migrate -- --dry-run"),
            (.error, "✗ coluna email_verified já existe"),
            (.tool, "✎ Edit migrations/004_users.sql"),
            (.command, "$ npm run db:migrate -- --dry-run"),
            (.text, "Sem erros. Rodando os testes do banco"),
        ],
        "t6": [
            (.text, "Lendo as rotas da T2"),
            (.tool, "• Read src/api/auth/session.ts"),
            (.tool, "✎ Edit README.md"),
            (.text, "Exemplos com curl para login e logout"),
            (.tool, "✎ Edit README.md"),
            (.command, "$ npx markdownlint README.md"),
        ],
        "t7": [
            (.text, "Playwright já está no projeto"),
            (.tool, "• Read playwright.config.ts"),
            (.tool, "✎ Write e2e/login.spec.ts"),
            (.tool, "✎ Write e2e/profile.spec.ts"),
            (.command, "$ npx playwright test e2e/login.spec.ts"),
            (.text, "3 passaram, 1 falhou: sessão expirada"),
            (.tool, "✎ Edit e2e/login.spec.ts"),
            (.command, "$ npx playwright test"),
        ],
    ]

    nonisolated private static let reviewerLogs: [String: [(AgentDisplayLine.Kind, String)]] = [
        "t2": [
            (.text, "Conferindo os critérios da T2"),
            (.command, "$ git diff --stat notchestra/orq-0412"),
            (.tool, "• Read src/api/auth/session.ts"),
            (.text, "Cookie com httpOnly, secure e sameSite"),
            (.command, "$ npm test -- auth"),
            (.text, "12 testes passaram"),
            (.text, "Logout limpa a sessão no servidor"),
        ],
        "t3": [
            (.text, "A R1 pediu foco visível nos campos"),
            (.command, "$ git diff --stat notchestra/orq-0412"),
            (.tool, "• Read src/components/LoginForm.tsx"),
            (.text, "LoginForm.tsx agora tem :focus-visible"),
            (.command, "$ npm run lint"),
            (.text, "sem erros"),
            (.command, "$ npm test -- pages"),
            (.text, "8 testes passaram"),
            (.text, "Conferindo o critério 3, erro com aria-live"),
        ],
        "t6": [
            (.text, "Conferindo os exemplos contra as rotas"),
            (.command, "$ git diff README.md"),
            (.text, "O exemplo de logout está certo"),
        ],
    ]

    nonisolated private static let changes: [String: (Int, Int, Int)] = [
        "t2": (142, 6, 4), "t3": (210, 18, 5), "t4": (88, 0, 1), "t5": (36, 12, 1), "t6": (41, 2, 1), "t7": (64, 0, 2),
    ]

    // MARK: Building

    private struct Builder {
        var state = OrchestraState()
        var stage = OrchestraStage()
        let score: Score
        let now: Date
        /// Another executor than the router's for a task (its run starts with it).
        var executors: [String: String] = [:]

        func task(_ id: String) -> ScoreTask { score.tasks.first { $0.id == id }! }

        func executor(_ id: String) -> String { executors[id] ?? task(id).executor! }

        mutating func add(_ event: OrchestraEvent, at date: Date) {
            state.apply(event, at: date)
            stage.apply(event, at: date)
        }

        mutating func add(_ event: OrchestraEvent, ago seconds: TimeInterval) {
            add(event, at: now.addingTimeInterval(-seconds))
        }

        mutating func run(_ id: String, _ event: RunEvent, ago seconds: TimeInterval) {
            add(.taskRun(taskId: id, event: event), ago: seconds)
        }

        /// Starts the task `startedAgo` seconds ago and plays rounds 1...`round` (every round before the
        /// last rejected), with the executor working, or the reviewer when `reviewing`.
        mutating func play(_ id: String, startedAgo: TimeInterval, round: Int = 1, reviewing: Bool = false, rate: Int = 6) {
            let task = task(id)
            let executor = self.executor(id)
            add(.taskStarted(taskId: id, runId: DemoOrchestra.taskRunId, executor: executor, reviewer: task.reviewer!,
                             attempt: 1, purpose: .work), ago: startedAgo)
            for r in 1...round {
                let ago = startedAgo - Double(r - 1) * 120 - 5
                run(id, .roundStarted(round: r, maxRounds: 3), ago: ago)
                run(id, .agentStarted(agentId: executor, role: .executor), ago: ago)
                if r < round {
                    run(id, .agentFinished(agentId: executor, exitCode: 0, duration: .seconds(70)), ago: ago - 70)
                    run(id, .agentStarted(agentId: task.reviewer!, role: .reviewer), ago: ago - 71)
                    run(id, .agentFinished(agentId: task.reviewer!, exitCode: 0, duration: .seconds(30)), ago: ago - 100)
                    run(id, .verdict(round: r, Verdict(approved: false, summary: "Faltou foco visível nos campos.", issues: [])), ago: ago - 100)
                }
            }
            output(id, DemoStage.executorLogs[id] ?? [], agent: executor, rate: reviewing ? 0 : rate)
            if reviewing {
                run(id, .agentFinished(agentId: executor, exitCode: 0, duration: .seconds(80)), ago: 20)
                run(id, .agentStarted(agentId: task.reviewer!, role: .reviewer), ago: 19)
                output(id, DemoStage.reviewerLogs[id] ?? [], agent: task.reviewer!, rate: rate)
            }
            applyChanges(id)
        }

        mutating func applyChanges(_ id: String) {
            guard let change = DemoStage.changes[id] else { return }
            stage.setChanges((0..<change.2).map { index in
                ChangedFile(path: "f\(index)", status: .modified, additions: index == 0 ? change.0 : 0, deletions: index == 0 ? change.1 : 0)
            }, of: id)
        }

        /// The lines of an agent. The last `rate × 2` lines (or all of them) fall inside the meter's window at the moment
        /// the snapshot is taken (about a second after `now`), so the tile shows `rate` lines per second.
        mutating func output(_ id: String, _ lines: [(AgentDisplayLine.Kind, String)], agent: String, rate: Int) {
            // A short log cannot show a high rate: at most every line falls inside the window.
            let live = min(rate * 2, lines.count)
            let all = lines
            for (index, line) in all.enumerated() {
                let fromEnd = all.count - index
                let date: Date
                if fromEnd <= live {
                    // Spread over the second before the capture (now + 1.2 s, see `WindowSnapshots.capture`).
                    date = now.addingTimeInterval(1.15 - Double(fromEnd) / Double(max(live, 1)) * 1.6)
                } else {
                    date = now.addingTimeInterval(-30 - Double(fromEnd))
                }
                add(.taskRun(taskId: id, event: .agentOutput(agentId: agent, line: line.1, kind: line.0)), at: date)
            }
        }

        mutating func merge(_ id: String, at date: Date) {
            let task = task(id)
            add(.taskStarted(taskId: id, runId: DemoOrchestra.taskRunId, executor: task.executor!, reviewer: task.reviewer!,
                             attempt: 1, purpose: .work), at: date.addingTimeInterval(-300))
            add(.taskRun(taskId: id, event: .roundStarted(round: 1, maxRounds: 3)), at: date.addingTimeInterval(-299))
            add(.taskRun(taskId: id, event: .agentStarted(agentId: task.executor!, role: .executor)), at: date.addingTimeInterval(-299))
            for line in DemoStage.executorLogs[id] ?? [] {
                add(.taskRun(taskId: id, event: .agentOutput(agentId: task.executor!, line: line.1, kind: line.0)), at: date.addingTimeInterval(-200))
            }
            add(.taskRun(taskId: id, event: .agentFinished(agentId: task.executor!, exitCode: 0, duration: .seconds(100))), at: date.addingTimeInterval(-61))
            add(.taskRun(taskId: id, event: .agentStarted(agentId: task.reviewer!, role: .reviewer)), at: date.addingTimeInterval(-60))
            add(.taskRun(taskId: id, event: .verdict(round: 1, Verdict(approved: true, summary: "Critérios atendidos.", issues: []))),
                at: date.addingTimeInterval(-2))
            add(.taskRun(taskId: id, event: .runFinished(.approved)), at: date.addingTimeInterval(-2))
            add(.taskFinished(taskId: id, runId: DemoOrchestra.taskRunId, outcome: .approved, detail: nil), at: date.addingTimeInterval(-1))
            add(.taskMerged(taskId: id, commit: String("a3f91c2e\(id)".prefix(9))), at: date)
            applyChanges(id)
        }
    }

    static func make(_ moment: Moment, now: Date = Date()) -> (OrchestraState, OrchestraStage) {
        let score = score()
        var b = Builder(score: score, now: now)
        b.add(.started(orchestraId: id, request: score.request, directory: "\(DemoFixtures.home)/site-pessoal"), ago: 18 * 60 + 42)
        b.add(.planningStarted(agentId: "claude-opus"), ago: 18 * 60 + 41)
        if moment == .planning {
            b.add(.maestroOutput(line: "Lendo package.json e a pasta src/signup.", stream: .stdout), ago: 18 * 60 + 30)
            b.add(.maestroOutput(line: "Dividindo o pedido em tarefas que possam tocar em paralelo.", stream: .stdout), ago: 18 * 60 + 20)
            return (b.state, b.stage)
        }
        let plan = OrchestraApprovals.plan(orchestraId: id, score: score)
        b.add(.planReady(score), ago: 17 * 60)
        b.add(.approvalRequested(plan), ago: 17 * 60)
        b.add(.approvalResolved(ApprovalResponse(requestId: plan.id, optionId: "approve", channel: "window")), ago: 16 * 60 + 30)
        b.add(.planApproved(score), ago: 16 * 60 + 30)
        b.add(.integrationReady(branch: "notchestra/orq-0412", baseCommit: "4f2a91c0d1"), ago: 16 * 60 + 29)
        b.merge("t1", at: now.addingTimeInterval(-11 * 60))
        switch moment {
        case .running:
            b.play("t2", startedAgo: 192, rate: 11)
            b.play("t3", startedAgo: 250, rate: 4)
            b.play("t4", startedAgo: 107, rate: 6)
            b.play("t5", startedAgo: 300, rate: 3)
        case .reviewing:
            b.play("t2", startedAgo: 320, reviewing: true, rate: 5)
            b.play("t3", startedAgo: 390, round: 2, reviewing: true, rate: 3)
            b.play("t4", startedAgo: 107, rate: 6)
            b.play("t5", startedAgo: 300, rate: 9)
        case .decision, .takenOver, .orchestra:
            b.play("t2", startedAgo: 192, rate: 11)
            b.play("t3", startedAgo: 390, round: 2, reviewing: true, rate: 3)
            if moment == .orchestra {
                // Merged right now: its agent still bows when the snapshot is taken.
                b.merge("t4", at: now.addingTimeInterval(0.4))
            } else {
                b.play("t4", startedAgo: 107, rate: 6)
            }
            let t5 = b.task("t5")
            // Another agent on T5, so the four poses are on four agents.
            if moment == .orchestra { b.executors["t5"] = "claude-sonnet" }
            b.play("t5", startedAgo: 600, round: 3, rate: 0)
            let summary = "A migração apaga a coluna email_verified sem copiar os dados."
            b.run("t5", .agentFinished(agentId: b.executor("t5"), exitCode: 0, duration: .seconds(90)), ago: 40)
            b.run("t5", .verdict(round: 3, Verdict(approved: false, summary: summary, issues: [
                .init(severity: .high, description: "Apaga email_verified sem copiar os dados", file: "migrations/004_users.sql:12"),
            ])), ago: 30)
            b.run("t5", .runFinished(.maxRoundsReached), ago: 30)
            let detail = "Not approved after 3 rounds. Last summary: \(summary)"
            b.add(.taskFinished(taskId: "t5", runId: DemoOrchestra.taskRunId, outcome: .maxRoundsReached, detail: detail), ago: 30)
            b.add(.taskFailed(taskId: "t5", detail: detail), ago: 30)
            let request = OrchestraApprovals.taskFailed(orchestraId: id, task: t5, detail: detail, canRetry: true)
            b.add(.approvalRequested(request), ago: 30)
            if moment == .takenOver {
                b.add(.approvalResolved(ApprovalResponse(requestId: request.id, optionId: OrchestraApprovals.TaskOption.takeOver,
                                                         channel: "window")), ago: 25)
                b.add(.taskTakenOver(taskId: "t5", agentId: t5.executor!, directory: worktree("t5")), ago: 25)
            }
        case .done:
            b.merge("t2", at: now.addingTimeInterval(-6 * 60))
            b.merge("t4", at: now.addingTimeInterval(-5 * 60))
            b.merge("t5", at: now.addingTimeInterval(-3 * 60))
            // Merged right now: still green on the stage when the snapshot is taken.
            b.merge("t3", at: now.addingTimeInterval(0.4))
            b.play("t6", startedAgo: 150, reviewing: true, rate: 2)
            b.play("t7", startedAgo: 75, rate: 7)
        case .planning:
            break
        }
        return (b.state, b.stage)
    }
}
#endif
