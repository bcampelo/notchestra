import Foundation

/// Codex limits from its own session logs: the newest `token_count` event with `rate_limits` in
/// `$CODEX_HOME/sessions/YYYY/MM/DD/rollout-*.jsonl` (default `~/.codex`). Codex writes them after
/// each answer. No command is run and `auth.json` is never read.
public struct CodexUsageSource: UsageSource {
    public let kind = UsageSourceKind.codexSessions
    public let sessionsDirectory: URL
    /// How many of the newest session files to look into before giving up.
    static let filesToScan = 10

    public init(sessionsDirectory: URL = Self.defaultSessionsDirectory) {
        self.sessionsDirectory = sessionsDirectory
    }

    public static var defaultSessionsDirectory: URL {
        let env = ProcessInfo.processInfo.environment["CODEX_HOME"].flatMap { $0.isEmpty ? nil : $0 }
        let home = env.map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath) }
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".codex")
        return home.appendingPathComponent("sessions", isDirectory: true)
    }

    public func read(agent: AgentDefinition, now: Date) async -> UsageReading {
        // A session started earlier may still be running, so the newest event wins, not the newest file.
        let snapshots = newestFiles().compactMap { file -> UsageSnapshot? in
            guard let data = try? Data(contentsOf: file, options: .mappedIfSafe) else { return nil }
            return Self.parse(data, agentId: agent.id)
        }
        guard let newest = snapshots.max(by: { $0.readAt < $1.readAt }) else { return .unavailable(.noDataYet) }
        return .snapshot(newest)
    }

    /// The newest session files by name. Folders and names carry the start date
    /// (`2026/09/14/rollout-2026-09-14T16-49-35-….jsonl`), so the path order is the start order.
    func newestFiles() -> [URL] {
        guard let walker = FileManager.default.enumerator(at: sessionsDirectory, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
        else { return [] }
        var files: [URL] = []
        for case let url as URL in walker where url.pathExtension == "jsonl" { files.append(url) }
        return Array(files.sorted { $0.path > $1.path }.prefix(Self.filesToScan))
    }

    /// The last event of the file with at least one window. Events without windows (`limit_id`
    /// "premium" with `primary: null`) are skipped.
    static func parse(_ data: Data, agentId: String) -> UsageSnapshot? {
        let lines = data.split(separator: UInt8(ascii: "\n"))
        let marker = Data("\"rate_limits\"".utf8)
        for line in lines.reversed() where line.range(of: marker) != nil {
            guard let root = (try? JSONSerialization.jsonObject(with: Data(line))) as? [String: Any],
                  let payload = root["payload"] as? [String: Any],
                  let limits = payload["rate_limits"] as? [String: Any] else { continue }
            let timestamp = (root["timestamp"] as? String).flatMap(parseDate)
            let windows = [("primary", limits["primary"]), ("secondary", limits["secondary"])].compactMap { id, value in
                window(id: id, value as? [String: Any], at: timestamp)
            }
            guard !windows.isEmpty, let readAt = timestamp else { continue }
            let plan = limits["plan_type"] as? String
            return UsageSnapshot(agentId: agentId, windows: windows, source: .codexSessions, readAt: readAt, plan: plan)
        }
        return nil
    }

    private static func window(id: String, _ value: [String: Any]?, at timestamp: Date?) -> UsageWindow? {
        guard let value, let used = (value["used_percent"] as? NSNumber)?.doubleValue else { return nil }
        let minutes = (value["window_minutes"] as? NSNumber)?.intValue
        var reset = (value["resets_at"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) }
        // Older Codex versions: seconds from the event.
        if reset == nil, let seconds = (value["resets_in_seconds"] as? NSNumber)?.doubleValue, let timestamp {
            reset = timestamp.addingTimeInterval(seconds)
        }
        return UsageWindow(id: id, span: minutes.map(UsageWindow.Span.minutes) ?? .unknown, usedPercent: used, resetsAt: reset)
    }

    static func parseDate(_ text: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: text) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: text)
    }
}
