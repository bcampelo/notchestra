#if DEBUG
import Foundation
import NotchestraCore

/// Debug only: fixed limits for the snapshots. No CLI is called and no file is read.
@MainActor
enum DemoUsage {
    static let agents: [AgentDefinition] = DemoComposer.catalog.agents + [
        AgentDefinition(id: "gemini", name: "Gemini (Antigravity CLI)", executable: "agy", arguments: ["-p", "{prompt}"], timeoutSeconds: 900),
    ]

    enum Variant {
        /// Claude at 85% of the 5h window, Codex stale above 80%, Gemini and Kiro fine.
        case normal
        /// Claude status line not set up, Codex never used, Kiro command failed.
        case problems
    }

    /// Today at `hour:minute`, or tomorrow when that already passed.
    static func next(_ hour: Int, _ minute: Int, after now: Date) -> Date {
        let calendar = Calendar.current
        let today = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: now) ?? now
        return today > now ? today : calendar.date(byAdding: .day, value: 1, to: today) ?? today
    }

    static func board(_ variant: Variant, now: Date = Date()) -> UsageBoard {
        var board = UsageBoard()
        let day: TimeInterval = 86_400
        let fifteenth = Calendar.current.date(byAdding: .day, value: 6, to: next(13, 14, after: now)) ?? now
        let monthStart = Calendar.current.date(from: Calendar.current.dateComponents([.year, .month], from: now.addingTimeInterval(31 * day))) ?? now
        switch variant {
        case .normal:
            board.apply(.snapshot(UsageSnapshot(agentId: "claude", windows: [
                UsageWindow(id: "five_hour", span: .fiveHours, usedPercent: 85, resetsAt: next(23, 40, after: now)),
                UsageWindow(id: "seven_day", span: .week, usedPercent: 41, resetsAt: now.addingTimeInterval(4 * day)),
            ], source: .claudeStatusLine, readAt: now.addingTimeInterval(-4 * 60))), agentId: "claude", at: now)
            board.apply(.snapshot(UsageSnapshot(agentId: "codex", windows: [
                UsageWindow(id: "primary", span: .fiveHours, usedPercent: 22, resetsAt: now.addingTimeInterval(2 * 3600)),
                UsageWindow(id: "secondary", span: .week, usedPercent: 82, resetsAt: now.addingTimeInterval(3 * day)),
            ], source: .codexSessions, readAt: now.addingTimeInterval(-2 * 3600), plan: "plus")), agentId: "codex", at: now)
            board.apply(.snapshot(kiro(now: now, reset: monthStart)), agentId: "kiro", at: now)
        case .problems:
            board.apply(.unavailable(.statusLineNotEnabled), agentId: "claude", at: now)
            board.apply(.unavailable(.noDataYet), agentId: "codex", at: now)
            board.apply(.unavailable(.commandFailed("You are not logged in, please log in with kiro-cli login")), agentId: "kiro", at: now)
        }
        board.apply(.snapshot(UsageSnapshot(agentId: "gemini", windows: [
            UsageWindow(id: "gemini-weekly", span: .week, name: "Gemini Models", usedPercent: 32, resetsAt: fifteenth),
            UsageWindow(id: "3p-weekly", span: .week, name: "Claude and GPT models", usedPercent: 0, resetsAt: fifteenth),
        ], source: .agyUsageCommand, readAt: now.addingTimeInterval(-6 * 60))), agentId: "gemini", at: now)
        return board
    }

    private static func kiro(now: Date, reset: Date) -> UsageSnapshot {
        UsageSnapshot(agentId: "kiro", windows: [
            UsageWindow(id: "credits", span: .month, name: "Créditos", usedPercent: 11, resetsAt: reset),
        ], source: .kiroUsageCommand, readAt: now.addingTimeInterval(-60), plan: "KIRO POWER")
    }

    static func configure(_ usage: UsageModel, _ variant: Variant = .normal) {
        usage.setDemo(agents: agents, board: board(variant))
    }
}
#endif
