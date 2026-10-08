import Foundation

/// "Claude está em 85% da janela de 5h, reseta às 23:40": an agent chosen for a run is close to
/// its limit. The app writes the sentence; this decides when.
public struct UsageAlert: Sendable, Equatable {
    public let agentId: String
    public let role: AgentRole
    public let window: UsageWindow
    /// Used percent now (0...100).
    public let percent: Double
    /// The data is older than `UsageSnapshot.staleAfter`.
    public let isStale: Bool

    /// One alert per chosen agent (its most used window at or above the threshold). The same agent in
    /// both roles warns once, as executor. Windows that already reset do not warn.
    public static func alerts(
        executor: String?, reviewer: String?, snapshots: [String: UsageSnapshot], now: Date,
        threshold: Double = UsageSnapshot.warningPercent
    ) -> [UsageAlert] {
        var result: [UsageAlert] = []
        for (id, role) in [(executor, AgentRole.executor), (reviewer, .reviewer)] {
            guard let id, !result.contains(where: { $0.agentId == id }),
                  let snapshot = snapshots[id],
                  let window = snapshot.windowsOverLimit(now: now, threshold: threshold).first
            else { continue }
            result.append(UsageAlert(
                agentId: id, role: role, window: window, percent: window.currentPercent(now: now),
                isStale: snapshot.isStale(now: now)
            ))
        }
        return result
    }
}
