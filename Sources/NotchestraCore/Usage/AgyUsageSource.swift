import Foundation

/// Antigravity CLI quota from `agy -p /usage --output-format json`. Print mode answers this slash
/// command locally: no model turn, no conversation, `usage.total_tokens` 0.
///
/// `command.data.groups[].buckets[]` has `id`, `window` ("weekly"), `remaining_fraction` and
/// `reset_time` (ISO 8601). Each bucket becomes a window named after its group ("Gemini Models").
public struct AgyUsageSource: UsageSource {
    public let kind = UsageSourceKind.agyUsageCommand
    let command: UsageCommand

    public static let arguments = ["-p", "/usage", "--output-format", "json"]

    public init(runner: AgentRunner = AgentRunner(), timeoutSeconds: Int = 30) {
        command = UsageCommand(runner: runner, timeoutSeconds: timeoutSeconds)
    }

    public func read(agent: AgentDefinition, now: Date) async -> UsageReading {
        switch await command.run(agent, arguments: Self.arguments) {
        case .failure(let problem):
            return .unavailable(problem)
        case .success(let output):
            guard let snapshot = Self.parse(Data(output.utf8), agentId: agent.id, readAt: now) else {
                return .unavailable(.unrecognizedOutput)
            }
            return snapshot.windows.isEmpty ? .unavailable(.noDataYet) : .snapshot(snapshot)
        }
    }

    static func parse(_ data: Data, agentId: String, readAt: Date) -> UsageSnapshot? {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let command = root["command"] as? [String: Any], command["name"] as? String == "usage",
              let groups = (command["data"] as? [String: Any])?["groups"] as? [[String: Any]]
        else { return nil }
        var windows: [UsageWindow] = []
        for group in groups {
            let groupName = group["name"] as? String
            for bucket in group["buckets"] as? [[String: Any]] ?? [] {
                guard let remaining = (bucket["remaining_fraction"] as? NSNumber)?.doubleValue else { continue }
                let id = bucket["id"] as? String ?? "\(groupName ?? "bucket")-\(windows.count)"
                let reset = (bucket["reset_time"] as? String).flatMap(CodexUsageSource.parseDate)
                windows.append(UsageWindow(
                    id: id, span: span(bucket["window"] as? String), name: groupName,
                    usedPercent: (1 - remaining) * 100, resetsAt: reset
                ))
            }
        }
        return UsageSnapshot(agentId: agentId, windows: windows, source: .agyUsageCommand, readAt: readAt)
    }

    private static func span(_ window: String?) -> UsageWindow.Span {
        switch window?.lowercased() {
        case "five_hour", "5h", "hourly5": .fiveHours
        case "daily", "day": .day
        case "weekly", "week": .week
        case "monthly", "month": .month
        default: .unknown
        }
    }
}
