#if DEBUG
import AppKit
import NotchestraCore
import SwiftUI

/// Debug only: `--snapshot-screens <dir>` renders the main window with the demo history to PNG files
/// (light and dark) and quits. Lets an agent review the layout without screen recording permission.
///
/// The window is real (AppKit views like lists and text views are drawn) but stays off screen.
/// Liquid Glass (sidebar, toolbar buttons) samples what is behind the window, which off screen is
/// nothing: it is replaced by a flat platter.
@MainActor
enum WindowSnapshots {
    struct Screen {
        let name: String
        var size = CGSize(width: 1280, height: 800)
        /// Plays the live demo run. Off for the composer, which cannot start while a run is active.
        var playsLive = true
        /// The live run is in its reviewer turn (Fase 3.4 screens).
        var liveReviewing = false
        /// Uses the demo history with 12 projects and orchestra task runs (`DemoFixtures.make(manyProjects:)`).
        var manyProjects = false
        /// No run on disk: the empty list with the mascot.
        var emptyHistory = false
        /// Renders this view instead of the main window (a sheet, which is not part of the window).
        var content: ((MainWindowModel) -> AnyView)?
        let setup: (MainWindowModel) -> Void
    }

    static var screens: [Screen] {
        [
            Screen(name: "01-janela-todas") { model in
                model.sidebarSelection = .all
                model.selectedRunId = "20261007-180033-1109"
            },
            Screen(name: "02-janela-em-andamento") { model in
                model.sidebarSelection = .running
                model.selectedRunId = DemoFixtures.liveRunId
            },
            Screen(name: "03-janela-projeto-sem-selecao") { model in
                model.sidebarSelection = .project("\(DemoFixtures.home)/site-pessoal")
            },
            Screen(name: "04-detalhe-aprovada") { model in
                model.sidebarSelection = .all
                model.selectedRunId = "20261007-180033-1109"
            },
            Screen(name: "05-detalhe-ao-vivo") { model in
                model.sidebarSelection = .running
                model.selectedRunId = DemoFixtures.liveRunId
            },
            Screen(name: "06-detalhe-rodada-filtrada") { model in
                model.sidebarSelection = .running
                model.selectedRunId = DemoFixtures.liveRunId
                model.selectedRound = 1
            },
            Screen(name: "07-detalhe-revisor-falhou") { model in
                model.sidebarSelection = .project("\(DemoFixtures.home)/site-pessoal")
                model.selectedRunId = "20261005-093011-a3f0"
            },
            Screen(name: "08-detalhe-sem-mudancas") { model in
                model.sidebarSelection = .project("\(DemoFixtures.home)/api-pagamentos")
                model.selectedRunId = "20261003-110102-41b9"
            },
            // Live round only: the executor tab follows the running agent, stderr in red.
            Screen(name: "09-terminal-ao-vivo") { model in
                model.sidebarSelection = .running
                model.selectedRunId = DemoFixtures.liveRunId
                model.selectedRound = 2
            },
            Screen(name: "10-terminal-revisor") { model in
                model.sidebarSelection = .all
                model.selectedRunId = "20261007-180033-1109"
                model.selectedRound = 1
                model.terminal.selectedTab = .agent(agentId: "claude", role: .reviewer)
            },
            Screen(name: "11-terminal-prompt") { model in
                model.sidebarSelection = .all
                model.selectedRunId = "20261007-180033-1109"
                model.selectedRound = 2
                model.terminal.selectedTab = .prompt
            },
            Screen(name: "12-terminal-busca") { model in
                model.sidebarSelection = .running
                model.selectedRunId = DemoFixtures.liveRunId
                model.terminal.openSearch()
                model.terminal.setQuery("validate")
            },
            Screen(name: "13-terminal-pausado") { model in
                model.sidebarSelection = .all
                model.selectedRunId = "20261007-180033-1109"
                model.terminal.selectedTab = .agent(agentId: "kiro", role: .executor)
                model.terminal.debugStartAtTop = true
            },
            // Failed run, executor tab: what ran before the reviewer failed (07 shows the reviewer tab).
            Screen(name: "14-terminal-falha") { model in
                model.sidebarSelection = .project("\(DemoFixtures.home)/site-pessoal")
                model.selectedRunId = "20261005-093011-a3f0"
                model.terminal.selectedTab = .agent(agentId: "kiro", role: .executor)
            },
            // Diff of a file created by the run: all green, line numbers on the new side only.
            Screen(name: "15-diff-arquivo-novo") { model in
                model.sidebarSelection = .all
                model.selectedRunId = "20261007-180033-1109"
                model.selectedFile = "fizzbuzz.py"
            },
            // Same file in round 2: the fix, red and green.
            Screen(name: "16-diff-rodada") { model in
                model.sidebarSelection = .all
                model.selectedRunId = "20261007-180033-1109"
                model.selectedRound = 2
                model.selectedFile = "fizzbuzz.py"
            },
            // Live run, a modified file with two hunks and "No newline at end of file" (taller, to show both).
            Screen(name: "17-diff-varios-trechos", size: CGSize(width: 1280, height: 1500)) { model in
                model.sidebarSelection = .running
                model.selectedRunId = DemoFixtures.liveRunId
                model.selectedFile = "src/signup/validate.ts"
            },
            Screen(name: "18-diff-binario") { model in
                model.sidebarSelection = .running
                model.selectedRunId = DemoFixtures.liveRunId
                model.selectedFile = "public/icons/error.png"
            },
            // The file did not change in the filtered round.
            Screen(name: "19-diff-sem-mudanca-na-rodada") { model in
                model.sidebarSelection = .all
                model.selectedRunId = "20261007-180033-1109"
                model.selectedRound = 2
                model.selectedFile = "test_fizzbuzz.py"
            },
            // Composer, nothing chosen yet: recent projects to pick from.
            Screen(name: "20-compositor-vazio", size: CGSize(width: 1280, height: 1240), playsLive: false) { model in
                model.composer.composer = RunComposer()
                model.compose()
            },
            // Clean project, task and criteria from a template, both agents installed.
            Screen(name: "21-compositor-pronto", size: CGSize(width: 1280, height: 1240), playsLive: false) { model in
                model.composer.composer = RunComposer(directory: "\(DemoFixtures.home)/notchestra-teste")
                model.composer.loadTemplate(DemoComposer.fizzTemplate)
                model.compose()
            },
            // Dirty folder blocks the start; the reviewer is not installed.
            Screen(name: "22-compositor-pasta-suja", size: CGSize(width: 1280, height: 1240), playsLive: false) { model in
                model.composer.composer = RunComposer(
                    directory: "\(DemoFixtures.home)/site-pessoal",
                    task: "Add a dark mode toggle to the header that remembers the choice",
                    criteria: ["Follows the system setting by default", "Choice survives a reload"],
                    executor: "kiro", reviewer: "codex", maxRounds: 4
                )
                model.compose()
            },
            // The Notchestra repository itself: a warning, not a blocker.
            Screen(name: "23-compositor-repositorio-notchestra", size: CGSize(width: 1280, height: 1240), playsLive: false) { model in
                model.composer.composer = RunComposer(
                    directory: DemoComposer.notchestra, task: "Rename the notch island views", criteria: [],
                    executor: "kiro", reviewer: "claude", maxRounds: 2
                )
                model.compose()
            },
            Screen(
                name: "24-compositor-salvar-modelo", size: CGSize(width: 440, height: 250), playsLive: false,
                content: { model in
                    AnyView(SaveTemplateSheet(
                        suggestedName: "Validação de formulário", hasProject: true,
                        existingNames: model.composer.templates.map(\.name)
                    ) { _, _ in }
                    .frame(maxWidth: .infinity, maxHeight: .infinity))
                }
            ) { model in
                model.composer.prepare(runs: [])
            },
            // Agents page: found, with version, and the last test answered.
            Screen(name: "25-agentes-respondeu", size: CGSize(width: 1280, height: 1240), playsLive: false) { model in
                showAgent("kiro", in: model)
                model.agents.test("kiro")
            },
            // Session expired: the message from the JSON and how to fix it.
            Screen(name: "26-agentes-sessao-expirada", size: CGSize(width: 1280, height: 1400), playsLive: false) { model in
                showAgent("claude", in: model)
                model.agents.test("claude")
            },
            Screen(name: "27-agentes-nao-encontrado", size: CGSize(width: 1280, height: 1240), playsLive: false) { model in
                showAgent("codex", in: model)
            },
            Screen(name: "28-agentes-testando", size: CGSize(width: 1280, height: 1240), playsLive: false) { model in
                showAgent("gemini", in: model)
                model.agents.test("gemini")
            },
            // Edits with problems under each field; Save stays disabled.
            Screen(name: "29-agentes-edicao-invalida", size: CGSize(width: 1280, height: 1400), playsLive: false) { model in
                showAgent("gemini", in: model)
                guard let agent = model.agents.selectedAgent else { return }
                var draft = model.agents.draft(for: agent)
                draft.name = "Gemini"
                draft.argumentsText = "-p\n--mode\nplan"
                draft.timeoutText = "15 min"
                draft.environmentText = "GEMINI_MODEL=gemini-2.5-pro\nDEBUG"
                model.agents.update(draft)
            },
            Screen(name: "30-agentes-arquivo-invalido", playsLive: false) { model in
                DemoAgents.useBrokenFile(model.agents)
                showAgent(nil, in: model)
            },
            // Ajustes: the global shortcut with its default (⌥⌘N).
            settings("31-ajustes-atalho") { _ in },
            settings("32-ajustes-gravando") { $0.startRecording() },
            // ⌘K pressed while recording: refused with the reason, still recording.
            settings("33-ajustes-atalho-recusado") { shortcuts in
                shortcuts.startRecording()
                shortcuts.record(keyCode: KeyCode.k, modifiers: [.command])
            },
            settings("34-ajustes-atalho-em-uso", registrar: FakeHotKeyRegistrar(inUse: true)) { _ in },
            settings("35-ajustes-atalho-desligado") { $0.setEnabled(false) },
            // The window as the island click leaves it: it was on the agents page, now on the live run.
            Screen(name: "36-janela-aberta-pela-ilha") { model in
                model.sidebarSelection = .agents
                model.open(.islandClick(state: model.run.state))
            },
        ]
    }

