import NotchestraCore
import SwiftUI

/// Expanded island while running: active agent and role, last output line, last verdict, cancel.
struct RunDetailsView: View {
    let viewModel: RunViewModel

    private var state: RunState { viewModel.state }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 10) {
                header
                outputLine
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
        HStack(spacing: 10) {
            if let agent = state.activeAgent {
                AgentBadge(name: viewModel.agentName(agent.id), isWorking: true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(viewModel.agentName(agent.id))
                        .font(.headline)
                    Text(agent.role.workingLabel)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            } else {
                ProgressView()
                    .controlSize(.small)
                    .frame(width: 28, height: 28)
                Text(state.round == 0 ? "Preparando…" : "Próximo agente…")
                    .font(.headline)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 1) {
                Text(state.roundLabel)
                    .font(.subheadline.weight(.medium))
                    .monospacedDigit()
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text(Formatters.elapsed(state.elapsed(at: context.date)))
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var outputLine: some View {
        Text(state.lastOutputLine ?? "Sem saída ainda")
            .font(.caption.monospaced())
            .foregroundStyle(state.lastOutputLine == nil ? .tertiary : .secondary)
            .lineLimit(2)
            .fixedSize(horizontal: false, vertical: true)
            .truncationMode(.tail)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(8)
            .background(.quinary, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .accessibilityLabel("Última saída: \(state.lastOutputLine ?? "nenhuma")")
    }

    private func verdictLine(_ last: RunState.RoundVerdict) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: last.verdict.approved ? "checkmark.circle.fill" : "xmark.circle.fill")
                .foregroundStyle(last.verdict.approved ? Theme.success : Theme.danger)
            Text("Rodada \(last.round): \(last.verdict.summary)")
                .font(.callout)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private var footer: some View {
        HStack {
            if state.isCancelling {
                ProgressView().controlSize(.mini)
                Text("Cancelando…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                viewModel.openInWindow()
            } label: {
                Label("Abrir", systemImage: "macwindow")
            }
            .controlSize(.small)
            .help("Abre esta execução na janela do Notchestra")
            .checkAnchor("island-open")
            Button(role: .destructive) {
                viewModel.cancel()
            } label: {
                Label("Cancelar", systemImage: "stop.fill")
            }
            .controlSize(.small)
            .disabled(state.isCancelling)
            .help("Para o agente atual e encerra a execução")
            .checkAnchor("island-cancel")
        }
    }
}
