#if DEBUG
import Foundation
import NotchestraCore

/// Debug only: sessions for the snapshots. No process is started; the terminals show canned output
/// that looks like the agents' interactive screens.
@MainActor
enum DemoSessions {
    static let claudeId = UUID(uuidString: "00000000-0000-0000-0000-00000000C1A0")!
    static let kiroId = UUID(uuidString: "00000000-0000-0000-0000-00000000C1A1")!
    static let exitedId = UUID(uuidString: "00000000-0000-0000-0000-00000000C1A2")!
    static let maestroId = UUID(uuidString: "00000000-0000-0000-0000-00000000C1A3")!
    static let takeOverId = UUID(uuidString: "00000000-0000-0000-0000-00000000C1A4")!

    static let claudeLaunch = SessionLaunch(executable: "/opt/homebrew/bin/claude", arguments: [], environment: [], workingDirectory: "")
    static let kiroLaunch = SessionLaunch(executable: "/Users/breno/.local/bin/kiro-cli", arguments: ["chat"], environment: [], workingDirectory: "")

    /// Adds three sessions: Claude running (with a reply on screen), Kiro running, and one that exited.
    static func configure(_ model: MainWindowModel, now: Date = Date()) {
        let sessions = model.sessions
        let home = DemoFixtures.home
        sessions.reloadAgents = {}
        let availability = DemoComposer.availability
        sessions.availabilityProvider = { _ in availability }
        sessions.folderExists = { _ in true }
        sessions.recordRecent = { _ in }
        sessions.branchProvider = { path in path.hasSuffix("site-pessoal") ? "feature/dark-mode" : "main" }
        sessions.recentsProvider = {
            ["api-pagamentos", "site-pessoal", "notchestra-teste"].enumerated().map { index, name in
                RecentProjects.Entry(path: "\(home)/\(name)", lastUsed: now.addingTimeInterval(Double(-index) * 86_400 - 3_600))
            }
        }
        sessions.demoLauncher = { session, terminal in
            sessions.updateDemo(session.id) { $0.started(session.agentId == "kiro" ? kiroLaunch : claudeLaunch) }
            terminal.feed(session.agentId == "kiro" ? kiroScreen : claudeScreen)
        }

        sessions.configureReview = { review in
            review.availabilityProvider = { _ in availability }
            review.folderProvider = { _ in demoFolder(now: now) }
        }

        var claude = TerminalSession(id: claudeId, agentId: "claude", agentName: "Claude Code",
                                     workingDirectory: "\(home)/site-pessoal", at: now.addingTimeInterval(-754))
        claude.started(claudeLaunch)
        sessions.addDemo(claude, branch: "feature/dark-mode")
        sessions.terminals[claudeId]?.feed(claudeScreen)

        var kiro = TerminalSession(id: kiroId, agentId: "kiro", agentName: "Kiro",
                                   workingDirectory: "\(home)/api-pagamentos", at: now.addingTimeInterval(-185))
        kiro.started(kiroLaunch)
        sessions.addDemo(kiro, branch: "main")
        sessions.terminals[kiroId]?.feed(kiroScreen)

        var exited = TerminalSession(id: exitedId, agentId: "claude", agentName: "Claude Code",
                                     workingDirectory: "\(home)/notchestra-teste", at: now.addingTimeInterval(-3_900))
        exited.started(claudeLaunch)
        exited.ended(.exited(code: 1), at: now.addingTimeInterval(-3_600))
        sessions.addDemo(exited, branch: "main")
        sessions.terminals[exitedId]?.feed(exitedScreen)
    }