    /// Fase 3.2: interactive sessions (`scripts/snapshots.sh docs/screens/fase-3-2 "" fase-3-2`).
    static var sessionScreens: [Screen] {
        [
            Screen(name: "01-sessao-claude", playsLive: false) { model in
                model.sidebarSelection = .session(DemoSessions.claudeId)
            },
            Screen(name: "02-sessao-kiro", playsLive: false) { model in
                model.sidebarSelection = .session(DemoSessions.kiroId)
            },
            Screen(name: "03-sessao-saiu", playsLive: false) { model in
                model.sidebarSelection = .session(DemoSessions.exitedId)
            },
            Screen(name: "04-nova-sessao", size: CGSize(width: 1280, height: 900), playsLive: false) { model in
                model.sessions.draft = NewSessionDraft(agentId: "kiro", directory: "\(DemoFixtures.home)/api-pagamentos")
                model.sidebarSelection = .newSession
            },
            // Mandar para revisão: uncommitted files, task typed in the session, criteria and reviewer.
            Screen(name: "05-revisao-painel", size: CGSize(width: 1440, height: 900), playsLive: false) { model in
                DemoSessions.showReview(model, .editing)
            },
            Screen(name: "06-revisao-commits", size: CGSize(width: 1440, height: 900), playsLive: false) { model in
                DemoSessions.showReview(model, .commits)
            },
            Screen(name: "07-revisao-rodando", size: CGSize(width: 1440, height: 900), playsLive: false) { model in
                DemoSessions.showReview(model, .reviewing)
            },
            Screen(name: "08-revisao-reprovada", size: CGSize(width: 1440, height: 900), playsLive: false) { model in
                DemoSessions.showReview(model, .rejected)
            },
            // After "Colar no terminal": the feedback waits in the prompt, not sent.
            Screen(name: "10-revisao-colada", size: CGSize(width: 1440, height: 900), playsLive: false) { model in
                DemoSessions.showReview(model, .rejected)
                if let verdict = model.sessions.reviews[DemoSessions.claudeId]?.verdict {
                    model.sessions.terminals[DemoSessions.claudeId]?.feed(ReviewFeedback.singleLine(verdict))
                    model.sessions.reviews[DemoSessions.claudeId]?.markPasted()
                }
            },
            Screen(name: "09-revisao-revisor-falhou", size: CGSize(width: 1440, height: 900), playsLive: false) { model in
                DemoSessions.showReview(model, .failed)
            },
        ]
    }

    /// Fase 3.3: limits (`scripts/snapshots.sh docs/screens/fase-3-3 "" fase-3-3`).
    static func limitsScreens(root: URL) -> [Screen] {
        [
            Screen(name: "01-sidebar-limites", size: CGSize(width: 1280, height: 1000)) { model in
                model.sidebarSelection = .all
                model.selectedRunId = "20261007-180033-1109"
            },
            Screen(name: "02-sidebar-limites-sem-dados", size: CGSize(width: 1280, height: 1000)) { model in
                DemoUsage.configure(model.usage, .problems)
                model.usage.setDemoReading(["gemini"])
                model.sidebarSelection = .all
                model.selectedRunId = "20261007-180033-1109"
            },
            // Claude executes (85% of 5h) and Codex reviews (82% of the week, data 2 h old, grey).
            Screen(name: "03-compositor-aviso", size: CGSize(width: 1280, height: 1240), playsLive: false) { model in
                model.composer.composer = RunComposer(directory: "\(DemoFixtures.home)/notchestra-teste")
                model.composer.loadTemplate(DemoComposer.fizzTemplate)
                model.composer.composer.executor = "claude"
                model.composer.composer.reviewer = "codex"
                model.compose()
            },
            limitsSettings("04-ajustes-limites-desativado", root: root, statusLine: nil) { _ in },
            limitsSettings("05-ajustes-limites-ativado", root: root, statusLine: nil) { limits in
                limits.review()
                limits.confirm()
            },
            // The review shown before writing, with a status line the user already had.
            Screen(name: "06-ajustes-limites-revisao", size: CGSize(width: 480, height: 820), playsLive: false, content: { _ in
                let limits = limitsModel(root: root, name: "06", statusLine: "~/.claude/statusline.sh")
                limits.review()
                guard let plan = limits.pendingPlan else { return AnyView(Text("sem plano")) }
                return AnyView(ClaudeLimitsReview(plan: plan, error: nil, onConfirm: {}, onCancel: {})
                    .padding(.top, 28)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .background(Theme.window))
            }) { _ in },
        ]
    }

