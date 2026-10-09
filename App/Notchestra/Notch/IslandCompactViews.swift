import NotchestraCore
import SwiftUI

/// Left of the notch: who is working.
struct IslandCompactLeadingView: View {
    let viewModel: RunViewModel

    var body: some View {
        if viewModel.islandMode == .orchestraCompact {
            IslandOrchestraCompactLeading(viewModel: viewModel)
        } else {
            runBadge
        }
    }

    private var runBadge: some View {
        Group {
            if let agent = viewModel.state.activeAgent {
                AgentBadge(name: viewModel.agentName(agent.id), size: 20, isWorking: true)
                    .accessibilityLabel("\(viewModel.agentName(agent.id)), \(agent.role.label.lowercased())")
            } else {
                ProgressView()
                    .controlSize(.mini)
                    .accessibilityLabel("Preparando")
            }
        }
        .frame(height: 20)
        .opensWindowOnClick(viewModel)
    }
}

/// Right of the notch: the round.
struct IslandCompactTrailingView: View {
    let viewModel: RunViewModel

    var body: some View {
        if viewModel.islandMode == .orchestraCompact {
            IslandOrchestraCompactTrailing(viewModel: viewModel)
        } else {
            roundLabel
        }
    }

    private var roundLabel: some View {
        Text(viewModel.state.compactRoundLabel)
            .font(.system(size: 12, weight: .medium))
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .contentTransition(.numericText())
            .animation(.spring(duration: 0.3), value: viewModel.state.round)
            .fixedSize()
            .opensWindowOnClick(viewModel)
    }
}