    nonisolated static func demoFolder(now: Date) -> SessionReviewModel.FolderChanges {
        SessionReviewModel.FolderChanges(
            isRepository: true,
            changes: [
                ChangedFile(path: "src/components/Header.astro", status: .modified, additions: 14, deletions: 2),
                ChangedFile(path: "src/components/ThemeToggle.astro", status: .added, additions: 27, deletions: 0),
                ChangedFile(path: "src/scripts/theme.ts", status: .added, additions: 31, deletions: 0),
                ChangedFile(path: "public/icons/moon.png", status: .added, additions: nil, deletions: nil),
            ],
            commits: [
                CommitSummary(hash: "9f2c1a7e", shortHash: "9f2c1a7", subject: "Add theme tokens", date: now.addingTimeInterval(-1_800)),
                CommitSummary(hash: "41b07d3c", shortHash: "41b07d3", subject: "Split header into components", date: now.addingTimeInterval(-7_200)),
                CommitSummary(hash: "e88a0b12", shortHash: "e88a0b1", subject: "Initial site", date: now.addingTimeInterval(-86_400)),
            ]
        )
    }

    static let task = "Add a dark mode toggle to the header that remembers the choice"

    /// Opens the review panel of the Claude session in a given state (snapshots).
    static func showReview(_ model: MainWindowModel, _ state: ReviewDemo, now: Date = Date()) {
        model.sidebarSelection = .session(claudeId)
        guard let review = model.sessions.openReview(claudeId) else { return }
        review.draft = ReviewDraft(
            task: task, criteriaText: "Follows the system setting by default\nChoice survives a reload",
            reviewer: "kiro", scopeKind: state == .commits ? .commits : .uncommitted
        )
        let verdictReject = Verdict(approved: false, summary: "The toggle works, but the stored choice is read after the first paint.", issues: [
            Verdict.Issue(severity: .high, description: "The page flashes light before switching to dark on reload.", file: "src/scripts/theme.ts"),
            Verdict.Issue(severity: .medium, description: "The toggle has no accessible label.", file: "src/components/ThemeToggle.astro"),
            Verdict.Issue(severity: .low, description: "Unused CSS variable --header-shadow."),
        ])
        let start = now.addingTimeInterval(-48)
        let begin: [RunEvent] = [
            .runStarted(runId: "demo-review", workflow: ReviewOnce.name), .roundStarted(round: 1, maxRounds: 1),
            .agentStarted(agentId: "kiro", role: .reviewer),
            .agentOutput(agentId: "kiro", line: "Reading src/scripts/theme.ts"),
            .agentOutput(agentId: "kiro", line: "Running git diff HEAD"),
            .agentOutput(agentId: "kiro", line: "Checking the stored value on reload…"),
        ]
        switch state {
        case .editing, .commits:
            break
        case .reviewing:
            review.playDemo(begin, at: start)
        case .rejected:
            review.playDemo(begin + [
                .agentFinished(agentId: "kiro", exitCode: 0, duration: .seconds(48)),
                .verdict(round: 1, verdictReject), .runFinished(.maxRoundsReached),
            ], at: start)
        case .failed:
            review.playDemo(begin + [
                .agentFinished(agentId: "kiro", exitCode: 1, duration: .seconds(3)), .runFinished(.reviewerFailed),
            ], at: start)
        }
    }

    // MARK: Maestro conversation and taken over task (Fase 4.1, step 11)

    static let maestroRequest = "Modo escuro no site, que lembra a escolha"

    /// The plan the demo maestro wrote to score.json.
    static func maestroPlan() -> Score {
        Score(request: maestroRequest, summary: "Tokens primeiro; o botão e os testes em cima deles; o README por último.", tasks: [
            ScoreTask(id: "t1", title: "Tokens de cor claro e escuro", description: "Variáveis CSS para os dois temas.",
                      criteria: ["As cores vêm de variáveis", "Contraste AA nos dois temas"], kind: .ui, complexity: 2,
                      files: ["src/styles/tokens.css"], role: "Tema", why: "Mudança de estilo localizada."),
            ScoreTask(id: "t2", title: "Botão de tema no cabeçalho", description: "Segue o sistema até o usuário escolher.",
                      criteria: ["Lembra a escolha depois de recarregar", "Sem piscar claro ao abrir"], dependsOn: ["t1"],
                      kind: .ui, complexity: 3, files: ["src/components/ThemeToggle.astro", "src/scripts/theme.ts"], role: "UI"),
            ScoreTask(id: "t3", title: "Testes do botão de tema", criteria: ["Cobre sistema, escolha e reload"], dependsOn: ["t2"],
                      kind: .tests, complexity: 2, files: ["tests/theme.test.ts"], role: "Testes"),
            ScoreTask(id: "t4", title: "Documentar o tema no README", criteria: ["Explica como trocar e onde mudar as cores"],
                      dependsOn: ["t1"], kind: .docs, complexity: 1, files: ["README.md"], role: "Docs"),
        ])
    }