    /// Fase 4: orchestras (`scripts/snapshots.sh docs/screens/fase-4 "" fase-4`).
    static var orchestraScreens: [Screen] {
        let wide = CGSize(width: 1680, height: 1000)
        return [
            Screen(name: "01-partitura-rodando", size: wide, playsLive: false) { model in
                DemoOrchestra.configure(model)
                model.showOrchestra(DemoOrchestra.runningId)
                model.orchestras.pickView(.score, of: DemoOrchestra.runningId)
            },
            Screen(name: "02-partitura-concluida", size: wide, playsLive: false) { model in
                DemoOrchestra.configure(model)
                model.showOrchestra(DemoOrchestra.finishedId)
            },
            Screen(name: "03-partitura-tarefa-falhou", size: wide, playsLive: false) { model in
                DemoOrchestra.configure(model)
                model.showOrchestra(DemoOrchestra.failedId)
                model.orchestras.pickView(.score, of: DemoOrchestra.failedId)
            },
            // Clicking T3: its run opens over the score, with the way back.
            Screen(name: "04-partitura-execucao-da-tarefa", size: wide, playsLive: false) { model in
                DemoOrchestra.configure(model)
                model.showOrchestra(DemoOrchestra.runningId)
                model.orchestras.pickView(.score, of: DemoOrchestra.runningId)
                model.openTaskRun(DemoOrchestra.taskRunId)
            },
            Screen(name: "05-compositor-orquestra", size: CGSize(width: 1280, height: 1240), playsLive: false) { model in
                DemoOrchestra.configure(model)
                model.orchestras.setDemo(records: [], states: [:], live: nil)
                model.composer.composer = RunComposer(
                    directory: "\(DemoFixtures.home)/notchestra-teste",
                    task: "Adicionar carrinho de compras com cupom de desconto: modelo, API, tela, testes e documentação."
                )
                model.composer.mode = .orchestra
                model.compose()
            },
            // Plan ready: editable cards with the router's reason, Aprovar plano.
            Screen(name: "07-plano-para-aprovar", size: CGSize(width: 1680, height: 1000), playsLive: false) { model in
                DemoOrchestra.configure(model, variant: .approval)
                model.orchestras.initialPlanEditing = true
                model.showOrchestra(DemoOrchestra.approvalId)
            },
            Screen(name: "08-plano-editando-tarefa", size: CGSize(width: 1680, height: 1400), playsLive: false) { model in
                DemoOrchestra.configure(model, variant: .approval)
                model.orchestras.initialPlanEditing = true
                model.orchestras.initialPlanSelection = "t3"
                model.showOrchestra(DemoOrchestra.approvalId)
            },
            // A task failed: the decision with the three choices, the rest of the score below.
            Screen(name: "09-partitura-decisao", size: wide, playsLive: false) { model in
                DemoOrchestra.configure(model, variant: .decision)
                model.showOrchestra(DemoOrchestra.failedId)
                model.orchestras.pickView(.score, of: DemoOrchestra.failedId)
            },
            // Long "Recentes": 8 projects and "Ver todos", the footer below the list. Orchestra tasks
            // count in loja-online and say which orchestra and task they are.
            Screen(name: "15-sidebar-muitos-projetos", size: CGSize(width: 1280, height: 900), manyProjects: true) { model in
                DemoOrchestra.configure(model)
                model.sidebarSelection = .all
                model.selectedRunId = "20261008-153000-orqt"
            },
            Screen(name: "16-sidebar-ver-todos", size: CGSize(width: 1280, height: 900), manyProjects: true) { model in
                DemoOrchestra.configure(model)
                model.showsAllProjects = true
                model.sidebarSelection = .project(DemoOrchestra.directory)
            },
            // Saída ao vivo: a Claude reviewer on stream-json. The terminal shows the formatted lines
            // (text, • tool, $ command in grey, ✗ error in red), never the raw JSON.
            Screen(name: "17-terminal-stream-json", playsLive: false) { model in
                DemoOrchestra.configure(model)
                model.sidebarSelection = .all
                model.selectedRunId = DemoFixtures.streamRunId
                model.selectedRound = 1
                model.terminal.selectedTab = .agent(agentId: "claude", role: .reviewer)
            },
            // Palco (Palco.dc.html): the maestro strip, one tile per active task, "Concluídas".
            Screen(name: "18-palco-rodando", size: wide, playsLive: false) { model in
                DemoOrchestra.configure(model, variant: .stage(.running))
                model.showOrchestra(DemoStage.id)
            },
            // T2 and T3 under review: two LEDs, the reviewer's log and the Revisor | Executor tab.
            Screen(name: "19-palco-revisando", size: wide, playsLive: false) { model in
                DemoOrchestra.configure(model, variant: .stage(.reviewing))
                model.showOrchestra(DemoStage.id)
            },
            // T5 failed after 3 rounds: amber outline with Outro agente, Pular and Ver, first on the stage.
            Screen(name: "20-palco-decisao", size: wide, playsLive: false) { model in
                DemoOrchestra.configure(model, variant: .stage(.decision))
                model.showOrchestra(DemoStage.id)
            },
            // Four chips in "Concluídas", T3 merged a moment ago (green outline for 2 s).
            Screen(name: "21-palco-concluidas", size: wide, playsLive: false) { model in
                DemoOrchestra.configure(model, variant: .stage(.done))
                model.showOrchestra(DemoStage.id)
            },
            // A tile opened: the run of the task, "Voltar ao palco" (Esc) on top.
            Screen(name: "22-palco-execucao-da-tarefa", size: wide, playsLive: false) { model in
                DemoOrchestra.configure(model, variant: .stage(.running))
                model.showOrchestra(DemoStage.id)
                model.openTaskRun(DemoOrchestra.taskRunId)
            },
            Screen(name: "06-orquestras-vazia", playsLive: false) { model in
                DemoOrchestra.configure(model)
                model.orchestras.setDemo(records: [], states: [:], live: nil)
                model.sidebarSelection = .orchestras
            },
        ]
    }

    /// Fase 3.4: tokens and components of the MASTER (`scripts/snapshots.sh docs/screens/fase-3-4 "" fase-3-4`).
    static var designScreens: [Screen] {
        [
            Screen(name: "01-galeria-componentes", size: ComponentGallery.size, playsLive: false, content: { _ in
                AnyView(ComponentGallery().frame(width: ComponentGallery.size.width, height: ComponentGallery.size.height))
            }) { _ in },
            // Agents page: the channel color with the MASTER palette, the picker, the hex and Padrão.
            Screen(name: "02-agentes-cor", size: CGSize(width: 1280, height: 1240), playsLive: false) { model in
                showAgent("claude", in: model)
                guard let agent = model.agents.selectedAgent else { return }
                var draft = model.agents.draft(for: agent)
                draft.colorText = "#D94FA8"
                model.agents.update(draft)
            },
            Screen(name: "03-agentes-cor-invalida", size: CGSize(width: 1280, height: 1240), playsLive: false) { model in
                showAgent("kiro", in: model)
                guard let agent = model.agents.selectedAgent else { return }
                var draft = model.agents.draft(for: agent)
                draft.colorText = "roxo"
                model.agents.update(draft)
            },
        ]
    }

