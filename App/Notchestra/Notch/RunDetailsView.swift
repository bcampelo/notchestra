import NotchestraCore
import SwiftUI

/// Expanded island while running (`Notch.dc.html`, state 2): the mascot, who works and on what, the
/// round and the time, the last output line, one channel per agent and the buttons.
struct RunDetailsView: View {
    let viewModel: RunViewModel

    private var state: RunState { viewModel.state }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 12) {
                header
                IslandOutputLine(text: state.lastOutputLine)
                    .accessibilityLabel("Última saída: \(state.lastOutputLine ?? "nenhuma")")
                if let last = state.lastVerdict {
                    verdictLine(last)
                }
            }
            .opensWindowOnClick(viewModel)
            .checkAnchor("island-info")
            footer
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            MascotView(pose: viewModel.mascotPose(for: .expanded), baton: viewModel.baton)
            IslandTitle(title: title, subtitle: viewModel.detail.record?.config.task)
            VStack(alignment: .trailing, spacing: 3) {
                Text(state.shortRoundLabel)
                    .font(.system(size: 13, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(Theme.accent)
                    .accessibilityLabel(state.roundLabel)
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text(StageClock.text(state.elapsed(at: context.date)))
                        .font(.system(size: 11, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(Theme.textLabel)
                }
            }
            .fixedSize()
        }
    }

    /// "Claude está revisando", "Kiro está executando".
    private var title: String {
        guard let agent = state.activeAgent else {
            return state.round == 0 ? "Preparando…" : "Próximo agente…"
        }
        let verb = agent.role == .reviewer ? "revisando" : "executando"
        return "\(viewModel.agentName(agent.id)) está \(verb)"
    }

    private func verdictLine(_ last: RunState.RoundVerdict) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: last.verdict.approved ? "checkmark" : "xmark")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(last.verdict.approved ? Theme.successText : Theme.dangerText)
            Text("R\(last.round) · \(last.verdict.summary)")
                .font(.system(size: 12))
                .foregroundStyle(Theme.textTertiary)
                .lineLimit(1)
                .truncationMode(.tail)
                .help(last.verdict.summary)
        }
        .accessibilityElement(children: .combine)
    }

    private var footer: some View {
        HStack(spacing: 10) {
            TimelineView(.periodic(from: .now, by: 0.5)) { context in
                HStack(spacing: 10) {
                    channel(.executor, now: context.date)
                    channel(.reviewer, now: context.date)
                }
            }
            if state.isCancelling {
                ProgressView().controlSize(.mini)
                Text("Cancelando…")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textTertiary)
            }
            Button("Abrir") { viewModel.openInWindow() }
                .islandButton()
                .help("Abre esta execução na janela do Notchestra")
                .checkAnchor("island-open")
            Button {
                viewModel.cancel()
            } label: {
                Image(systemName: "stop.fill")
            }
            .islandButton(.danger)
            .disabled(state.isCancelling)
            .help("Para o agente atual e encerra a execução")
            .accessibilityLabel("Cancelar")
            .checkAnchor("island-cancel")
        }
    }

    /// "KIRO" and its meter, in the channel color; dim when it is not its turn.
    @ViewBuilder
    private func channel(_ role: AgentRole, now: Date) -> some View {
        if let id = viewModel.agent(for: role) {
            let color = Theme.channel(agentId: id, catalog: viewModel.catalog)
            let isActive = state.activeAgent?.id == id && state.activeAgent?.role == role
            HStack(spacing: 8) {
                SilkLabel(viewModel.agentName(id), color: color, size: 9.5)
                    .lineLimit(1)
                    .fixedSize()
                ChannelMeter(reading: isActive ? viewModel.meter(of: id, at: now) : .silent, color: color,
                             orientation: .horizontal, length: 70, thickness: 3)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .opacity(isActive ? 1 : 0.6)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(viewModel.agentName(id)), \(role.label.lowercased())")
        }
    }
}
