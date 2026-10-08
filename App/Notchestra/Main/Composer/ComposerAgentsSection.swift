import AppKit
import NotchestraCore
import SwiftUI

/// Executor and reviewer pickers with the agent status (installed or not found), and the rounds stepper.
struct ComposerAgentsSection: View {
    @Bindable var model: ComposerModel
    /// Limits of the agents, for the warning above 80%. Nil hides it.
    var usage: UsageModel?

    var body: some View {
        DetailPanel(title: "Agentes", systemImage: "person.2") {
            Button {
                model.refreshAvailability()
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(.borderless)
            .help("Procurar os agentes de novo")
            .accessibilityLabel("Procurar os agentes de novo")
        } content: {
            if let catalog = model.catalog {
                Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 16) {
                    GridRow {
                        AgentPickerColumn(
                            title: "Executor", subtitle: "Faz a tarefa", catalog: catalog,
                            selection: $model.composer.executor, availability: model.availability
                        )
                        AgentPickerColumn(
                            title: "Revisor", subtitle: "Valida e devolve um veredito", catalog: catalog,
                            selection: $model.composer.reviewer, availability: model.availability
                        )
                    }
                }
                if model.composer.executor == model.composer.reviewer, !model.composer.executor.isEmpty {
                    Text("O mesmo agente vai executar e revisar.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let usage {
                    ComposerUsageAlerts(usage: usage, executor: model.composer.executor, reviewer: model.composer.reviewer) {
                        model.run.agentName($0)
                    }
                }
            } else {
                catalogError
            }

            Divider()

            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Máximo de rodadas")
                    Text("Para quando o revisor aprova ou ao chegar no limite.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text("\(model.composer.maxRounds)")
                    .font(.title3.weight(.semibold))
                    .monospacedDigit()
                    .frame(minWidth: 28, alignment: .trailing)
                    .accessibilityHidden(true)
                Stepper("Máximo de rodadas", value: $model.composer.maxRounds, in: ReviewLoopDraft.maxRoundsRange)
                    .labelsHidden()
                    .accessibilityValue("\(model.composer.maxRounds)")
                    .checkAnchor("rounds")
            }
        }
    }

    private var catalogError: some View {
        VStack(alignment: .leading, spacing: 8) {
            NoticeBox(systemImage: "exclamationmark.triangle.fill", color: StatusColor.failure, text: "Não foi possível ler agents.json.")
            if let error = model.run.catalogError {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            HStack {
                Button("Mostrar no Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([AgentCatalog.defaultURL])
                }
                Button("Tentar de novo") { model.prepare(runs: []) }
            }
            .controlSize(.small)
        }
    }
}

private struct AgentPickerColumn: View {
    let title: String
    let subtitle: String
    let catalog: AgentCatalog
    @Binding var selection: String
    let availability: [String: AgentAvailability]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.headline)
                Text(subtitle).font(.caption).foregroundStyle(.secondary)
            }
            Picker(title, selection: $selection) {
                ForEach(catalog.agents) { agent in
                    Text(availability[agent.id] == .notFound ? "\(agent.name) · não encontrado" : agent.name)
                        .tag(agent.id)
                }
            }
            .labelsHidden()
            .fixedSize()
            AgentStatusLine(availability: availability[selection])
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// "Instalado" with the path, "Não encontrado no PATH", or checking.
struct AgentStatusLine: View {
    let availability: AgentAvailability?

    var body: some View {
        Group {
            switch availability {
            case .installed(let path):
                Label {
                    Text("Instalado · ").foregroundStyle(.primary)
                        + Text((path as NSString).abbreviatingWithTildeInPath).foregroundStyle(.secondary)
                } icon: {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(StatusColor.success)
                }
                .help(path)
            case .notFound:
                Label {
                    Text("Não encontrado no PATH")
                } icon: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(StatusColor.failure)
                }
            case nil:
                HStack(spacing: 6) {
                    ProgressView().controlSize(.mini)
                    Text("Procurando…").foregroundStyle(.secondary)
                }
            }
        }
        .font(.caption)
        .lineLimit(1)
        .truncationMode(.middle)
    }
}

/// "Claude Code está em 85% da janela de 5h, reseta às 23:40." for the executor and the reviewer.
/// Only a warning: the run can still start.
private struct ComposerUsageAlerts: View {
    let usage: UsageModel
    let executor: String
    let reviewer: String
    let agentName: (String) -> String

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            let alerts = usage.alerts(
                executor: executor.isEmpty ? nil : executor, reviewer: reviewer.isEmpty ? nil : reviewer, now: context.date
            )
            if !alerts.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(alerts, id: \.agentId) { alert in
                        NoticeBox(
                            systemImage: "gauge.with.dots.needle.67percent",
                            color: alert.isStale ? StatusColor.neutral : StatusColor.warning,
                            text: text(alert, now: context.date)
                        )
                        .checkAnchor("usage-alert-\(alert.agentId)")
                    }
                }
            }
        }
        .onAppear { usage.refreshIfNeeded() }
    }

    private func text(_ alert: UsageAlert, now: Date) -> String {
        var text = UsageText.alert(alert, agentName: agentName(alert.agentId), now: now)
        if alert.isStale, let readAt = usage.board.snapshots[alert.agentId]?.readAt {
            text += " Atualizado \(UsageText.age(readAt, now: now))."
        }
        return text
    }
}
