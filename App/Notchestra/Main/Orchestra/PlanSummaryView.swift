import NotchestraCore
import SwiftUI

/// The lean approval (step 10): at the top the total estimated cost, the agents and the estimated
/// time; then one row per task with the agent's LED, a short title, "Kiro · Sonnet", the cost and an
/// arrow. The details (criteria, the maestro's why, the router's reason, dependencies and the agent
/// swap) open inside the row. Numbers from `PlanOverview`; edits go through the `ScoreEditor`.
struct PlanSummaryView: View {
    let score: Score
    let overview: PlanOverview
    let catalog: AgentCatalog?
    let agentName: (String) -> String
    let maxParallel: Int
    let problems: (String) -> [ScoreEditor.Blocker]
    @Binding var expanded: Set<String>
    let onExecutor: (String, String) -> Void
    let onReviewer: (String, String) -> Void
    /// The quiet note at the right of the totals; off in the narrow panel next to the maestro.
    var showsNote = true

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            totals
            VStack(spacing: 0) {
                ForEach(Array(overview.rows.enumerated()), id: \.element.id) { index, row in
                    if index > 0 { Rectangle().fill(Theme.hairline).frame(height: 1) }
                    if let task = score.task(id: row.id) {
                        PlanRowView(
                            row: row, task: task, others: score.tasks, catalog: catalog, agentName: agentName,
                            problems: problems(row.id), isExpanded: expanded.contains(row.id),
                            onToggle: { toggle(row.id) },
                            onExecutor: { onExecutor($0, row.id) },
                            onReviewer: { onReviewer($0, row.id) }
                        )
                        .cascadeItem(index)
                    }
                }
            }
            .cascadeList(id: 0)
            .themePanel(radius: Theme.Radius.tile, padding: nil, background: Theme.card)
        }
        .themeAnimation(.entrada, value: expanded)
    }

    private func toggle(_ id: String) {
        if expanded.contains(id) { expanded.remove(id) } else { expanded.insert(id) }
    }

    // MARK: Totals

    private var totals: some View {
        HStack(alignment: .center, spacing: 0) {
            stat("Custo estimado", CostFormat.estimate(overview.estimatedUSD, .portuguese),
                 note: "\(overview.rows.count) \(overview.rows.count == 1 ? "tarefa" : "tarefas")")
            divider
            stat("Agentes", "\(overview.agentCount)", note: agentsNote)
            divider
            stat("Tempo estimado", overview.duration.text, note: "até \(maxParallel) em paralelo")
            Spacer(minLength: 12)
            if showsNote {
                Text("Confira antes de qualquer agente mexer no código.")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textTertiary)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 220, alignment: .trailing)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .themePanel(radius: Theme.Radius.tile, padding: nil, background: Theme.card)
        .accessibilityElement(children: .combine)
        .help("Custo: tokens típicos por tipo e complexidade (ou a média real do histórico) vezes o preço do models.json. Tempo: minutos típicos por complexidade, ajustados pela velocidade do executor, com as dependências e o limite de tarefas em paralelo.")
    }

    /// The channels playing, one LED each.
    private var agentsNote: String {
        var ids: [String] = []
        for task in score.tasks {
            for id in [task.executor, task.reviewer].compactMap({ $0 }) where !ids.contains(id) { ids.append(id) }
        }
        return ids.map { AgentLabel.text(agentId: $0, catalog: catalog) }.joined(separator: ", ")
    }

    private var divider: some View {
        Rectangle().fill(Theme.hairline).frame(width: 1, height: 40).padding(.horizontal, 20)
    }

    private func stat(_ title: String, _ value: String, note: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            SilkLabel(title)
            Text(value)
                .font(.system(size: 20, weight: .bold, design: .monospaced))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
                .fixedSize()
            Text(note)
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.textTertiary)
                .lineLimit(1)
                .frame(maxWidth: 260, alignment: .leading)
        }
    }
}

/// One task of the lean approval. Clicking the row (or its arrow) opens the details in place.
private struct PlanRowView: View {
    let row: PlanOverview.Row
    let task: ScoreTask
    let others: [ScoreTask]
    let catalog: AgentCatalog?
    let agentName: (String) -> String
    let problems: [ScoreEditor.Blocker]
    let isExpanded: Bool
    let onToggle: () -> Void
    let onExecutor: (String) -> Void
    let onReviewer: (String) -> Void

    private func channel(_ agent: String?) -> Color {
        agent.map { Theme.channel(agentId: $0, catalog: catalog) } ?? Theme.danger
    }

