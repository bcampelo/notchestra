import Foundation

/// Quota of one agent at one moment: its windows, where the data came from and when it was read.
public struct UsageSnapshot: Codable, Sendable, Equatable {
    /// Older than this, the UI greys the data out and says "atualizado há X".
    public static let staleAfter: TimeInterval = 30 * 60
    /// Above this, the composer warns before starting.
    public static let warningPercent: Double = 80

    public let agentId: String
    public let windows: [UsageWindow]
    public let source: UsageSourceKind
    /// When the data was produced (Claude: when the status line wrote it; others: when the CLI answered).
    public let readAt: Date
    /// Plan name when the vendor says it ("KIRO POWER", "free").
    public let plan: String?

    public init(agentId: String, windows: [UsageWindow], source: UsageSourceKind, readAt: Date, plan: String? = nil) {
        self.agentId = agentId
        self.windows = windows
        self.source = source
        self.readAt = readAt
        self.plan = plan
    }

    public func isStale(now: Date) -> Bool {
        now.timeIntervalSince(readAt) > Self.staleAfter
    }

    /// The most used window right now (ties keep the first, usually the shortest).
    public func mostUsed(now: Date) -> UsageWindow? {
        windows.max { $0.currentPercent(now: now) < $1.currentPercent(now: now) }
    }

    /// Windows at or above `warningPercent` right now, most used first.
    public func windowsOverLimit(now: Date, threshold: Double = warningPercent) -> [UsageWindow] {
        windows.filter { $0.currentPercent(now: now) >= threshold }
            .sorted { $0.currentPercent(now: now) > $1.currentPercent(now: now) }
    }

    func with(agentId: String) -> UsageSnapshot {
        UsageSnapshot(agentId: agentId, windows: windows, source: source, readAt: readAt, plan: plan)
    }
}

/// Where a snapshot came from.
public enum UsageSourceKind: String, Codable, Sendable, Equatable, CaseIterable {
    /// `rate_limits` from Claude Code's status line, saved by the Notchestra script.
    case claudeStatusLine
    /// `rate_limits` in the newest Codex session file (`~/.codex/sessions`).
    case codexSessions
    /// `agy -p /usage --output-format json`.
    case agyUsageCommand
    /// `kiro-cli chat --no-interactive /usage`.
    case kiroUsageCommand
}