    /// Fase 3.4, passo 4: the main window on the MASTER (`Janela.dc.html`, `JanelaClaro.dc.html`,
    /// `Compositor.dc.html`). Rendered with the other `fase-3-4` screens.
    static var windowScreens: [Screen] {
        let tall = CGSize(width: 1440, height: 900)
        return [
            // The canvas: a live run with the reviewer playing, two agent cards and the rounds.
            Screen(name: "04-janela-revisando", size: tall, liveReviewing: true) { model in
                model.sidebarSelection = .running
                model.selectedRunId = DemoFixtures.liveRunId
            },
            Screen(name: "05-janela-executor-rodando", size: tall) { model in
                model.sidebarSelection = .all
                model.selectedRunId = DemoFixtures.liveRunId
            },
            Screen(name: "06-detalhe-aprovada", size: tall) { model in
                model.sidebarSelection = .all
                model.selectedRunId = "20261007-180033-1109"
            },
            // R1 picked in the rounds card: the cards, terminal, verdict and files show round 1 only.
            Screen(name: "07-detalhe-rodada-filtrada", size: tall) { model in
                model.sidebarSelection = .all
                model.selectedRunId = "20261007-180033-1109"
                model.selectedRound = 1
            },
            Screen(name: "08-detalhe-revisor-falhou", size: tall) { model in
                model.sidebarSelection = .project("\(DemoFixtures.home)/site-pessoal")
                model.selectedRunId = "20261005-093011-a3f0"
            },
            Screen(name: "09-terminal-busca", size: tall) { model in
                model.sidebarSelection = .running
                model.selectedRunId = DemoFixtures.liveRunId
                model.terminal.openSearch()
                model.terminal.setQuery("validate")
            },
            Screen(name: "10-diff", size: tall) { model in
                model.sidebarSelection = .running
                model.selectedRunId = DemoFixtures.liveRunId
                model.selectedFile = "src/signup/validate.ts"
            },
            // The "Falhas" chip: rejected and failed runs only.
            Screen(name: "11-lista-falhas", size: tall) { model in
                model.sidebarSelection = .all
                model.listFilter = .failed
                model.selectedRunId = "20261005-093011-a3f0"
            },
            // An orchestra task: the project folder and the task branch, not the removed worktree.
            Screen(name: "12-tarefa-da-orquestra", size: tall, manyProjects: true) { model in
                DemoOrchestra.configure(model)
                model.sidebarSelection = .all
                model.selectedRunId = "20261008-153000-orqt"
            },
            Screen(name: "13-compositor", size: tall, playsLive: false) { model in
                model.composer.composer = RunComposer(directory: "\(DemoFixtures.home)/notchestra-teste")
                model.composer.loadTemplate(DemoComposer.fizzTemplate)
                model.compose()
            },
            Screen(name: "14-compositor-vazio", size: tall, playsLive: false) { model in
                model.composer.composer = RunComposer()
                model.compose()
            },
            Screen(name: "15-compositor-pasta-suja", size: tall, playsLive: false) { model in
                model.composer.composer = RunComposer(
                    directory: "\(DemoFixtures.home)/site-pessoal",
                    task: "Add a dark mode toggle to the header that remembers the choice",
                    criteria: ["Follows the system setting by default", "Choice survives a reload"],
                    executor: "kiro", reviewer: "codex", maxRounds: 4
                )
                model.compose()
            },
            Screen(name: "16-compositor-orquestra", size: tall, playsLive: false) { model in
                DemoOrchestra.configure(model)
                model.orchestras.setDemo(records: [], states: [:], live: nil)
                model.composer.composer = RunComposer(
                    directory: "\(DemoFixtures.home)/notchestra-teste",
                    task: "Adicionar carrinho de compras com cupom de desconto: modelo, API, tela, testes e documentação."
                )
                model.composer.mode = .orchestra
                model.compose()
            },
            Screen(name: "17-agentes", size: CGSize(width: 1440, height: 1240), playsLive: false) { model in
                showAgent("kiro", in: model)
                model.agents.test("kiro")
            },
            Screen(name: "18-agentes-sessao-expirada", size: CGSize(width: 1440, height: 1240), playsLive: false) { model in
                showAgent("claude", in: model)
                model.agents.test("claude")
            },
            Screen(name: "19-sessao", size: tall, playsLive: false) { model in
                model.sidebarSelection = .session(DemoSessions.claudeId)
            },
            Screen(name: "20-sessao-revisao", size: tall, playsLive: false) { model in
                DemoSessions.showReview(model, .rejected)
            },
            Screen(name: "21-nova-sessao", size: tall, playsLive: false) { model in
                model.sessions.draft = NewSessionDraft(agentId: "kiro", directory: "\(DemoFixtures.home)/api-pagamentos")
                model.sidebarSelection = .newSession
            },
            Screen(name: "22-sidebar-muitos-projetos", size: tall, manyProjects: true) { model in
                DemoOrchestra.configure(model)
                model.showsAllProjects = true
                model.sidebarSelection = .project(DemoOrchestra.directory)
            },
        ]
    }

    /// Fase 3.4, passo 5: the orchestra on the MASTER (`Palco.dc.html`): stage, score, approval mode
    /// and decisions. Rendered with the other `fase-3-4` screens.
    /// Fase 4.1, step 8: the router's reason by level and cost, and the run warnings for a service
    /// error that ran again and for a reviewer that rewrote a lock file. Step 9: the cost. Step 10:
    /// the lean approval, the clean score, the stage and a task's own terminal window. The plan
    /// screens of steps 8 and 9 open on the full editor (`initialPlanEditing`), as they were taken.
    /// (`scripts/snapshots.sh docs/screens/fase-4-1 "" fase-4-1`).
    static var efficiencyScreens: [Screen] {
        [
            // Each card says why the router picked the agent: level, cost, the demoted Kiro Auto.
            Screen(name: "01-plano-motivo-por-custo", size: CGSize(width: 1680, height: 1000), playsLive: false) { model in
                DemoOrchestra.configure(model, variant: .approval)
                model.orchestras.initialPlanEditing = true
                model.showOrchestra(DemoOrchestra.approvalId)
            },
            // The inspector of T1 shows the whole reason.
            Screen(name: "02-plano-motivo-completo", size: CGSize(width: 1680, height: 1400), playsLive: false) { model in
                DemoOrchestra.configure(model, variant: .approval)
                model.orchestras.initialPlanEditing = true
                model.orchestras.initialPlanSelection = "t1"
                model.showOrchestra(DemoOrchestra.approvalId)
            },
            // Step 9: the estimated cost of the plan, per task on the cards and per agent on top.
            Screen(name: "04-plano-custo-estimado", size: CGSize(width: 1680, height: 1400), playsLive: false) { model in
                DemoOrchestra.configure(model, variant: .approval)
                model.orchestras.initialPlanEditing = true
                model.orchestras.initialPlanSelection = "t3"
                model.showOrchestra(DemoOrchestra.approvalId)
            },
            // Step 9: at the end, estimated and real per agent (Kiro not measured).
            Screen(name: "05-resultado-custo-real", size: CGSize(width: 1680, height: 1300), playsLive: false) { model in
                DemoOrchestra.configure(model, variant: .running)
                model.showOrchestra(DemoOrchestra.finishedId)
            },
            // Avisos: the executor ran again after "dispatch failure"; Package.resolved was put back.
            Screen(name: "03-execucao-erro-passageiro-e-lock", size: CGSize(width: 1280, height: 900), playsLive: false) { model in
                model.sidebarSelection = .all
                model.selectedRunId = DemoFixtures.robustRunId
            },
            // Step 10: the lean approval, totals and one row per task.
            Screen(name: "06-aprovacao-enxuta", size: CGSize(width: 1440, height: 900), playsLive: false) { model in
                DemoOrchestra.configure(model, variant: .approval)
                model.showOrchestra(DemoOrchestra.approvalId)
            },
            // Step 10: the details of T3 open inside its row (criteria, why, router, dependencies, agents).
            Screen(name: "07-aprovacao-enxuta-detalhes", size: CGSize(width: 1440, height: 1000), playsLive: false) { model in
                DemoOrchestra.configure(model, variant: .approval)
                model.orchestras.initialPlanExpanded = ["t3"]
                model.showOrchestra(DemoOrchestra.approvalId)
            },
            // Step 10: the score as a workflow, clean cards (title, agent and model, state, cost).
            Screen(name: "08-partitura-limpa", size: CGSize(width: 1680, height: 900), playsLive: false) { model in
                DemoOrchestra.configure(model, variant: .stage(.reviewing))
                model.showOrchestra(DemoStage.id)
                model.orchestras.pickView(.score, of: DemoStage.id)
            },
            // Step 10: the stage with less text over each live log, and "Abrir terminal" on each tile.
            Screen(name: "09-palco-cabecalho-enxuto", size: CGSize(width: 1680, height: 1000), playsLive: false) { model in
                DemoOrchestra.configure(model, variant: .stage(.reviewing))
                model.showOrchestra(DemoStage.id)
            },
            // Step 10: the separate terminal window of one task (executor and reviewer in tabs).
            Screen(name: "10-terminal-separado", size: CGSize(width: 900, height: 620), playsLive: false, content: { model in
                AnyView(TaskTerminalWindow(
                    target: TaskTerminalTarget(orchestraId: DemoStage.id, taskId: "t3"), main: model, managesDock: false
                ) {})
            }) { model in
                DemoOrchestra.configure(model, variant: .stage(.reviewing))
            },
            // Step 11: talking to the maestro in a terminal, the plan it wrote next to it, ready to approve.
            Screen(name: "11-maestro-conversa-plano", size: CGSize(width: 1680, height: 1000), playsLive: false) { model in
                DemoSessions.showMaestro(model, .ready(DemoSessions.maestroPlan()))
            },
            // Step 11: the file the maestro wrote is not a plan that can run; it writes it again.
            Screen(name: "12-maestro-conversa-plano-invalido", size: CGSize(width: 1680, height: 1000), playsLive: false) { model in
                DemoSessions.showMaestro(
                    model, .invalid("Score is not valid: Task t3 depends on t9, which does not exist."),
                    notice: "O maestro mexeu no projeto (src/styles/tokens.css) e as mudanças foram desfeitas. Ele só pode ler."
                )
            },
            // Step 11: "Conversar com o maestro" in the composer, next to "Planejar orquestra".
            Screen(name: "13-compositor-conversar", size: CGSize(width: 1280, height: 1240), playsLive: false) { model in
                DemoOrchestra.configure(model)
                model.orchestras.setDemo(records: [], states: [:], live: nil)
                model.composer.composer = RunComposer(directory: "\(DemoFixtures.home)/site-pessoal", task: DemoSessions.maestroRequest)
                model.composer.mode = .orchestra
                model.compose()
            },
            // Step 11: T5 taken over on the stage ("Com você") and "Assumir" on the tiles that play.
            Screen(name: "14-palco-tarefa-assumida", size: CGSize(width: 1680, height: 1000), playsLive: false) { model in
                DemoOrchestra.configure(model, variant: .stage(.takenOver))
                model.showOrchestra(DemoStage.id)
            },
            // Step 11: the taken over task's session: the executor resumed in the worktree, the task on the side.
            Screen(name: "15-tarefa-assumida-sessao", size: CGSize(width: 1680, height: 1000), playsLive: false) { model in
                DemoSessions.showTakeOver(model, exited: false)
            },
            // Step 11: the session closed: Mandar para revisão, Marcar como pronta or Descartar mudanças.
            Screen(name: "16-tarefa-assumida-decidir", size: CGSize(width: 1680, height: 1000), playsLive: false) { model in
                DemoSessions.showTakeOver(model, exited: true)
            },
        ]
    }

