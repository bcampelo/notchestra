import Foundation

/// Kiro credits from `kiro-cli chat --no-interactive /usage`. The CLI answers the slash command
/// itself, without a model turn. Plain text only (there is no JSON for it in 2.28):
///
///     Estimated Usage | resets on 2026-11-01 | KIRO POWER
///     Credits (1100.27 of 10000 covered in plan), 11.0%
///
/// One monthly window ("credits"). The reset date has no time; it counts from midnight, local time.
public struct KiroUsageSource: UsageSource {
    public let kind = UsageSourceKind.kiroUsageCommand
    let command: UsageCommand

    public static let arguments = ["chat", "--no-interactive", "/usage"]

    public init(runner: AgentRunner = AgentRunner(), timeoutSeconds: Int = 30) {
        command = UsageCommand(runner: runner, timeoutSeconds: timeoutSeconds)
    }

    public func read(agent: AgentDefinition, now: Date) async -> UsageReading {
        switch await command.run(agent, arguments: Self.arguments) {
        case .failure(let problem):
            return .unavailable(problem)
        case .success(let output):
            guard let snapshot = Self.parse(output, agentId: agent.id, readAt: now) else {
                return .unavailable(.unrecognizedOutput)
            }
            return .snapshot(snapshot)
        }
    }

    static func parse(_ output: String, agentId: String, readAt: Date, timeZone: TimeZone = .current) -> UsageSnapshot? {
        let text = ANSI.strip(output)
        guard let credits = text.firstMatch(of: /Credits \(([0-9.,]+) of ([0-9.,]+)[^)]*\)(?:,\s*([0-9.]+)%)?/) else {
            return nil
        }
        let used = number(credits.1)
        let total = number(credits.2)
        let percent = credits.3.flatMap { Double($0) } ?? (total.map { $0 > 0 ? (used ?? 0) / $0 * 100 : 0 })
        guard let percent else { return nil }

        var reset: Date?
        if let match = text.firstMatch(of: /resets on (\d{4})-(\d{2})-(\d{2})/) {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = timeZone
            reset = calendar.date(from: DateComponents(year: Int(match.1), month: Int(match.2), day: Int(match.3)))
        }
        // The plan is the last part of the "Estimated Usage | … | PLAN" line.
        let header = text.split(separator: "\n").first { $0.contains("Estimated Usage") }
        let plan = header.flatMap { $0.split(separator: "|").last }
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .flatMap { $0.isEmpty || $0.hasPrefix("resets") || $0.hasPrefix("Estimated") ? nil : $0 }
        return UsageSnapshot(
            agentId: agentId,
            windows: [UsageWindow(id: "credits", span: .month, name: "Créditos", usedPercent: percent, resetsAt: reset)],
            source: .kiroUsageCommand, readAt: readAt, plan: plan
        )
    }

    private static func number(_ text: Substring) -> Double? {
        Double(text.replacingOccurrences(of: ",", with: ""))
    }
}
