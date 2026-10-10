import Foundation

/// The scripted orchestra of the demo mode, for the 30 second video: a one line request, the plan,
/// its approval, four agents playing on the stage at once, a reviewer catching a problem, the
/// merges, the tests, the final review and the summary. Between 30 and 45 seconds.
///
/// Nothing runs: the agents are fake (`fakeExecutable` does not exist, so even a real start with this
/// catalog would fail before calling anything) and every event is written here, at a fixed offset.
/// The app plays the beats on its clock (`--demo-orchestra`, menu Debug) and the snapshots take
/// frames of it (`frame(at:start:)`).
public enum DemoOrchestraScript {
    public static let orchestraId = "demo-orquestra"
    /// One line, as typed in the composer.
    public static let request = "Prioridade nas tarefas, com filtro na linha de comando, testes e README."
    /// The demo repository of the first use assistant (`DemoProject`). Never read nor written here.
    public static var directory: String { DemoProject.defaultURL.path }
    public static let maestro = "claude-opus"
    public static let branch = "notchestra/orq-\(orchestraId)"
    /// Not on any PATH: the demo agents can be shown, never run.
    public static let fakeExecutable = "notchestra-demo-agent"
    /// The summary stays on screen this long after the last beat.
    public static let summaryHold: TimeInterval = 4.6

    /// The four musicians and the maestro, with the ids, names and models of `examples/agents.json`
    /// (so colors, instruments and prices are the real ones).
    public static let catalog = AgentCatalog(agents: [
        agent("kiro-sonnet", "Kiro · Sonnet", model: "claude-sonnet-5", family: AgentFamily.anthropic),
        agent("claude-opus", "Claude · Opus", model: "opus", family: AgentFamily.anthropic),
        agent("claude-sonnet", "Claude · Sonnet", model: "sonnet", family: AgentFamily.anthropic),
        agent("codex", "ChatGPT (Codex)", model: "gpt-5-codex", family: AgentFamily.openai),
        agent("gemini-pro", "Gemini · Pro", model: "gemini-3.1-pro-high", family: AgentFamily.google),
    ])

    private static func agent(_ id: String, _ name: String, model: String, family: String) -> AgentDefinition {
        AgentDefinition(
            id: id, name: name, executable: fakeExecutable, arguments: ["{prompt}"], timeoutSeconds: 60,
            model: model, family: family
        )
    }

    /// Four independent tasks, one per agent, each reviewed by another family.
    public static func score() -> Score {
        let score = Score(
            request: request,
            summary: "Quatro partes independentes, uma por agente: modelo, listagem, testes e README.",
            tasks: [
                ScoreTask(
                    id: "t1", title: "Prioridade no modelo de tarefa",
                    description: "Campo priority (alta, média, baixa; padrão média) com validação.",
                    criteria: ["Prioridade inválida dá erro claro", "Tarefas antigas abrem como média"],
                    kind: .code, complexity: 2, files: ["tasks.py"],
                    executor: "kiro-sonnet", reviewer: "claude-sonnet", role: "Modelo",
                    why: "Mudança pequena num arquivo só; o Sonnet segue o padrão do projeto."
                ),
                ScoreTask(
                    id: "t2", title: "Listagem e filtro --prioridade",
                    description: "Alta primeiro na listagem e `list --prioridade alta`.",
                    criteria: ["Alta aparece primeiro", "O filtro aceita alta, média e baixa"],
                    kind: .code, complexity: 2, files: ["listing.py"],
                    executor: "codex", reviewer: "gemini-pro", role: "Listagem",
                    why: "Lógica de linha de comando, o Codex resolve bem."
                ),
                ScoreTask(
                    id: "t3", title: "Testes de prioridade e filtro",
                    description: "unittest para o campo, a ordem e o filtro.",
                    criteria: ["python3 -m unittest passa"],
                    kind: .tests, complexity: 2, files: ["test_priority.py"],
                    executor: "gemini-pro", reviewer: "codex", role: "Testes",
                    why: "Testes repetitivos, o Gemini escreve rápido."
                ),
                ScoreTask(
                    id: "t4", title: "README com exemplos de prioridade",
                    description: "Seção Prioridade com os comandos novos.",
                    criteria: ["Os exemplos rodam como estão"],
                    kind: .docs, complexity: 1, files: ["README.md"],
                    executor: "claude-sonnet", reviewer: "kiro-sonnet", role: "Docs",
                    why: "Texto curto, um modelo médio basta."
                ),
            ]
        )
        return CostEstimator(catalog: catalog, profiles: .standard).estimated(score)
    }