    private func channelText(_ agent: String?) -> Color {
        agent.map { Theme.channelText(agentId: $0, catalog: catalog) } ?? Theme.dangerText
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: onToggle) {
                HStack(spacing: 12) {
                    // Nobody plays yet: the LED shows the executor's channel without the glow.
                    AgentLED(color: channel(row.executor), isOn: false, isLit: row.executor != nil)
                    SilkLabel(row.label, color: channelText(row.executor))
                        .frame(width: 112, alignment: .leading)
                    Text(row.title.isEmpty ? "Sem título" : row.title)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                    if !problems.isEmpty {
                        Image(systemName: "exclamationmark.octagon.fill")
                            .foregroundStyle(Theme.dangerText)
                            .help(problems.map { $0.message(agentName: agentName) }.joined(separator: "\n"))
                            .accessibilityLabel("Tem problemas")
                    }
                    Spacer(minLength: 12)
                    Text(row.executor.map { AgentLabel.text(agentId: $0, catalog: catalog) } ?? "sem executor")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(channelText(row.executor))
                        .lineLimit(1)
                        .fixedSize()
                    Text(row.costUSD.map { CostFormat.estimate($0, .portuguese) } ?? "sem preço")
                        .font(Theme.monoBody)
                        .foregroundStyle(Theme.textSecondary)
                        .frame(width: 92, alignment: .trailing)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.textLabel)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                        .frame(width: 14)
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, 16)
                .frame(height: 46)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .background(isExpanded ? Theme.inset.opacity(0.6) : .clear)
            .help(isExpanded ? "Fechar os detalhes" : "Ver critérios, motivo e dependências")
            .accessibilityLabel("\(row.label), \(row.title), \(row.executor.map { AgentLabel.text(agentId: $0, catalog: catalog) } ?? "sem executor")")
            .accessibilityHint(isExpanded ? "Fecha os detalhes" : "Abre os detalhes")
            .accessibilityAddTraits(isExpanded ? .isSelected : [])
            if isExpanded {
                details
                    .entranceTransition(from: .top)
            }
        }
    }

    // MARK: Details

    private var details: some View {
        Grid(alignment: .topLeading, horizontalSpacing: 18, verticalSpacing: 10) {
            ForEach(Array(problems.enumerated()), id: \.offset) { _, problem in
                GridRow {
                    Color.clear.frame(width: 1, height: 1)
                    Label(problem.message(agentName: agentName), systemImage: "xmark.octagon.fill")
                        .foregroundStyle(Theme.dangerText)
                }
            }
            if !task.criteria.isEmpty {
                GridRow {
                    fieldLabel("Critérios")
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(task.criteria.enumerated()), id: \.offset) { _, criterion in
                            HStack(alignment: .firstTextBaseline, spacing: 7) {
                                Text("•").foregroundStyle(Theme.textLabel)
                                Text(criterion).foregroundStyle(Theme.textPrimary)
                            }
                        }
                    }
                }
            }
            if let why = task.why {
                GridRow {
                    fieldLabel("Maestro")
                    Text(why).foregroundStyle(Theme.textSecondary)
                }
            }
            if let routing = task.routing {
                GridRow {
                    fieldLabel("Roteador")
                    Text(routing.text(agentName: agentName)).foregroundStyle(Theme.textSecondary)
                }
            }
            GridRow {
                fieldLabel("Depende de")
                Text(dependencies).foregroundStyle(task.dependsOn.isEmpty ? Theme.textTertiary : Theme.textSecondary)
            }
            GridRow {
                fieldLabel("Agentes")
                HStack(spacing: 18) {
                    agentMenu("faz", selected: task.executor, action: onExecutor)
                    agentMenu("revisa", selected: task.reviewer, action: onReviewer)
                    Spacer(minLength: 0)
                    Text("\(task.kind.title) · complexidade \(task.complexity) · \(PlanDuration.text(minutes: row.minutes))")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.textTertiary)
                }
            }
        }
        .font(.system(size: 12.5))
        .lineSpacing(2)
        .fixedSize(horizontal: false, vertical: true)
        .textSelection(.enabled)
        .padding(.leading, 16 + 8 + 12)
        .padding(.trailing, 16)
        .padding(.top, 4)
        .padding(.bottom, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.inset.opacity(0.6))
    }

    private var dependencies: String {
        guard !task.dependsOn.isEmpty else { return "Nenhuma. Começa logo." }
        return task.dependsOn.map { id in
            let title = others.first { $0.id == id }?.title ?? ""
            return title.isEmpty ? id.uppercased() : "\(id.uppercased()) · \(title)"
        }.joined(separator: "\n")
    }

    private func fieldLabel(_ text: String) -> some View {
        SilkLabel(text).padding(.top, 2).frame(width: 92, alignment: .leading)
    }

    private func agentMenu(_ verb: String, selected: String?, action: @escaping (String) -> Void) -> some View {
        HStack(spacing: 6) {
            Text(verb).foregroundStyle(Theme.textLabel)
            // Borderless menus draw only one text of the label: keep it a single string.
            Menu {
                ForEach(catalog?.agents ?? []) { agent in
                    Button(agent.model.map { "\(agent.name) (\($0))" } ?? agent.name) { action(agent.id) }
                }
            } label: {
                Text(selected.map { AgentLabel.text(agentId: $0, catalog: catalog) } ?? "Escolher")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .foregroundStyle(channelText(selected))
            .tint(channelText(selected))
            .help(verb == "faz" ? "Trocar o executor" : "Trocar o revisor")
        }
        .font(.system(size: 12, weight: .medium))
    }
}
