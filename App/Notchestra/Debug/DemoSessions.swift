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