    // MARK: Beats

    /// One event at `offset` seconds from the start of the demo.
    public struct Beat: Sendable, Equatable {
        public let offset: TimeInterval
        public let event: OrchestraEvent
    }

    /// Moments the snapshots (and the recording script in `docs/LANCAMENTO.md`) point at.
    public enum Moment: String, Sendable, CaseIterable {
        /// The plan waits for approval.
        case plan
        /// The four agents play at the same time.
        case playing
        /// Claude · Sonnet reviews T1 and just found the problem (its verdict rejects T1 a moment later).
        case caught
        /// Every task merged, the summary on screen.
        case summary

        public var offset: TimeInterval {
            switch self {
            case .plan: 6.5
            case .playing: 13
            case .caught: 19.7
            case .summary: DemoOrchestraScript.duration
            }
        }
    }

    /// When the plan is approved: "Aprovar plano" during the demo jumps here.
    public static let approvalOffset: TimeInterval = 8.5

    /// From the first beat to the end of the summary hold.
    public static var duration: TimeInterval {
        (beats().last?.offset ?? 0) + summaryHold
    }

    /// Every beat, in order. Approval request ids are fresh on each call.
    public static func beats() -> [Beat] {
        var script = Script()
        let score = score()
        let task = Dictionary(uniqueKeysWithValues: score.tasks.map { ($0.id, $0) })

        script.add(0, .started(orchestraId: orchestraId, request: request, directory: directory))
        script.add(0.4, .planningStarted(agentId: maestro))
        script.maestro([
            (1.0, "• Read tasks.py"),
            (1.8, "• Read README.md"),
            (2.6, "Quatro partes que não mexem nos mesmos arquivos."),
            (3.4, "Uma por agente, cada uma revisada por outra família."),
        ])
        script.add(4.2, .maestroUsage(call(maestro, nil, round: 0, input: 42_000, output: 2_600)))
        script.add(4.4, .planReady(score))
        let plan = OrchestraApprovals.plan(orchestraId: orchestraId, score: score)
        script.add(4.4, .approvalRequested(plan))
        script.add(approvalOffset, .approvalResolved(ApprovalResponse(
            requestId: plan.id, optionId: OrchestraApprovals.PlanOption.approve, channel: "window"
        )))
        script.add(approvalOffset, .planApproved(score))
        script.add(approvalOffset + 0.1, .integrationReady(branch: branch, baseCommit: "5e1d0c7a42", baseBranch: "main"))

        // T1: Claude · Sonnet catches a problem in round 1; Kiro fixes it in round 2.
        script.work(task["t1"]!, round: 1, from: 9.0, to: 16.4, lines: Logs.t1)
        script.review(task["t1"]!, round: 1, from: 16.6, to: 20.0, lines: Logs.t1Review, verdict: Verdict(
            approved: false, summary: "Prioridade inválida passa sem erro.",
            issues: [.init(severity: .high, description: "`add --prioridade urgente` grava a tarefa em vez de recusar.", file: "tasks.py")]
        ))
        script.work(task["t1"]!, round: 2, from: 20.6, to: 23.8, lines: Logs.t1Fix)
        script.review(task["t1"]!, round: 2, from: 24.0, to: 26.4, lines: Logs.t1Review2, verdict: approved("Valida a prioridade e abre as antigas como média."))
        script.merge(task["t1"]!, at: 26.8, commit: "9c41e2b7")

        script.work(task["t2"]!, round: 1, from: 9.2, to: 18.6, lines: Logs.t2)
        script.review(task["t2"]!, round: 1, from: 18.8, to: 22.4, lines: Logs.t2Review, verdict: approved("Ordem e filtro como pedido."))
        script.merge(task["t2"]!, at: 22.8, commit: "4b7f10ad")

        script.work(task["t3"]!, round: 1, from: 9.4, to: 20.8, lines: Logs.t3)
        script.review(task["t3"]!, round: 1, from: 21.0, to: 24.6, lines: Logs.t3Review, verdict: approved("Cobre o campo, a ordem e o filtro."))
        script.merge(task["t3"]!, at: 25.0, commit: "e2a9c3f0")

        script.work(task["t4"]!, round: 1, from: 9.6, to: 15.0, lines: Logs.t4)
        script.review(task["t4"]!, round: 1, from: 15.2, to: 17.6, lines: Logs.t4Review, verdict: approved("Exemplos conferem com a CLI."))
        script.merge(task["t4"]!, at: 18.0, commit: "71d5b8e3")

        let unittest = TestCommand(arguments: ["python3", "-m", "unittest"], detectedFrom: "test_priority.py")
        script.add(27.4, .testsStarted(command: unittest, wave: 0))
        let testLines = ["test_default_priority (test_priority.PriorityTests) ... ok",
                         "test_invalid_priority (test_priority.PriorityTests) ... ok",
                         "test_high_first (test_priority.ListingTests) ... ok",
                         "Ran 12 tests in 0.004s", "OK"]
        for (index, line) in testLines.enumerated() {
            script.add(27.8 + Double(index) * 0.45, .testOutput(line: line, stream: .stderr))
        }
        script.add(30.2, .testsFinished(TestGateResult(
            status: .passed, command: unittest, exitCode: 0, durationSeconds: 2.8, outputTail: Array(testLines.suffix(2))
        )))

        script.add(30.8, .finalReviewStarted(agentId: maestro, wave: 0))
        script.maestro([
            (31.4, "$ git diff main...notchestra/orq-demo-orquestra --stat"),
            (32.2, "$ python3 -m unittest"),
            (33.0, "Conferindo o pedido: prioridade, ordem, filtro, testes e README."),
            (33.8, "Tudo junto funciona como pedido."),
        ])
        script.add(34.6, .maestroUsage(call(maestro, nil, round: 1, input: 58_000, output: 1_900)))
        script.add(34.8, .finalVerdict(wave: 0, verdict: approved(
            "Prioridade, listagem com filtro, 12 testes passando e README com exemplos."
        ), detail: nil))
        script.add(35.4, .finished(.approved, detail: "Final review approved. 4 tasks merged into \(branch)."))
        return script.sorted
    }

