import ArgumentParser
import Foundation
import NotchestraCore

/// `notchestra usage`: the quota of each agent, from the same sources as the app.
struct UsageReportCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "usage",
        abstract: "Show how much of each agent's quota is used.",
        discussion: """
        Claude: from the Notchestra status line (turn it on in the app, Settings > Limites de uso). \
        Codex: from its session files. Gemini (agy) and Kiro: from their own /usage command, which \
        does not start a model turn. Other agents have no known source.
        """
    )

    @OptionGroup var options: AgentsOptions

    @Argument(help: "Agent ids. Defaults to all.")
    var ids: [String] = []

    func run() async throws {
        let catalog = try options.loadCatalog()
        let agents: [AgentDefinition]
        do {
            agents = try ids.isEmpty ? catalog.agents : ids.map { id throws(ConfigError) in try catalog.agent(id: id) }
        } catch {
            throw CLIError(error.description)
        }
        let now = Date()
        let readings = await UsageReader.standard().readAll(agents, now: now)
        var rows: [[String]] = []
        for agent in agents {
            switch readings[agent.id] ?? .unavailable(.unsupported) {
            case .snapshot(let snapshot):
                let updated = Self.age(snapshot.readAt, now: now) + (snapshot.isStale(now: now) ? " (stale)" : "")
                for (index, window) in snapshot.windows.enumerated() {
                    let percent = window.currentPercent(now: now)
                    rows.append([
                        index == 0 ? agent.id : "",
                        Self.name(window),
                        String(format: "%3.0f%%", percent) + (percent >= UsageSnapshot.warningPercent ? " !" : ""),
                        Self.reset(window, now: now),
                        index == 0 ? updated + (snapshot.plan.map { " · \($0)" } ?? "") : "",
                    ])
                }
            case .unavailable(let problem):
                rows.append([agent.id, "-", "-", "-", Self.describe(problem, agent: agent)])
            }
        }
        print(Table.render(header: ["AGENT", "WINDOW", "USED", "RESETS", "UPDATED"], rows: rows))
    }

    static func name(_ window: UsageWindow) -> String {
        let span: String = switch window.span {
        case .fiveHours: "5h"
        case .day: "day"
        case .week: "week"
        case .month: "month"
        case .unknown: window.id
        }
        if window.id == "credits" { return "credits (month)" }
        return window.name.map { "\($0) · \(span)" } ?? span
    }

    static func reset(_ window: UsageWindow, now: Date) -> String {
        guard let date = window.resetsAt else { return "-" }
        if date <= now { return "already reset" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = Calendar.current.isDate(date, inSameDayAs: now) ? "HH:mm" : "yyyy-MM-dd HH:mm"
        return formatter.string(from: date)
    }

    static func age(_ date: Date, now: Date) -> String {
        let seconds = max(0, now.timeIntervalSince(date))
        if seconds < 60 { return "now" }
        if seconds < 3600 { return "\(Int(seconds / 60)) min ago" }
        if seconds < 86_400 { return "\(Int(seconds / 3600)) h ago" }
        return "\(Int(seconds / 86_400)) d ago"
    }

    static func describe(_ problem: UsageProblem, agent: AgentDefinition) -> String {
        switch problem {
        case .unsupported: "no known source"
        case .statusLineNotEnabled: "status line not set up (app: Settings > Limites de uso)"
        case .noDataYet:
            UsageSources.kind(for: agent) == .claudeStatusLine
                ? "no data yet (after the first answer, Pro or Max only)" : "no data yet"
        case .notInstalled(let executable): "'\(executable)' not found in PATH"
        case .commandFailed(let line): "failed: \(line)"
        case .unrecognizedOutput: "unrecognized output"
        }
    }
}