    /// The maestro's session (Claude · Opus) with its plan panel in `state`.
    static func showMaestro(_ model: MainWindowModel, _ state: ScoreFileWatcher.State, notice: String? = nil) {
        DemoOrchestra.configure(model)
        model.orchestras.setDemo(records: [], states: [:], live: nil, router: DemoOrchestra.router)
        let home = DemoFixtures.home
        let support = URL(fileURLWithPath: "/Users/breno/Library/Application Support/Notchestra/orchestras")
        let conversation = MaestroConversation(
            orchestraId: "20261010-041500-mae1",
            config: OrchestraConfig(request: maestroRequest, workingDirectory: "\(home)/site-pessoal", maxParallel: 3, maestro: "claude-opus"),
            store: OrchestraStore(root: support)
        )
        let agent = DemoOrchestra.catalog.agents.first { $0.id == "claude-opus" }!
        let start = conversation.start(agent: agent, instructions: "You are the maestro of a team of AI coding agents working in: \(home)/site-pessoal")
        let launch = SessionLaunch(executable: "/opt/homebrew/bin/claude", arguments: ["--model", "opus"] + start.arguments,
                                   environment: [], workingDirectory: "\(home)/site-pessoal")
        let sessions = model.sessions
        var session = TerminalSession(id: maestroId, agentId: agent.id, agentName: agent.name,
                                      workingDirectory: "\(home)/site-pessoal", at: Date().addingTimeInterval(-412))
        session.started(launch)
        sessions.addDemo(session, branch: "main")
        let chat = MaestroChatModel(conversation: conversation, maestroId: agent.id, router: DemoOrchestra.router, guardian: nil)
        chat.setDemo(state, notice: notice)
        sessions.attachDemo(maestroId, chat: chat)
        sessions.terminals[maestroId]?.feed(maestroScreen(invalid: { if case .invalid = state { true } else { false } }()))
        model.sidebarSelection = .session(maestroId)
    }