    /// The orchestra and its stage as they are `offset` seconds after `start`: every beat up to there,
    /// applied at its own date.
    public static func frame(at offset: TimeInterval, start: Date) -> (state: OrchestraState, stage: OrchestraStage) {
        var state = OrchestraState()
        var stage = OrchestraStage()
        for beat in beats() where beat.offset <= offset {
            let date = start.addingTimeInterval(beat.offset)
            stage.apply(beat.event, at: date)
            if case .taskRun(_, .agentOutput) = beat.event { continue }
            state.apply(beat.event, at: date)
        }
        return (state, stage)
    }

    // MARK: Building

    private static func approved(_ summary: String) -> Verdict {
        Verdict(approved: true, summary: summary, issues: [])
    }

    /// What a call used, priced by the agent's profile (fake numbers, in the range of real calls).
    static func call(_ agentId: String, _ role: AgentRole?, round: Int, input: Int, output: Int) -> AgentCall {
        guard let agent = catalog.agents.first(where: { $0.id == agentId }) else {
            return AgentCall(agentId: agentId, role: role, round: round, usage: nil)
        }
        let usage = TokenUsage(inputTokens: input, cachedInputTokens: input * 6 / 10, outputTokens: output)
        return .measured(agent: agent, role: role, round: round, usage: usage, profiles: .standard)
    }

