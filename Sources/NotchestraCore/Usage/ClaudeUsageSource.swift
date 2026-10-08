import Foundation

/// Claude Code limits from the file the Notchestra status line script writes
/// (`usage/claude.json`: `{"captured_at": <epoch>, "status": <status line JSON>}`).
/// `rate_limits.five_hour` and `seven_day` come only on Pro and Max plans, after the first answer.
public struct ClaudeUsageSource: UsageSource {
    public let kind = UsageSourceKind.claudeStatusLine
    public let file: URL
    /// Whether the status line is set up. Without it an old file would look current.
    public let isEnabled: @Sendable () -> Bool

    public init(file: URL = NotchestraPaths.usage.appendingPathComponent("claude.json"), isEnabled: @escaping @Sendable () -> Bool = { true }) {
        self.file = file
        self.isEnabled = isEnabled
    }

    public func read(agent: AgentDefinition, now: Date) async -> UsageReading {
        guard isEnabled() else { return .unavailable(.statusLineNotEnabled) }
        guard let data = try? Data(contentsOf: file) else { return .unavailable(.noDataYet) }
        let modified = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        guard let snapshot = Self.parse(data, agentId: agent.id, fileDate: modified ?? now) else {
            return .unavailable(.unrecognizedOutput)
        }
        return snapshot.windows.isEmpty ? .unavailable(.noDataYet) : .snapshot(snapshot)
    }

    /// Accepts the wrapped file or the bare status line JSON (then `fileDate` is the read time).
    static func parse(_ data: Data, agentId: String, fileDate: Date) -> UsageSnapshot? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let status = root["status"] as? [String: Any] ?? root
        let readAt = (root["captured_at"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) } ?? fileDate
        let limits = status["rate_limits"] as? [String: Any] ?? [:]
        let known: [(String, UsageWindow.Span)] = [("five_hour", .fiveHours), ("seven_day", .week), ("spend_limit", .unknown)]
        let windows = known.compactMap { key, span -> UsageWindow? in
            guard let window = limits[key] as? [String: Any],
                  let used = (window["used_percentage"] as? NSNumber)?.doubleValue else { return nil }
            var resolved = span
            if key == "spend_limit" {
                resolved = switch window["period"] as? String {
                case "daily": .day
                case "weekly": .week
                case "monthly": .month
                default: .unknown
                }
            }
            let reset = (window["resets_at"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) }
            return UsageWindow(id: key, span: resolved, name: key == "spend_limit" ? "Spend limit" : nil, usedPercent: used, resetsAt: reset)
        }
        return UsageSnapshot(agentId: agentId, windows: windows, source: .claudeStatusLine, readAt: readAt)
    }
}

extension NotchestraPaths {
    /// `~/Library/Application Support/Notchestra/usage/`: limits saved for the app (Claude status line).
    public static var usage: URL {
        applicationSupport.appendingPathComponent("usage", isDirectory: true)
    }
}
