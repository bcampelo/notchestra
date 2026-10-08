import Foundation

/// Picks the source of each agent and reads them. `UsageSources.kind(for:)` decides which.
public struct UsageReader: Sendable {
    let sources: [UsageSourceKind: any UsageSource]

    public init(sources: [any UsageSource]) {
        self.sources = Dictionary(sources.map { ($0.kind, $0) }, uniquingKeysWith: { $1 })
    }

    /// The four sources with their default locations. `claudeEnabled` says whether the Notchestra
    /// status line is set up (by default, read from `~/.claude/settings.json` on each read).
    public static func standard(
        runner: AgentRunner = AgentRunner(),
        claudeEnabled: @escaping @Sendable () -> Bool = { ClaudeStatusLineSetup().isEnabled }
    ) -> UsageReader {
        UsageReader(sources: [
            ClaudeUsageSource(isEnabled: claudeEnabled),
            CodexUsageSource(),
            AgyUsageSource(runner: runner),
            KiroUsageSource(runner: runner),
        ])
    }

    public func source(for agent: AgentDefinition) -> (any UsageSource)? {
        UsageSources.kind(for: agent).flatMap { sources[$0] }
    }

    public func read(_ agent: AgentDefinition, now: Date = Date()) async -> UsageReading {
        guard let source = source(for: agent) else { return .unavailable(.unsupported) }
        return await source.read(agent: agent, now: now)
    }

    /// Reads every agent at the same time. Keyed by agent id.
    public func readAll(_ agents: [AgentDefinition], now: Date = Date()) async -> [String: UsageReading] {
        await withTaskGroup(of: (String, UsageReading).self) { group in
            for agent in agents {
                group.addTask { (agent.id, await read(agent, now: now)) }
            }
            var result: [String: UsageReading] = [:]
            for await (id, reading) in group { result[id] = reading }
            return result
        }
    }

    /// How often the app reads again. Files are cheap; commands start a process (agy, kiro-cli).
    public static func refreshInterval(for kind: UsageSourceKind) -> TimeInterval {
        switch kind {
        case .claudeStatusLine, .codexSessions: 60
        case .agyUsageCommand, .kiroUsageCommand: 10 * 60
        }
    }
}

/// What the app shows per agent: the last good snapshot and the last problem. A failed read keeps
/// the previous snapshot (shown as stale once old), so a flaky command does not blank the data.
public struct UsageBoard: Sendable, Equatable {
    public struct Entry: Sendable, Equatable {
        public var snapshot: UsageSnapshot?
        /// Problem of the latest read; nil when it worked.
        public var problem: UsageProblem?
        /// When the latest read finished (worked or not).
        public var checkedAt: Date?

        public init(snapshot: UsageSnapshot? = nil, problem: UsageProblem? = nil, checkedAt: Date? = nil) {
            self.snapshot = snapshot
            self.problem = problem
            self.checkedAt = checkedAt
        }
    }

    public private(set) var entries: [String: Entry] = [:]

    public init(entries: [String: Entry] = [:]) {
        self.entries = entries
    }

    public subscript(agentId: String) -> Entry? { entries[agentId] }

    public mutating func apply(_ reading: UsageReading, agentId: String, at date: Date) {
        var entry = entries[agentId] ?? Entry()
        switch reading {
        case .snapshot(let snapshot):
            entry.snapshot = snapshot
            entry.problem = nil
        case .unavailable(let problem):
            // These mean the old data no longer applies.
            if problem == .statusLineNotEnabled || problem == .unsupported { entry.snapshot = nil }
            entry.problem = problem
        }
        entry.checkedAt = date
        entries[agentId] = entry
    }

    /// Drops agents no longer in the catalog.
    public mutating func keep(only ids: Set<String>) {
        entries = entries.filter { ids.contains($0.key) }
    }

    /// Snapshots by agent id, for `UsageAlert.alerts`.
    public var snapshots: [String: UsageSnapshot] {
        entries.compactMapValues(\.snapshot)
    }

    /// Whether `agentId` should be read again at `now`.
    public func needsRefresh(_ agent: AgentDefinition, now: Date) -> Bool {
        guard let kind = UsageSources.kind(for: agent) else { return false }
        guard let checked = entries[agent.id]?.checkedAt else { return true }
        return now.timeIntervalSince(checked) >= UsageReader.refreshInterval(for: kind)
    }
}