    private struct Script {
        var beats: [Beat] = []

        var sorted: [Beat] {
            // Stable: beats at the same offset keep the order they were added in.
            beats.enumerated().sorted { a, b in
                a.element.offset == b.element.offset ? a.offset < b.offset : a.element.offset < b.element.offset
            }.map(\.element)
        }

        mutating func add(_ offset: TimeInterval, _ event: OrchestraEvent) {
            beats.append(Beat(offset: offset, event: event))
        }

        mutating func maestro(_ lines: [(TimeInterval, String)]) {
            for (offset, line) in lines { add(offset, .maestroOutput(line: line, stream: .stdout)) }
        }

        /// The executor's turn: started (round 1 starts the task too), its lines spread evenly, finished.
        mutating func work(_ task: ScoreTask, round: Int, from: TimeInterval, to: TimeInterval, lines: [(AgentDisplayLine.Kind, String)]) {
            let executor = task.executor!
            if round == 1 {
                add(from, .taskStarted(taskId: task.id, runId: runId(task), executor: executor, reviewer: task.reviewer!, attempt: 1, purpose: .work))
            }
            add(from, .taskRun(taskId: task.id, event: .roundStarted(round: round, maxRounds: 3)))
            add(from, .taskRun(taskId: task.id, event: .agentStarted(agentId: executor, role: .executor)))
            spread(task, agent: executor, from: from, to: to, lines: lines)
            let size = 30_000 * task.complexity
            add(to, .taskRun(taskId: task.id, event: .agentUsage(DemoOrchestraScript.call(
                executor, .executor, round: round, input: size * 3, output: size / 12
            ))))
            add(to, .taskRun(taskId: task.id, event: .agentFinished(agentId: executor, exitCode: 0, duration: .seconds(to - from))))
        }

        /// The reviewer's turn, ending with its verdict.
        mutating func review(
            _ task: ScoreTask, round: Int, from: TimeInterval, to: TimeInterval, lines: [(AgentDisplayLine.Kind, String)], verdict: Verdict
        ) {
            let reviewer = task.reviewer!
            add(from, .taskRun(taskId: task.id, event: .agentStarted(agentId: reviewer, role: .reviewer)))
            spread(task, agent: reviewer, from: from, to: to, lines: lines)
            let size = 30_000 * task.complexity
            add(to, .taskRun(taskId: task.id, event: .agentUsage(DemoOrchestraScript.call(
                reviewer, .reviewer, round: round, input: size, output: size / 25
            ))))
            add(to, .taskRun(taskId: task.id, event: .agentFinished(agentId: reviewer, exitCode: 0, duration: .seconds(to - from))))
            add(to, .taskRun(taskId: task.id, event: .verdict(round: round, verdict)))
        }

        mutating func merge(_ task: ScoreTask, at offset: TimeInterval, commit: String) {
            add(offset - 0.3, .taskRun(taskId: task.id, event: .runFinished(.approved)))
            add(offset - 0.3, .taskFinished(taskId: task.id, runId: runId(task), outcome: .approved, detail: nil))
            add(offset, .taskMerged(taskId: task.id, commit: commit))
        }

        private mutating func spread(_ task: ScoreTask, agent: String, from: TimeInterval, to: TimeInterval, lines: [(AgentDisplayLine.Kind, String)]) {
            let step = (to - from) / Double(lines.count + 1)
            for (index, line) in lines.enumerated() {
                let offset = ((from + step * Double(index + 1)) * 100).rounded() / 100
                add(offset, .taskRun(taskId: task.id, event: .agentOutput(agentId: agent, line: line.1, kind: line.0)))
            }
        }

        private func runId(_ task: ScoreTask) -> String { "demo-\(task.id)" }
    }

    // MARK: Logs

    /// What each fake agent prints, in the formats of the real ones (`✎ Edit`, `• Read`, `$ comando`).
    enum Logs {
        typealias Lines = [(AgentDisplayLine.Kind, String)]

