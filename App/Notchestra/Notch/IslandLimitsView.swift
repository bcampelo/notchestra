import NotchestraCore
import SwiftUI

/// The island with no run on screen, opened by resting the pointer on the notch: each agent's limits.
struct IslandLimitsView: View {
    let usage: UsageModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Limites")
                    .font(.headline)
                Spacer()
                if !usage.reading.isEmpty {
                    ProgressView().controlSize(.mini)
                }
            }
            if usage.agents.isEmpty {
                Text("Nenhum agente com limites conhecidos no agents.json.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(usage.agents) { agent in
                            UsageAgentRow(
                                agent: agent, entry: usage.board[agent.id],
                                isReading: usage.reading.contains(agent.id), now: context.date, allWindows: true
                            )
                        }
                    }
                }
            }
        }
        .onAppear { usage.refreshIfNeeded() }
        .checkAnchor("island-limits")
    }
}