    /// Fase 4.2, step 12: the orchestra on top of the stage, four agents in different poses, open and
    /// collapsed, and the musicians in every pose and instrument
    /// (`scripts/snapshots.sh docs/screens/fase-4-2 "" fase-4-2`).
    static var publicScreens: [Screen] {
        [
            Screen(name: "01-palco-orquestra", size: CGSize(width: 1680, height: 1300), playsLive: false) { model in
                DemoOrchestra.configure(model, variant: .stage(.orchestra))
                model.showOrchestra(DemoStage.id)
            },
            Screen(name: "02-palco-orquestra-recolhido", size: CGSize(width: 1680, height: 1000), playsLive: false) { model in
                DemoOrchestra.configure(model, variant: .stage(.orchestra))
                model.orchestras.showsPit = false
                model.showOrchestra(DemoStage.id)
            },
            Screen(name: "03-musicos", size: MusicianGallery.size, playsLive: false, content: { _ in
                AnyView(MusicianGallery().frame(width: MusicianGallery.size.width, height: MusicianGallery.size.height))
            }) { _ in },
        ] + setupScreens + publishScreens + demoScreens
    }

    /// Fase 4.2, step 15: frames of the demo mode (`--demo-orchestra`), from the same script the app
    /// plays: the plan, four agents playing, the reviewer catching a problem, and the summary.
    static var demoScreens: [Screen] {
        let frames: [(String, DemoOrchestraScript.Moment, CGFloat)] = [
            ("11-demo-plano", .plan, 1000), ("12-demo-palco", .playing, 1300),
            ("13-demo-revisor-pega-problema", .caught, 1300), ("14-demo-resumo", .summary, 1720),
        ]
        return frames.map { name, moment, height in
            Screen(name: name, size: CGSize(width: 1680, height: height), playsLive: false) { model in
                DemoOrchestra.configureDemoMode(model, at: moment)
            }
        }
    }

    /// Fase 4.2, step 14: the summary card at the end with "Copiar imagem" and "Abrir PR" (ready,
    /// gh missing, opened), and the tests that still fail after their correction wave.
    static var publishScreens: [Screen] {
        let size = CGSize(width: 1680, height: 1720)
        let branch = "notchestra/orq-\(DemoOrchestra.summaryId)"
        let cases: [(String, OrchestraModel.PullRequestStatus)] = [
            ("07-resumo-pr-pronto", .ready(.ready(remoteName: "origin", remote: GitHubRemote(owner: "breno", repository: "loja-online")))),
            ("08-resumo-pr-sem-gh", .unavailable(.ghMissing)),
            ("09-resumo-pr-aberto", .opened(PullRequestInfo(
                url: "https://github.com/breno/loja-online/pull/42", branch: branch, base: "main"
            ))),
        ]
        return cases.map { name, status in
            Screen(name: name, size: size, playsLive: false) { model in
                DemoOrchestra.configure(model, variant: .summary(status))
                model.showOrchestra(DemoOrchestra.summaryId)
            }
        } + [
            Screen(name: "10-testes-falharam-decisao", size: CGSize(width: 1680, height: 1300), playsLive: false) { model in
                DemoOrchestra.configure(model, variant: .testsFailed)
                model.showOrchestra(DemoOrchestra.testsId)
                model.orchestras.pickView(.score, of: DemoOrchestra.testsId)
            },
        ]
    }

    /// Fase 4.2, step 13: the three screens of the first use assistant.
    static var setupScreens: [Screen] {
        let steps: [(String, SetupWizardModel.Step)] = [
            ("04-primeiro-uso-agentes", .agents), ("05-primeiro-uso-arquivos", .files), ("06-primeiro-uso-exemplo", .demo),
        ]
        return steps.map { name, step in
            // The files screen scrolls in the window; the snapshot shows all of it.
            let size = CGSize(width: SetupWizardView.size.width, height: step == .files ? 940 : SetupWizardView.size.height)
            return Screen(name: name, size: size, playsLive: false, content: { _ in
                AnyView(SetupWizardView(model: DemoSetup.model(step: step), managesDock: false, height: size.height))
            }) { _ in }
        }
    }

