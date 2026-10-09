import Foundation

/// Tab of the terminal view: the output of one agent in one role, or the prompts they received.
public enum TerminalTab: Sendable, Hashable {
    case agent(agentId: String, role: AgentRole)
    case prompt

    /// "kiro · executor", "claude · revisor", "Prompt".
    public var title: String {
        switch self {
        case .agent(let agentId, let role): "\(agentId) · \(role.terminalName)"
        case .prompt: "Prompt"
        }
    }

    /// Silk-screened title of the tab (`Janela.dc.html`): "kiro · exec", "claude · rev", "Prompt".
    public var channelTitle: String {
        switch self {
        case .agent(let agentId, let role): "\(agentId) · \(role.channelName)"
        case .prompt: "Prompt"
        }
    }

    /// Stable text id, used to tell the text view that the content was replaced.
    public var key: String {
        switch self {
        case .agent(let agentId, let role): "agent:\(role.rawValue):\(agentId)"
        case .prompt: "prompt"
        }
    }
}

extension AgentRole {
    /// Role in Portuguese, lowercase, as shown in tabs.
    /// Short name next to the agent on channel labels ("KIRO · EXEC", "CLAUDE · REV").
    public var channelName: String {
        switch self {
        case .executor: "exec"
        case .reviewer: "rev"
        }
    }

    public var terminalName: String {
        switch self {
        case .executor: "executor"
        case .reviewer: "revisor"
        }
    }
}

/// A tab with what the tab bar shows about it.
public struct TerminalTabInfo: Sendable, Equatable, Identifiable {
    public let tab: TerminalTab
    /// An execution of this agent is still running.
    public let isRunning: Bool
    /// Some execution of this agent ended with an exit code other than 0.
    public let hasFailure: Bool

    public var id: TerminalTab { tab }

    public init(tab: TerminalTab, isRunning: Bool = false, hasFailure: Bool = false) {
        self.tab = tab
        self.isRunning = isRunning
        self.hasFailure = hasFailure
    }
}
