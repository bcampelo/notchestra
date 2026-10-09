import AppKit
import NotchestraCore
import SwiftUI

/// The desk of the composer (`Compositor.dc.html`): the executor and reviewer cards (click to pick
/// the agent), "⇄ inverter", the rounds stepper and the limit warnings of the chosen agents.
struct ComposerAgentsSection: View {
    @Bindable var model: ComposerModel
    /// Limits of the agents, for the bars and the warning above 80%. Nil hides them.
    var usage: UsageModel?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            DetailPanel(title: "Mesa") {
                HStack(spacing: 6) {
                    Button {
                        model.composer.swapAgents()
                    } label: {
                        Text("⇄ inverter")
                    }
                    .buttonStyle(.theme(.secondary, size: .small))
                    .disabled(model.composer.executor.isEmpty && model.composer.reviewer.isEmpty)
                    .help("Trocar executor e revisor")
                    HeaderIconButton(systemImage: "arrow.clockwise", label: "Procurar os agentes de novo", help: "Procurar os agentes de novo") {
                        model.refreshAvailability()
                    }
                }
            } content: {
                if let catalog = model.catalog {
                    HStack(alignment: .top, spacing: 10) {
                        DeskAgentCard(
                            title: "Executor", catalog: catalog, selection: $model.composer.executor,
                            availability: model.availability, usage: usage
                        )
                        DeskAgentCard(
                            title: "Revisor", catalog: catalog, selection: $model.composer.reviewer,
                            availability: model.availability, usage: usage
                        )
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    if model.composer.executor == model.composer.reviewer, !model.composer.executor.isEmpty {
                        Text("O mesmo agente vai executar e revisar.")
                            .font(.system(size: 11.5))
                            .foregroundStyle(Theme.textTertiary)
                    }
                } else {
                    catalogError
                }
            }

            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 4) {
                    SilkLabel("Rodadas")
                    Text("Máximo antes de parar sem aprovação")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.textTertiary)
                }
                Spacer()
                RoundStepper(value: $model.composer.maxRounds, range: ReviewLoopDraft.maxRoundsRange, label: "Máximo de rodadas", plusAnchor: "rounds")
            }
            .padding(16)
            .themePanel(radius: Theme.Radius.panel, padding: nil, background: Theme.card)

            if let usage {
                ComposerUsageAlerts(usage: usage, executor: model.composer.executor, reviewer: model.composer.reviewer) {
                    model.run.agentName($0)
                }
            }
        }
    }

    private var catalogError: some View {
        VStack(alignment: .leading, spacing: 8) {
            NoticeBox(systemImage: "exclamationmark.triangle.fill", color: StatusColor.failure, text: "Não foi possível ler agents.json.")
            if let error = model.run.catalogError {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(Theme.textTertiary)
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

/// One side of the desk: EXECUTOR with the agent's LED, its name (a menu to pick another), model and
/// whether it was found, and the bar of its most used limit window. The border takes the channel color.
private struct DeskAgentCard: View {
    let title: String
    let catalog: AgentCatalog
    @Binding var selection: String
    let availability: [String: AgentAvailability]
    let usage: UsageModel?

    private var agent: AgentDefinition? { catalog.agents.first { $0.id == selection } }

    var body: some View {
        let channel = agent.map { Theme.channel(of: $0) } ?? Theme.idle
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                SilkLabel(title, size: 9.5)
                Spacer()
                LED(color: channel, isOn: agent != nil && availability[selection] != .notFound, size: 7)
            }
            Menu {
                Picker(title, selection: $selection) {
                    ForEach(catalog.agents) { agent in
                        Text(availability[agent.id] == .notFound ? "\(agent.name) · não encontrado" : agent.name)
                            .tag(agent.id)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } label: {
                Text(agent?.name ?? "Escolher")
                    .font(.system(size: 17, weight: .bold))
                    .tracking(-0.17)
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Escolher o \(title.lowercased())")
            .accessibilityLabel("\(title): \(agent?.name ?? "nenhum")")
            Text(statusLine)
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(availability[selection] == .notFound ? Theme.dangerText : Theme.textLabel)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(availabilityHelp)
            if let agent, let usage { limit(agent, usage: usage) }
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.window, in: RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous)
                .strokeBorder(agent == nil ? Theme.hairline : channel.opacity(0.4), lineWidth: 1)
        )
    }

    /// "opus · instalado", "não encontrado", "procurando…".
    private var statusLine: String {
        let state = switch availability[selection] {
        case .installed: "instalado"
        case .notFound: "não encontrado"
        case nil: "procurando…"
        }
        return [agent?.model, state].compactMap { $0 }.joined(separator: " · ")
    }

    private var availabilityHelp: String {
        if case .installed(let path) = availability[selection] { return path }
        return availability[selection] == .notFound ? "Não encontrado no PATH" : ""
    }

    @ViewBuilder
    private func limit(_ agent: AgentDefinition, usage: UsageModel) -> some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            if let snapshot = usage.board[agent.id]?.snapshot, let window = snapshot.mostUsed(now: context.date) {
                let percent = window.currentPercent(now: context.date)
                let high = percent >= UsageSnapshot.warningPercent
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(UsageText.shortName(window))
                        Spacer()
                        Text(UsageText.percent(percent))
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(high ? Theme.accentText : Theme.textTertiary)
                    }
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.textTertiary)
                    LimitBar(fraction: percent / 100, color: snapshot.isStale(now: context.date) ? Theme.idle : Theme.channel(of: agent), value: "", height: 3)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(UsageText.spoken(window, now: context.date))
            }
        }
    }
}

/// − value + of the MASTER: the value in amber SF Mono between two small buttons.
struct RoundStepper: View {
    @Binding var value: Int
    let range: ClosedRange<Int>
    let label: String
    /// Anchor of the + button for the debug interaction check.
    var plusAnchor = ""

    var body: some View {
        HStack(spacing: 4) {
            stepButton("minus", enabled: value > range.lowerBound) { value = max(range.lowerBound, value - 1) }
            Text("\(value)")
                .font(.system(size: 16, design: .monospaced))
                .foregroundStyle(Theme.accentText)
                .frame(width: 34)
            stepButton("plus", enabled: value < range.upperBound) { value = min(range.upperBound, value + 1) }
                .checkAnchor(plusAnchor)
        }
        .padding(3)
        .background(Theme.window, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue("\(value)")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: value = min(range.upperBound, value + 1)
            case .decrement: value = max(range.lowerBound, value - 1)
            @unknown default: break
            }
        }
    }

    private func stepButton(_ symbol: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(enabled ? Theme.textPrimary : Theme.textLabel)
                .frame(width: 30, height: 30)
                .background(Theme.panel, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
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
                    Text("Instalado · ").foregroundStyle(Theme.textPrimary)
                        + Text((path as NSString).abbreviatingWithTildeInPath).foregroundStyle(Theme.textTertiary)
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
                    Text("Procurando…").foregroundStyle(Theme.textTertiary)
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
                            systemImage: "clock",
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
