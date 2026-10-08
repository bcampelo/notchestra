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