    /// T5 of the stage orchestra taken over: the executor resumed in its worktree. `exited`: the session
    /// closed and the panel asks what to do.
    static func showTakeOver(_ model: MainWindowModel, exited: Bool) {
        DemoOrchestra.configure(model, variant: .stage(.takenOver))
        guard let state = model.orchestras.state(of: DemoStage.id), let task = state.score?.task(id: "t5") else { return }
        let progress = state.progress(of: "t5")
        let agentId = progress.takenOverAgent ?? task.executor ?? "kiro"
        let agent = DemoOrchestra.catalog.agents.first { $0.id == agentId }
        let directory = DemoStage.worktree("t5")
        // The executor's conversation id, as its stream-json printed it.
        let start = agent.map {
            TakeOverStart.make(agent: $0, task: task, directory: directory, verdict: progress.lastVerdict,
                               executorOutput: #"{"event":"init","conversation_id":"c7e1a9f4"}"#)
        } ?? .plain
        let executable = agent.map { "/Users/breno/.local/bin/" + URL(fileURLWithPath: $0.executable).lastPathComponent } ?? "agy"
        let launch = SessionLaunch(executable: executable, arguments: (agent?.interactiveArguments ?? []) + start.arguments,
                                   environment: [], workingDirectory: directory)
        var session = TerminalSession(id: takeOverId, agentId: agentId, agentName: agent?.name ?? agentId,
                                      workingDirectory: directory, at: Date().addingTimeInterval(-268))
        session.started(launch)
        if exited { session.ended(.exited(code: 0), at: Date().addingTimeInterval(-12)) }
        let sessions = model.sessions
        sessions.addDemo(session, branch: "notchestra/orq-0412-t5")
        let takeOver = TakeOverSession(orchestraId: DemoStage.id, task: task, agentId: agentId, resumes: start.resumes,
                                       lastVerdict: progress.lastVerdict)
        sessions.attachDemo(takeOverId, takeOver: takeOver)
        sessions.terminals[takeOverId]?.feed(takeOverScreen(exited: exited))
        model.sidebarSelection = .session(takeOverId)
    }

    static func maestroScreen(invalid: Bool) -> String {
        let dim = "\(esc)[2m", reset = "\(esc)[0m", orange = "\(esc)[38;2;232;121;90m", bold = "\(esc)[1m"
        var lines = [
            "\(orange)╭───────────────────────────────────────────────────╮\(reset)",
            "\(orange)│\(reset) \(orange)✻\(reset) Welcome to \(bold)Claude Code\(reset)!                         \(orange)│\(reset)",
            "\(orange)│\(reset)   \(dim)cwd: ~/Projetos/site-pessoal\(reset)                    \(orange)│\(reset)",
            "\(orange)╰───────────────────────────────────────────────────╯\(reset)",
            "",
            "\(dim)>\(reset) \(maestroRequest)",
            "",
            "\(orange)⏺\(reset) Li o cabeçalho e os estilos. Duas perguntas antes do plano:",
            "  1. O botão segue o sistema até a pessoa escolher, ou começa claro?",
            "  2. Quer testes do botão nesta mesma orquestra?",
            "",
            "\(dim)>\(reset) Segue o sistema. E sim, com testes. Documenta no README também.",
            "",
            "\(orange)⏺\(reset) Plano em 4 tarefas: tokens de cor, botão no cabeçalho, testes e README.",
            "  O botão depende dos tokens; testes e README rodam em paralelo depois.",
            "",
            "\(dim)>\(reset) Pode gravar.",
            "",
            "\(orange)⏺\(reset) \(bold)Write\(reset)(~/Library/Application Support/Notchestra/…/maestro/score.json)",
            "  ⎿  Wrote 38 lines",
            "",
        ]
        if invalid {
            lines += [
                "\(orange)⏺\(reset) Plano gravado. Confira ao lado.",
                "",
                "\(dim)>\(reset) O Notchestra diz que a t3 depende de t9, que não existe.",
                "",
                "\(orange)⏺\(reset) Erro meu, era t2. Corrigindo e gravando de novo…",
            ]
        } else {
            lines += ["\(orange)⏺\(reset) Plano gravado. Confira e aprove ao lado.", ""]
        }
        lines += ["\(dim)╭───────────────────────────────────────────────────────────────────╮\(reset)", "\(dim)│\(reset) > "]
        return lines.joined(separator: "\r\n")
    }

    static func takeOverScreen(exited: Bool) -> String {
        let dim = "\(esc)[2m", reset = "\(esc)[0m", purple = "\(esc)[38;2;76;154;255m", bold = "\(esc)[1m", green = "\(esc)[32m"
        var lines = [
            "\(purple)\(bold)  ✦  Antigravity CLI\(reset)",
            "\(dim)  Resumed conversation c7e1a9f4 · /help for commands\(reset)",
            "",
            "\(dim)… 3 rounds earlier: migrations/004_users.sql\(reset)",
            "",
            "\(purple)>\(reset) A coluna email_verified já existe. Copie os dados antes de recriar, não apague.",
            "",
            "Reading \(bold)migrations/003_accounts.sql\(reset)…",
            "Updated \(bold)migrations/004_users.sql\(reset): copies email_verified into a temp column first.",
            "\(dim)$ npm run db:migrate -- --dry-run\(reset)",
            "\(green)✓ 004_users.sql applied (dry run), 1.204 rows kept\(reset)",
            "",
        ]
        if exited {
            lines += ["\(purple)>\(reset) /quit", "", "\(dim)Bye.\(reset)"]
        } else {
            lines += ["\(purple)>\(reset) "]
        }
        return lines.joined(separator: "\r\n")
    }

    enum ReviewDemo {
        case editing, commits, reviewing, rejected, failed
    }

    private static let esc = "\u{1B}"

    static var claudeScreen: String {
        let dim = "\(esc)[2m", reset = "\(esc)[0m", orange = "\(esc)[38;2;232;121;90m", bold = "\(esc)[1m"
        let green = "\(esc)[32m", red = "\(esc)[31m"
        return [
            "\(orange)╭───────────────────────────────────────────────────╮\(reset)",
            "\(orange)│\(reset) \(orange)✻\(reset) Welcome to \(bold)Claude Code\(reset)!                         \(orange)│\(reset)",
            "\(orange)│\(reset)                                                   \(orange)│\(reset)",
            "\(orange)│\(reset)   \(dim)cwd: ~/Projetos/site-pessoal\(reset)                    \(orange)│\(reset)",
            "\(orange)╰───────────────────────────────────────────────────╯\(reset)",
            "",
            "\(dim)>\(reset) Add a dark mode toggle to the header that remembers the choice",
            "",
            "\(orange)⏺\(reset) I'll add the toggle to the header and keep the choice in localStorage.",
            "",
            "\(orange)⏺\(reset) \(bold)Update\(reset)(src/components/Header.astro)",
            "  ⎿  Updated src/components/Header.astro with 14 additions and 2 removals",
            "      \(dim)18\(reset)  \(red)-    <nav class=\"header-nav\">\(reset)",
            "      \(dim)18\(reset)  \(green)+    <nav class=\"header-nav\" data-theme-root>\(reset)",
            "      \(dim)19\(reset)  \(green)+      <ThemeToggle client:load />\(reset)",
            "",
            "\(orange)⏺\(reset) \(bold)Write\(reset)(src/scripts/theme.ts)",
            "  ⎿  Wrote 31 lines to src/scripts/theme.ts",
            "",
            "\(orange)⏺\(reset) The toggle follows the system setting until the user picks one, and the",
            "  choice survives a reload. Want me to add a test for the stored value?",
            "",
            "\(dim)╭───────────────────────────────────────────────────────────────────╮\(reset)",
            "\(dim)│\(reset) > ",
        ].joined(separator: "\r\n")
    }

    static var kiroScreen: String {
        let dim = "\(esc)[2m", reset = "\(esc)[0m", purple = "\(esc)[38;2;139;124;246m", bold = "\(esc)[1m"
        return [
            "\(purple)\(bold)  ⢀⣴⣶⣦⡀  Kiro CLI\(reset)",
            "\(dim)  Model: auto · /help for commands · ctrl + j new line\(reset)",
            "",
            "\(purple)>\(reset) Why does the refund endpoint return 500 for partial refunds?",
            "",
            "Reading \(bold)src/refunds/handler.ts\(reset)…",
            "Reading \(bold)src/refunds/amount.ts\(reset)…",
            "",
            "The handler converts the amount to cents twice when \(bold)partial\(reset) is true:",
            "\(dim)  amount.ts:42\(reset)  return toCents(toCents(value))",
            "",
            "That overflows the validation limit and throws. Fix: drop the inner",
            "toCents call and add a test with a partial refund of 10.50.",
            "",
            "\(purple)>\(reset) ",
        ].joined(separator: "\r\n")
    }

    static var exitedScreen: String {
        let dim = "\(esc)[2m", reset = "\(esc)[0m", red = "\(esc)[31m"
        return [
            "\(dim)> /exit\(reset)",
            "",
            "\(red)Error: Session expired. Run claude /login to sign in again.\(reset)",
        ].joined(separator: "\r\n")
    }
}
#endif
