import Foundation

/// Reads the quota of one vendor's CLI. Only local and official ways: files the CLI itself writes
/// or commands it answers without spending quota. Never private APIs or login tokens
/// (docs/decisoes/0006-limites-de-uso.md).
public protocol UsageSource: Sendable {
    var kind: UsageSourceKind { get }
    func read(agent: AgentDefinition, now: Date) async -> UsageReading
}

/// What a source found.
public enum UsageReading: Sendable, Equatable {
    case snapshot(UsageSnapshot)
    case unavailable(UsageProblem)

    public var snapshot: UsageSnapshot? {
        if case .snapshot(let snapshot) = self { snapshot } else { nil }
    }
}

/// Why there is no snapshot. The app turns these into text.
public enum UsageProblem: Error, Sendable, Equatable {
    /// No known way to read this agent's quota.
    case unsupported
    /// Claude: the Notchestra status line is not set up in `~/.claude/settings.json`.
    case statusLineNotEnabled
    /// Set up, but the CLI has not written any limits yet (Claude: before the first answer of a
    /// session, or not a Pro/Max plan; Codex: no session with limits).
    case noDataYet
    /// The executable was not found.
    case notInstalled(executable: String)
    /// The command failed or timed out. One line.
    case commandFailed(String)
    /// The CLI answered in a shape this version does not understand.
    case unrecognizedOutput
}

/// Which source reads which agent, by executable name (then id), like `AgentChannel`.
public enum UsageSources {
    public static func kind(for agent: AgentDefinition) -> UsageSourceKind? {
        let executable = (agent.executable as NSString).lastPathComponent.lowercased()
        for key in [executable, agent.id.lowercased()] where !key.isEmpty {
            if key.hasPrefix("claude") { return .claudeStatusLine }
            if key.hasPrefix("codex") { return .codexSessions }
            if key == "agy" || key.hasPrefix("gemini") { return .agyUsageCommand }
            if key.hasPrefix("kiro") { return .kiroUsageCommand }
        }
        return nil
    }
}

extension UsageSources {
    /// Agents that read the same quota (model variants of one CLI), in catalog order. Agents
    /// without a source are left out.
    public struct Group: Sendable, Equatable {
        public let kind: UsageSourceKind
        public let agents: [AgentDefinition]
    }

    public static func groups(_ agents: [AgentDefinition]) -> [Group] {
        var order: [UsageSourceKind] = []
        var members: [UsageSourceKind: [AgentDefinition]] = [:]
        for agent in agents {
            guard let kind = kind(for: agent) else { continue }
            if members[kind] == nil { order.append(kind) }
            members[kind, default: []].append(agent)
        }
        return order.map { Group(kind: $0, agents: members[$0]!) }
    }
}