    static var orchestraDesignScreens: [Screen] {
        let wide = CGSize(width: 1680, height: 1000)
        return [
            Screen(name: "25-palco-rodando", size: wide, playsLive: false) { model in
                DemoOrchestra.configure(model, variant: .stage(.running))
                model.showOrchestra(DemoStage.id)
            },
            Screen(name: "26-palco-revisando", size: wide, playsLive: false) { model in
                DemoOrchestra.configure(model, variant: .stage(.reviewing))
                model.showOrchestra(DemoStage.id)
            },
            Screen(name: "27-palco-decisao", size: wide, playsLive: false) { model in
                DemoOrchestra.configure(model, variant: .stage(.decision))
                model.showOrchestra(DemoStage.id)
            },
            Screen(name: "28-palco-concluidas", size: wide, playsLive: false) { model in
                DemoOrchestra.configure(model, variant: .stage(.done))
                model.showOrchestra(DemoStage.id)
            },
            // The same stage as the score: cards with the border in the channel of the agent playing.
            Screen(name: "29-partitura-palco", size: wide, playsLive: false) { model in
                DemoOrchestra.configure(model, variant: .stage(.reviewing))
                model.showOrchestra(DemoStage.id)
                model.orchestras.pickView(.score, of: DemoStage.id)
            },
            Screen(name: "30-partitura-rodando", size: wide, playsLive: false) { model in
                DemoOrchestra.configure(model)
                model.showOrchestra(DemoOrchestra.runningId)
                model.orchestras.pickView(.score, of: DemoOrchestra.runningId)
            },
            Screen(name: "31-partitura-concluida", size: wide, playsLive: false) { model in
                DemoOrchestra.configure(model)
                model.showOrchestra(DemoOrchestra.finishedId)
            },
            // A task failed: the decisions panel above the score.
            Screen(name: "32-partitura-decisao", size: wide, playsLive: false) { model in
                DemoOrchestra.configure(model, variant: .decision)
                model.showOrchestra(DemoOrchestra.failedId)
                model.orchestras.pickView(.score, of: DemoOrchestra.failedId)
            },
            Screen(name: "33-plano-para-aprovar", size: wide, playsLive: false) { model in
                DemoOrchestra.configure(model, variant: .approval)
                model.orchestras.initialPlanEditing = true
                model.showOrchestra(DemoOrchestra.approvalId)
            },
            Screen(name: "34-plano-editando-tarefa", size: CGSize(width: 1680, height: 1400), playsLive: false) { model in
                DemoOrchestra.configure(model, variant: .approval)
                model.orchestras.initialPlanEditing = true
                model.orchestras.initialPlanSelection = "t3"
                model.showOrchestra(DemoOrchestra.approvalId)
            },
        ]
    }

    /// Fase 3.4, passo 6: the mascot in its five poses, the island in the six states of
    /// `Notch.dc.html` (plus the orchestra on hover) and the empty states with the mascot.
    static var mascotScreens: [Screen] {
        let island = IslandGallery.islandSize
        var screens = [
            Screen(name: "35-mascote", size: IslandGallery.mascotSize, playsLive: false, content: { _ in
                AnyView(MascotGallery().frame(width: IslandGallery.mascotSize.width, height: IslandGallery.mascotSize.height))
            }) { _ in },
            // Step 7: the motions at their key frames (a snapshot cannot show motion).
            Screen(name: "48-movimento", size: MotionGallery.size, playsLive: false, content: { _ in
                AnyView(MotionGallery().frame(width: MotionGallery.size.width, height: MotionGallery.size.height))
            }) { _ in },
        ]
        let states: [(String, IslandGallery.State)] = [
            ("36-ilha-compacta", .compact), ("37-ilha-expandida", .expanded), ("38-ilha-pedindo-plano", .asking),
            ("39-ilha-pedindo-tarefa", .askingTask), ("40-ilha-aprovado", .approved), ("41-ilha-sem-aprovacao", .rejected),
            ("42-ilha-parada-limites", .limits), ("43-ilha-orquestra", .orchestra),
        ]
        for (name, state) in states {
            screens.append(Screen(name: name, size: island, playsLive: false, content: { model in
                AnyView(IslandGalleryPage(state: state, viewModel: IslandGallery.viewModel(state), usage: model.usage)
                    .frame(width: island.width, height: island.height))
            }) { _ in })
        }
        let tall = CGSize(width: 1440, height: 900)
        screens += [
            Screen(name: "44-lista-vazia", size: tall, playsLive: false, emptyHistory: true) { model in
                model.sidebarSelection = .all
            },
            Screen(name: "45-orquestras-vazia", size: tall, playsLive: false) { model in
                DemoOrchestra.configure(model)
                model.orchestras.setDemo(records: [], states: [:], live: nil)
                model.sidebarSelection = .orchestras
            },
            // A finished orchestra on the stage: no tile left, the mascot in bravo.
            Screen(name: "46-palco-sem-tarefas", size: CGSize(width: 1680, height: 1000), playsLive: false) { model in
                DemoOrchestra.configure(model)
                model.showOrchestra(DemoOrchestra.finishedId)
                model.orchestras.pickView(.stage, of: DemoOrchestra.finishedId)
            },
            // The maestro planning: the mascot conducts above its lines.
            Screen(name: "47-maestro-planejando", size: CGSize(width: 1680, height: 1000), playsLive: false) { model in
                DemoOrchestra.configure(model, variant: .stage(.planning))
                model.showOrchestra(DemoStage.id)
            },
        ]
        return screens
    }

    /// A `ClaudeLimitsModel` over a settings.json in the demo folder (the real one is never touched).
    private static func limitsModel(root: URL, name: String, statusLine: String?) -> ClaudeLimitsModel {
        let dir = root.appendingPathComponent("claude-\(name)", isDirectory: true)
        let settings = dir.appendingPathComponent(".claude/settings.json")
        try? FileManager.default.createDirectory(at: settings.deletingLastPathComponent(), withIntermediateDirectories: true)
        var json = #"{"model": "opus", "theme": "dark""#
        if let statusLine { json += #", "statusLine": {"type": "command", "command": "\#(statusLine)"}"# }
        try? (json + "}\n").write(to: settings, atomically: true, encoding: .utf8)
        let support = dir.appendingPathComponent("Application Support/Notchestra", isDirectory: true)
        return ClaudeLimitsModel(setup: ClaudeStatusLineSetup(
            settingsFile: settings,
            scriptFile: support.appendingPathComponent("bin/claude-statusline.sh"),
            usageFile: support.appendingPathComponent("usage/claude.json"),
            stateFile: support.appendingPathComponent("usage/claude-statusline-setup.json"),
            backupDirectory: support.appendingPathComponent("backups")
        ))
    }

    /// Ajustes on the MASTER: the shortcut and the limits sections (Fase 3.4, passo 4).
    static func designSettingsScreens(root: URL) -> [Screen] {
        [
            settings("23-ajustes-atalho") { _ in },
            limitsSettings("24-ajustes-limites", root: root, statusLine: nil) { limits in
                limits.review()
                limits.confirm()
            },
        ]
    }

    private static func limitsSettings(
        _ name: String, root: URL, statusLine: String?, setup: @escaping (ClaudeLimitsModel) -> Void
    ) -> Screen {
        Screen(name: name, size: CGSize(width: 500, height: 560), playsLive: false, content: { _ in
            let shortcuts = ShortcutSettingsModel(registrar: FakeHotKeyRegistrar(), url: nil)
            shortcuts.activate()
            let limits = limitsModel(root: root, name: name, statusLine: statusLine)
            setup(limits)
            return AnyView(SettingsView(shortcuts: shortcuts, claudeLimits: limits, managesDock: false)
                .scrollContentBackground(.hidden)
                .padding(.top, 28)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .background(Theme.window))
        }) { _ in }
    }

    private static func settings(
        _ name: String, registrar: FakeHotKeyRegistrar = FakeHotKeyRegistrar(),
        setup: @escaping (ShortcutSettingsModel) -> Void
    ) -> Screen {
        Screen(name: name, size: CGSize(width: 500, height: 360), playsLive: false, content: { _ in
            let shortcuts = ShortcutSettingsModel(registrar: registrar, url: nil)
            shortcuts.activate()
            setup(shortcuts)
            // The real Ajustes window has no full size content: keep the form below the title bar. The
            // scroll view's own background renders light off screen even in dark mode, so the window
            // color is drawn by SwiftUI instead.
            return AnyView(SettingsView(shortcuts: shortcuts, managesDock: false)
                .scrollContentBackground(.hidden)
                .padding(.top, 28)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .background(Theme.window))
        }) { _ in }
    }

    private static func showAgent(_ id: String?, in model: MainWindowModel) {
        model.sidebarSelection = .agents
        model.agents.reload()
        if let id { model.agents.selectedId = id }
    }

    static func render(to directory: URL, only filter: String? = nil, set: String? = nil) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let fixture = DemoFixtures.make()
        defer { try? FileManager.default.removeItem(at: fixture.root) }

        let list = switch set {
        case "fase-3-2": sessionScreens
        case "fase-3-3": limitsScreens(root: fixture.root)
        case "fase-4": orchestraScreens
        case "fase-4-1": efficiencyScreens
        case "fase-4-2": publicScreens
        case "fase-3-4": designScreens + windowScreens + designSettingsScreens(root: fixture.root) + orchestraDesignScreens + mascotScreens
        default: screens
        }
        if set == "fase-3-3" { renderLimitsIsland(to: directory) }
        if set == "fase-4" { renderOrchestraIsland(to: directory) }
        if set == "fase-4" { DemoFixtures.writeStreamRun(to: fixture.store) }
        if set == "fase-4-1" { DemoFixtures.writeRobustRun(to: fixture.store) }
        let screens = list.filter { screen in filter.map { screen.name.contains($0) } ?? true }
        let crowded = screens.contains(where: \.manyProjects) ? DemoFixtures.make(manyProjects: true) : nil
        defer { if let crowded { try? FileManager.default.removeItem(at: crowded.root) } }
        for screen in screens {
            for dark in [false, true] {
                let emptyStore = RunStore(root: fixture.root.appendingPathComponent("empty-runs", isDirectory: true),
                                          orchestras: fixture.root.appendingPathComponent("empty-orchestras", isDirectory: true))
                let run = RunViewModel(store: screen.emptyHistory ? emptyStore : screen.manyProjects ? crowded!.store : fixture.store)
                // The reviewing lines land just before the capture (setup + 1.2 s), so the meter is up.
                if screen.playsLive {
                    DemoFixtures.playLive(on: run, now: Date().addingTimeInterval(screen.liveReviewing ? 1.2 : 0), reviewing: screen.liveReviewing)
                }
                let model = MainWindowModel(run: run, defaults: nil)
                model.changesProvider = DemoFixtures.changes
                model.diffProvider = DemoDiffs.diff
                DemoComposer.configure(model, root: fixture.root)
                DemoAgents.configure(model, root: fixture.root)
                DemoSessions.configure(model)
                DemoUsage.configure(model.usage)
                screen.setup(model)
                let url = directory.appendingPathComponent("\(screen.name)-\(dark ? "escuro" : "claro").png")
                if let content = screen.content {
                    capture(content(model), size: screen.size, dark: dark, to: url)
                } else {
                    capture(MainWindow(model: model, managesDock: false), size: screen.size, dark: dark, to: url,
                            redrawsClipViews: false, isReady: { isLoaded(model) })
                }
            }
        }
    }

