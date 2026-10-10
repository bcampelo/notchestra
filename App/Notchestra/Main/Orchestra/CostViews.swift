import NotchestraCore
import SwiftUI

/// Estimated cost of the plan before it is approved: the total and one channel per agent.
/// Numbers from `CostSummary.estimate` (each task's `ScoreTask.estimate`).
struct PlanCostStrip: View {
    let score: Score
    let catalog: AgentCatalog?
    let agentName: (String) -> String

    var body: some View {
        let summary = CostSummary.estimate(of: score)
        let unpriced = CostSummary.unpricedTasks(in: score)
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 14) {
                SilkLabel("Custo estimado")
                Text(CostFormat.estimate(summary.estimatedUSD, .portuguese))
                    .font(.system(size: 20, weight: .bold, design: .monospaced))
                    .foregroundStyle(Theme.textPrimary)
                    .accessibilityLabel("Custo estimado do plano, \(CostFormat.estimate(summary.estimatedUSD, .portuguese))")
                Text("\(score.tasks.count) tarefas · \(summary.agents.count) agentes")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textTertiary)
                Spacer(minLength: 8)
            }
            HStack(spacing: 18) {
                ForEach(summary.agents, id: \.agentId) { line in
                    HStack(spacing: 7) {
                        LED(color: Theme.channel(agentId: line.agentId, catalog: catalog), size: 7)
                        Text(agentName(line.agentId))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Theme.channelText(agentId: line.agentId, catalog: catalog))
                        Text(line.estimatedUSD.map { CostFormat.usd($0, .portuguese) } ?? "sem preço")
                            .font(Theme.monoBody)
                            .foregroundStyle(Theme.textSecondary)
                    }
                    .fixedSize()
                }
            }
            Text(note(unpriced: unpriced))
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .themePanel(radius: Theme.Radius.tile, padding: nil, background: Theme.card)
        .accessibilityElement(children: .contain)
    }

    private func note(unpriced: [String]) -> String {
        var text = "Tokens típicos por tipo e complexidade (ou a média real do histórico) vezes o preço de cada modelo no models.json."
        if !unpriced.isEmpty {
            text += " Sem preço: " + unpriced.map { $0.uppercased() }.joined(separator: ", ") + " (agente sem perfil)."
        }
        return text
    }
}

/// Estimated and real cost per agent, at the end of the orchestra (`CostSummary`). An agent
/// whose CLI reports nothing per call shows "não medido", never a number.
struct OrchestraCostPanel: View {
    let summary: CostSummary
    /// The maestro's agent, marked in its row.
    let maestro: String?
    let catalog: AgentCatalog?
    let agentName: (String) -> String

    var body: some View {
        DetailPanel(title: "Custo · estimado e real") {
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 24, verticalSpacing: 9) {
                GridRow {
                    SilkLabel("Agente")
                    SilkLabel("Estimado").gridColumnAlignment(.trailing)
                    SilkLabel("Real").gridColumnAlignment(.trailing)
                    SilkLabel("Tokens").gridColumnAlignment(.trailing)
                    SilkLabel("Chamadas")
                }
                ForEach(summary.agents, id: \.agentId) { line in
                    GridRow {
                        HStack(spacing: 7) {
                            LED(color: Theme.channel(agentId: line.agentId, catalog: catalog), size: 7)
                            Text(agentName(line.agentId))
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(Theme.channelText(agentId: line.agentId, catalog: catalog))
                            if line.agentId == maestro, summary.maestro.calls > 0 {
                                Text("maestro").font(.system(size: 11)).foregroundStyle(Theme.textLabel)
                            }
                        }
                        Text(line.estimatedUSD.map { CostFormat.estimate($0, .portuguese) } ?? "—")
                            .font(Theme.monoBody)
                            .foregroundStyle(Theme.textSecondary)
                        real(line.real)
                        Text(line.real.isMeasured ? CostFormat.tokens(Double(line.real.inputTokens + line.real.outputTokens), .portuguese) : "—")
                            .font(Theme.monoBody)
                            .foregroundStyle(Theme.textTertiary)
                        Text(calls(line.real))
                            .font(.system(size: 11.5))
                            .foregroundStyle(Theme.textTertiary)
                    }
                }
                GridRow {
                    Rectangle().fill(Theme.hairline).frame(height: 1).gridCellColumns(5)
                }
                GridRow {
                    Text("Total").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Theme.textPrimary)
                    Text(CostFormat.estimate(summary.estimatedUSD, .portuguese))
                        .font(Theme.monoBody.weight(.semibold))
                        .foregroundStyle(Theme.textPrimary)
                    real(summary.real, bold: true)
                    Text("")
                    Text("")
                }
            }
            Text("Real vem do evento final de cada chamada: o Claude informa o preço, o Gemini os tokens (preço do models.json). Kiro e Codex não informam o gasto por chamada e ficam como não medido; o total real só soma o que foi medido.")
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func real(_ totals: CallTotals, bold: Bool = false) -> some View {
        let measured = totals.isMeasured
        let text = !measured ? "não medido" : totals.costUSD.map { CostFormat.usd($0, .portuguese) } ?? "sem preço"
        return Text(text + (totals.isPartial ? " +" : ""))
            .font(measured ? Theme.monoBody.weight(bold ? .semibold : .regular) : .system(size: 12, weight: .regular).italic())
            .foregroundStyle(measured ? Theme.textPrimary : Theme.textLabel)
            .help(CostFormat.real(totals, .portuguese))
    }

    private func calls(_ totals: CallTotals) -> String {
        guard totals.calls > 0 else { return "nenhuma" }
        if totals.unmeasuredCalls == 0 { return "\(totals.calls) medidas" }
        if totals.measuredCalls == 0 { return "\(totals.calls) sem medição" }
        return "\(totals.measuredCalls) de \(totals.calls) medidas"
    }
}

extension TaskEstimate.Part {
    /// "250k de entrada, 15k de saída · ≈ US$ 0,34 · padrão".
    var text: String {
        let tokens = "\(CostFormat.tokens(self.tokens.input, .portuguese)) de entrada, \(CostFormat.tokens(self.tokens.output, .portuguese)) de saída"
        return "\(tokens) · \(CostFormat.estimate(costUSD, .portuguese)) · \(source.text)"
    }
}

extension TokenEstimate.Source {
    var text: String {
        switch self {
        case .standard: "padrão por tipo e complexidade"
        case .history(let n): "média real de \(n) \(n == 1 ? "execução" : "execuções") deste agente"
        case .similar(let n): "média real de \(n) \(n == 1 ? "execução" : "execuções") de outros agentes"
        }
    }
}
