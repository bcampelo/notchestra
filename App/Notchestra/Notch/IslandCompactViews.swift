import NotchestraCore
import SwiftUI

/// Left of the notch: the mascot and the LED of who is working (`Notch.dc.html`, state 1).
struct IslandCompactLeadingView: View {
    let viewModel: RunViewModel
    /// Mode drawn; the live island follows `viewModel.islandMode`, snapshots give it.
    var mode: IslandMode?

    private var shown: IslandMode { mode ?? viewModel.islandMode }

    var body: some View {
        HStack(spacing: 8) {
            MascotView(pose: viewModel.mascotPose(for: shown), baton: viewModel.baton(for: shown), width: 26, showsBowTie: false)
            if shown == .orchestraCompact {
                IslandOrchestraLEDs(viewModel: viewModel)
            } else if let agent = viewModel.state.activeAgent {
                LED(color: Theme.channel(agentId: agent.id, catalog: viewModel.catalog), size: 6)
                    .accessibilityLabel("\(viewModel.agentName(agent.id)), \(agent.role.label.lowercased())")
            } else {
                LED(color: Theme.accent, isOn: false, size: 6)
            }
        }
        .frame(height: 20)
        .accessibilityElement(children: .combine)
        .modifier(IslandCompactClick(viewModel: viewModel, orchestra: shown == .orchestraCompact))
    }
}

/// Right of the notch: the meter of the working agent and the round (`R2/3`), or the orchestra's `4/7`.
struct IslandCompactTrailingView: View {
    let viewModel: RunViewModel
    var mode: IslandMode?

    private var shown: IslandMode { mode ?? viewModel.islandMode }

    var body: some View {
        HStack(spacing: 8) {
            if shown == .orchestraCompact {
                let progress = viewModel.orchestra?.progress ?? (done: 0, total: 0)
                label("\(progress.done)/\(progress.total)")
                    .accessibilityLabel("\(progress.done) de \(progress.total) tarefas")
            } else {
                if let agent = viewModel.state.activeAgent {
                    TimelineView(.periodic(from: .now, by: 0.5)) { context in
                        IslandMeter(reading: viewModel.meter(of: agent.id, at: context.date),
                                    color: Theme.channel(agentId: agent.id, catalog: viewModel.catalog))
                    }
                }
                label(viewModel.state.shortRoundLabel)
                    .animation(.spring(duration: 0.3), value: viewModel.state.round)
                    .accessibilityLabel(viewModel.state.roundLabel)
            }
        }
        .frame(height: 20)
        .modifier(IslandCompactClick(viewModel: viewModel, orchestra: shown == .orchestraCompact))
    }

    private func label(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11.5, weight: .medium, design: .monospaced))
            .monospacedDigit()
            .foregroundStyle(Theme.textPrimary)
            .contentTransition(.numericText())
            .fixedSize()
    }
}

/// One LED per agent playing in the orchestra (up to 4).
struct IslandOrchestraLEDs: View {
    let viewModel: RunViewModel

    var body: some View {
        let state = viewModel.orchestra
        let agents = (state?.runningTasks ?? []).compactMap { task -> String? in
            let item = state?.progress(of: task.id)
            return item?.activeAgent ?? item?.executor
        }
        HStack(spacing: 4) {
            ForEach(Array(agents.prefix(4).enumerated()), id: \.offset) { _, agent in
                LED(color: Theme.channel(agentId: agent, catalog: viewModel.catalog), size: 6)
            }
        }
        .accessibilityLabel(state?.islandLine(agentName: viewModel.agentName) ?? "Orquestra")
    }
}

private struct IslandCompactClick: ViewModifier {
    let viewModel: RunViewModel
    let orchestra: Bool

    func body(content: Content) -> some View {
        if orchestra {
            content.opensOrchestraOnClick(viewModel)
        } else {
            content.opensWindowOnClick(viewModel)
        }
    }
}