    /// The run list is read and the selected run (if any) has its detail.
    private static func isLoaded(_ model: MainWindowModel) -> Bool {
        guard model.hasLoaded, ChangedFilesPanel.pendingLoads == 0 else { return false }
        guard model.selectedRunId != nil, model.sidebarSelection != .orchestras else { return true }
        return model.selectedDetail != nil
    }

    private static let readyTimeout: TimeInterval = 10

    /// The orchestra in the island: plan ready, a decision, progress (compact and hover) and the result.
    private static func renderOrchestraIsland(to directory: URL) {
        let now = Date()
        let done = DemoOrchestra.finished(now: now)
        IslandRendering.isSnapshot = true
        defer { IslandRendering.isSnapshot = false }
        // Progress on the stage orchestra: the hover shows the last action of each agent.
        let (stageState, stage) = DemoStage.make(.running, now: now)
        let cases: [(String, OrchestraState, IslandMode, OrchestraStage)] = [
            ("10-ilha-plano-pronto", DemoOrchestra.awaitingApproval(now: now), .orchestraApproval, OrchestraStage()),
            ("11-ilha-decisao", DemoOrchestra.failed(now: now), .orchestraApproval, OrchestraStage()),
            ("12-ilha-progresso", stageState, .orchestraCompact, stage),
            ("13-ilha-progresso-hover", stageState, .orchestraExpanded, stage),
            ("14-ilha-resultado", done, .orchestraResult, OrchestraStage()),
        ]
        for (label, state, mode, stage) in cases {
            for (suffix, hasNotch, scheme) in [("notch", true, ColorScheme.dark), ("flutuante-claro", false, .light), ("flutuante-escuro", false, .dark)] {
                let viewModel = RunViewModel()
                viewModel.setCatalog(DemoOrchestra.catalog)
                viewModel.setOrchestra(state)
                viewModel.setOrchestraStage(stage)
                let presentation = IslandPresentation()
                presentation.mode = mode
                presentation.hasNotch = hasNotch
                let view = IslandExpandedView(viewModel: viewModel, presentation: presentation)
                    .padding(15)
                    .background(hasNotch ? AnyShapeStyle(Color.black) : AnyShapeStyle(scheme == .dark ? Color(white: 0.17) : Color(white: 0.93)))
                    .environment(\.colorScheme, scheme)
                let renderer = ImageRenderer(content: view)
                renderer.scale = 2
                guard let image = renderer.nsImage, let tiff = image.tiffRepresentation,
                      let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
                else { continue }
                try? png.write(to: directory.appendingPathComponent("\(label)-\(suffix).png"))
            }
        }
    }

    /// The idle island with the limits, on the notch (black) and floating (light and dark).
    private static func renderLimitsIsland(to directory: URL) {
        for (variant, label) in [(DemoUsage.Variant.normal, "07-ilha-limites"), (.problems, "08-ilha-limites-sem-dados")] {
            for (suffix, hasNotch, scheme) in [("notch", true, ColorScheme.dark), ("flutuante-claro", false, .light), ("flutuante-escuro", false, .dark)] {
                let usage = UsageModel.inert()
                DemoUsage.configure(usage, variant)
                let presentation = IslandPresentation()
                presentation.mode = .limits
                presentation.hasNotch = hasNotch
                let view = IslandExpandedView(viewModel: RunViewModel(), presentation: presentation, usage: usage)
                    .padding(15)
                    .background(hasNotch ? AnyShapeStyle(Color.black) : AnyShapeStyle(scheme == .dark ? Color(white: 0.17) : Color(white: 0.93)))
                    .environment(\.colorScheme, scheme)
                let renderer = ImageRenderer(content: view)
                renderer.scale = 2
                guard let image = renderer.nsImage, let tiff = image.tiffRepresentation,
                      let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
                else { continue }
                try? png.write(to: directory.appendingPathComponent("\(label)-\(suffix).png"))
            }
        }
    }

    /// Hosts `view` in an off-screen window, lets SwiftUI settle and writes the whole window (title bar
    /// and toolbar included) to a PNG.
    /// - Parameter redrawsClipViews: draw every clip view again after the root pass, for a grouped Form
    ///   (Ajustes), whose scroll pocket mask erases it. Off for the main window, whose own scroll views
    ///   render in the root pass and would be drawn twice.
    /// - Parameter isReady: true once the data on screen has loaded from disk. The capture waits for it
    ///   (up to `readyTimeout`) before the settle, so a slow load never leaves a spinner or an empty list.
    static func capture<V: View>(
        _ view: V, size: CGSize, dark: Bool, to url: URL, settle: TimeInterval = 2, redrawsClipViews: Bool = true,
        isReady: () -> Bool = { true }
    ) {
        let window = OffscreenWindow(
            contentRect: CGRect(origin: CGPoint(x: -30000, y: -30000), size: size),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.title = "Notchestra"
        // As the real window (`.windowStyle(.hiddenTitleBar)`): the content runs under the title bar.
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        // Still frames: no animation runs (a swap or an entrance would be caught halfway).
        let host = NSHostingView(rootView: view
            .environment(\.rendersMotionStill, true)
            .transaction { $0.disablesAnimations = true })
        host.sceneBridgingOptions = [.all]
        window.contentView = host
        window.setContentSize(size)
        window.orderFrontRegardless()
        let deadline = Date().addingTimeInterval(readyTimeout)
        while !isReady(), Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        RunLoop.main.run(until: Date().addingTimeInterval(settle))
        // Loads started by views that appeared during the settle (the changed files panel).
        while !isReady(), Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))