        static let t1: Lines = [
            (.tool, "• Read tasks.py"),
            (.text, "Task ganha priority com padrão média"),
            (.tool, "✎ Edit tasks.py"),
            (.text, "load() abre as tarefas antigas como média"),
            (.tool, "✎ Edit tasks.py"),
            (.command, "$ python3 tasks.py add \"Pagar a luz\" --prioridade alta"),
            (.text, "1 Pagar a luz [alta]"),
            (.command, "$ python3 -m unittest"),
            (.text, "Ran 4 tests · OK"),
            (.text, "Pronto para a revisão"),
        ]
        static let t1Review: Lines = [
            (.command, "$ git diff 5e1d0c7..HEAD"),
            (.tool, "• Read tasks.py"),
            (.command, "$ python3 tasks.py add \"X\" --prioridade urgente"),
            (.error, "✗ gravou a tarefa com prioridade urgente"),
        ]
        static let t1Fix: Lines = [
            (.text, "Recusar prioridade fora de alta, média e baixa"),
            (.tool, "✎ Edit tasks.py"),
            (.command, "$ python3 tasks.py add \"X\" --prioridade urgente"),
            (.text, "erro: prioridade deve ser alta, média ou baixa"),
            (.command, "$ python3 -m unittest"),
        ]
        static let t1Review2: Lines = [
            (.command, "$ git diff HEAD~1"),
            (.command, "$ python3 tasks.py add \"X\" --prioridade urgente"),
            (.text, "Recusa com mensagem clara"),
        ]
        static let t2: Lines = [
            (.tool, "• Read tasks.py"),
            (.text, "Ordem: alta, média, baixa, depois o id"),
            (.tool, "✎ Write listing.py"),
            (.tool, "✎ Edit tasks.py"),
            (.text, "list --prioridade filtra antes de ordenar"),
            (.command, "$ python3 tasks.py list"),
            (.text, "3 Pagar a luz [alta]"),
            (.command, "$ python3 tasks.py list --prioridade baixa"),
            (.text, "2 Regar as plantas [baixa]"),
            (.tool, "✎ Edit listing.py"),
            (.command, "$ python3 -m unittest"),
            (.text, "Ran 4 tests · OK"),
        ]
        static let t2Review: Lines = [
            (.command, "$ git diff 5e1d0c7..HEAD"),
            (.tool, "• Read listing.py"),
            (.command, "$ python3 tasks.py list --prioridade alta"),
            (.text, "Ordem e filtro conferem"),
        ]
        static let t3: Lines = [
            (.tool, "• Read tasks.py"),
            (.text, "Casos: padrão, inválida, ordem e filtro"),
            (.tool, "✎ Write test_priority.py"),
            (.command, "$ python3 -m unittest test_priority"),
            (.text, "Ran 6 tests · OK"),
            (.text, "Faltou o filtro sem resultado"),
            (.tool, "✎ Edit test_priority.py"),
            (.command, "$ python3 -m unittest test_priority"),
            (.text, "Ran 8 tests · OK"),
            (.tool, "✎ Edit test_priority.py"),
            (.command, "$ python3 -m unittest"),
            (.text, "Ran 12 tests · OK"),
        ]
        static let t3Review: Lines = [
            (.command, "$ git diff 5e1d0c7..HEAD"),
            (.tool, "• Read test_priority.py"),
            (.command, "$ python3 -m unittest"),
            (.text, "12 testes, cobrem os critérios"),
        ]
        static let t4: Lines = [
            (.tool, "• Read README.md"),
            (.text, "Seção Prioridade depois de Uso"),
            (.tool, "✎ Edit README.md"),
            (.command, "$ python3 tasks.py list --prioridade alta"),
            (.tool, "✎ Edit README.md"),
            (.text, "Exemplos conferidos"),
        ]
        static let t4Review: Lines = [
            (.command, "$ git diff 5e1d0c7..HEAD -- README.md"),
            (.command, "$ python3 tasks.py list --prioridade alta"),
            (.text, "Exemplos rodam como estão"),
        ]
    }
}