        if let frameView = window.contentView?.superview, let png = renderLayers(of: frameView, dark: dark, redrawsClipViews: redrawsClipViews) {
            try? png.write(to: url)
        }
        window.orderOut(nil)
        window.close()
    }

    /// Renders the layer tree. `cacheDisplay` skips content inside vibrancy views (the sidebar), the
    /// layer tree does not. Materials have nothing behind them off screen, so a window background is
    /// painted first.
    private static func renderLayers(of view: NSView, dark: Bool, redrawsClipViews: Bool) -> Data? {
        view.layoutSubtreeIfNeeded()
        view.displayIfNeeded()
        guard let layer = view.layer else { return nil }
        let scale: CGFloat = 2
        let size = view.bounds.size
        guard let context = CGContext(
            data: nil, width: Int(size.width * scale), height: Int(size.height * scale), bitsPerComponent: 8,
            bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.scaleBy(x: scale, y: scale)
        context.setFillColor(dark ? CGColor(gray: 0.16, alpha: 1) : CGColor(gray: 0.93, alpha: 1))
        context.fill(CGRect(origin: .zero, size: size))
        layer.render(in: context)
        // Liquid Glass (macOS 26) renders through backdrop/portal layers that stay empty off screen.
        // Paint a stand-in platter for each glass view and draw its content on top.
        for glass in glassViews(in: view) {
            let rect = glass.convert(glass.bounds, to: view)
            let radius = min(rect.height / 2, glass.className.contains("Concentric") ? 18 : rect.height / 2)
            context.saveGState()
            // The glass drawing from the root pass leaves stray pixels around the rounded corners and
            // in the margin between the platter and the window edge.
            if glass.className.contains("Concentric") {
                context.setFillColor(dark ? CGColor(gray: 0.16, alpha: 1) : CGColor(gray: 0.93, alpha: 1))
                context.fill(CGRect(x: rect.minX - 8, y: rect.minY - 8, width: rect.width + 8, height: rect.height + 16)
                    .intersection(view.bounds))
            }
            let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
            context.addPath(path)
            context.setFillColor(dark ? CGColor(gray: 0.24, alpha: 1) : CGColor(gray: 0.985, alpha: 1))
            context.fillPath()
            context.addPath(path)
            context.setStrokeColor(dark ? CGColor(gray: 1, alpha: 0.12) : CGColor(gray: 0, alpha: 0.08))
            context.setLineWidth(0.5)
            context.strokePath()
            context.restoreGState()
            for content in hostingViews(in: glass) {
                drawLayer(of: content, in: view, context: context)
                // List rows inside glass are not part of the hosting view's rendered layer tree.
                for row in views(in: content, named: "ListTableRowView") {
                    // Rows prepared outside the visible part of the list (below a fixed footer) must
                    // stay hidden, as on screen.
                    context.saveGState()
                    if let scroll = row.enclosingScrollView {
                        context.clip(to: flipped(scroll.convert(scroll.bounds, to: view), in: view))
                    }
                    drawLayer(of: row, in: view, context: context)
                    context.restoreGState()
                }
            }
        }
        // A grouped Form outside glass (Ajustes) has the same scroll pocket mask, which erases the form in
        // the root pass: draw its document view again on its own.
        // The main window's scroll views are drawn the same way: their document at its place, clipped
        // to the visible part (drawing the clip view itself misplaced a document taller than it).
        if glassViews(in: view).isEmpty {
            for clip in views(in: view, named: "NSClipView") {
                if redrawsClipViews {
                    drawLayer(of: clip, in: view, context: context)
                } else if let document = (clip as? NSClipView)?.documentView, !(document is NSTextView) {
                    context.saveGState()
                    context.clip(to: flipped(clip.convert(clip.bounds, to: view), in: view))
                    drawLayer(of: document, in: view, context: context)
                    context.restoreGState()
                }
            }
        }
        // SwiftTerm draws in `draw(_:)`, which the layer pass leaves blank: draw the terminals directly.
        for terminal in views(in: view, named: "InputTerminalView") {
            drawDirectly(terminal, in: view, context: context)
        }
        // Toolbar items sit next to their glass platter, not inside it: draw them again on top.
        for item in views(in: view, named: "ToolbarItemHostingView") {
            drawLayer(of: item, in: view, context: context)
        }
        guard let image = context.makeImage() else { return nil }
        return NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    }

    /// `rect` in the bottom-up coordinates of the bitmap context when `root` is flipped.
    private static func flipped(_ rect: CGRect, in root: NSView) -> CGRect {
        guard root.isFlipped else { return rect }
        return CGRect(x: rect.minX, y: root.bounds.height - rect.maxY, width: rect.width, height: rect.height)
    }

    private static func glassViews(in view: NSView) -> [NSView] {
        if view.className.contains("GlassEffectView") { return view.isHidden ? [] : [view] }
        return view.subviews.filter { !$0.isHidden }.flatMap { glassViews(in: $0) }
    }

    private static func views(in view: NSView, named name: String) -> [NSView] {
        view.subviews.filter { !$0.isHidden }.flatMap { sub in
            sub.className.contains(name) ? [sub] : views(in: sub, named: name)
        }
    }

    /// Content inside a glass view: the SwiftUI hosting views (toolbar items, sidebar column).
    private static func hostingViews(in view: NSView) -> [NSView] {
        view.subviews.filter { !$0.isHidden }.flatMap { sub -> [NSView] in
            let name = sub.className
            // `_NSCoreHostingView` is the glass drawing itself, which would cover the content.
            if name.contains("NSCoreHostingView") { return [] }
            if name.contains("HostingView") { return [sub] }
            return hostingViews(in: sub)
        }
    }

    /// Draws one subview at its place in `root` from its layer tree (glass content keeps its layers,
    /// but they are not reachable from the window's root layer).
    ///
    /// The layer is rendered into its own transparent image first and then composited: some layers
    /// (the scroll pocket mask uses `destIn`) erase what is under them, which in the shared context
    /// wiped the platter and left the dark sidebar transparent (shown as white).
    private static func drawLayer(of view: NSView, in root: NSView, context: CGContext) {
        guard let layer = view.layer else { return }
        let rect = view.convert(view.bounds, to: root)
        let scale: CGFloat = 2
        let width = Int(rect.width * scale), height = Int(rect.height * scale)
        guard width > 0, height > 0, let layerContext = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return }
        // The layer is drawn top-down; the bitmap context is bottom-up.
        layerContext.translateBy(x: 0, y: CGFloat(height))
        layerContext.scaleBy(x: scale, y: -scale)
        layer.render(in: layerContext)
        guard let image = layerContext.makeImage() else { return }
        context.draw(image, in: rect)
    }

    private static func drawDirectly(_ view: NSView, in root: NSView, context: CGContext) {
        let rect = view.convert(view.bounds, to: root)
        guard rect.width > 0, rect.height > 0, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        guard let image = rep.cgImage else { return }
        context.saveGState()
        context.setFillColor(TerminalStyle.background.cgColor)
        context.fill(rect)
        context.draw(image, in: rect)
        context.restoreGState()
    }

    /// Lets the window live outside the visible screens.
    private final class OffscreenWindow: NSWindow {
        override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    }
}
#endif
