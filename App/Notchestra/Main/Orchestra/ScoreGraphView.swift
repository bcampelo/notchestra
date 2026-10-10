import NotchestraCore
import SwiftUI

/// The plan as a graph: one column per dependency depth (`ScoreLayout`), lines from each task to the
/// tasks that wait for it, and a card per task.
struct ScoreGraphView<Card: View>: View {
    let score: Score
    let state: OrchestraState?
    var cardHeight: CGFloat = 150
    @ViewBuilder let card: (ScoreTask) -> Card

    static var cardWidth: CGFloat { 252 }
    static var columnGap: CGFloat { 44 }
    static var rowGap: CGFloat { 16 }

    private var layout: ScoreLayout { ScoreLayout(score: score) }

    var body: some View {
        let layout = layout
        let size = CGSize(
            width: CGFloat(layout.columns.count) * (Self.cardWidth + Self.columnGap) - Self.columnGap,
            height: CGFloat(layout.rows) * (cardHeight + Self.rowGap) - Self.rowGap
        )
        ZStack(alignment: .topLeading) {
            Canvas { context, _ in
                for edge in layout.edges {
                    guard let from = layout.positions[edge.from], let to = layout.positions[edge.to] else { continue }
                    let start = CGPoint(x: origin(from).x + Self.cardWidth, y: origin(from).y + cardHeight / 2)
                    let end = CGPoint(x: origin(to).x, y: origin(to).y + cardHeight / 2)
                    var path = Path()
                    path.move(to: start)
                    let bend = max(24, (end.x - start.x) / 2)
                    path.addCurve(to: end, control1: CGPoint(x: start.x + bend, y: start.y), control2: CGPoint(x: end.x - bend, y: end.y))
                    let done = state?.progress(of: edge.from).status == .merged
                    let color = done ? Theme.success.opacity(0.7) : Theme.textLabel.opacity(0.7)
                    context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: done ? [] : [4, 4]))
                    context.fill(Path(ellipseIn: CGRect(x: end.x - 3.5, y: end.y - 3.5, width: 7, height: 7)), with: .color(color))
                }
            }
            .frame(width: max(size.width, 1), height: max(size.height, 1))
            .accessibilityHidden(true)

            ForEach(score.tasks) { task in
                if let position = layout.positions[task.id] {
                    card(task)
                        .frame(width: Self.cardWidth, height: cardHeight)
                        .offset(x: origin(position).x, y: origin(position).y)
                }
            }
        }
        .frame(width: max(size.width, 1), height: max(size.height, 1), alignment: .topLeading)
    }

    private func origin(_ position: ScoreLayout.Position) -> CGPoint {
        CGPoint(
            x: CGFloat(position.column) * (Self.cardWidth + Self.columnGap),
            y: CGFloat(position.row) * (cardHeight + Self.rowGap)
        )
    }
}

/// One task while the orchestra runs, kept clean (step 10): LED and `T3 · TESTES` in the channel
/// color, state pill, title, the agent playing with its model ("Kiro · Sonnet") and the cost, with
/// the round pips. The rest (reviewer, last verdict, attempt, why, router) is on hover; clicking opens
/// the run of the task. The border lights in the channel of the agent playing now (`ScoreCard`).
/// "Abrir terminal" opens the task's log in its own window.
struct ScoreCardView: View {
    let task: ScoreTask
    let progress: OrchestraState.TaskProgress
    let catalog: AgentCatalog?
    let agentName: (String) -> String
    /// Verdicts by round, from the stage (the pips of rounds before the last).
    var verdicts: [Int: Bool] = [:]
    /// Estimated and real cost of the task (`CostSummary.task`).
    var cost: CostSummary.TaskLine?
    /// The task's own terminal window, once it has run.
    var terminal: TaskTerminalTarget?
    /// "Assumir" (or going to the session of a task already taken over). Nil when not offered.
    var onTakeOver: (() -> Void)?
    var isSelected = false
    let onOpen: () -> Void

    static let height: CGFloat = 134

    private var card: ScoreCard { ScoreCard(task: task, progress: progress, verdicts: verdicts) }

    private func channel(_ agent: String?) -> Color {
        agent.map { Theme.channel(agentId: $0, catalog: catalog) } ?? Theme.ledOff
    }

    private func channelText(_ agent: String?) -> Color {
        agent.map { Theme.channelText(agentId: $0, catalog: catalog) } ?? Theme.textLabel
    }

    private func isDim(_ card: ScoreCard) -> Bool { card.tone == .waiting || card.tone == .stopped }

    var body: some View {
        let card = card
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
        Button(action: onOpen) {
            VStack(alignment: .leading, spacing: 7) {
                header(card)
                Text(task.title.isEmpty ? "Sem título" : task.title)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(isDim(card) ? Theme.textSecondary : Theme.textPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                agent(card)
                footer(card)
            }
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .themePanel(radius: Theme.Radius.card, padding: nil, background: Theme.card)
            .overlay(shape.strokeBorder(border(card), lineWidth: isSelected ? 1.5 : 1))
            .background(ring(card).map { shape.inset(by: -4).stroke($0, lineWidth: 4) })
            .opacity(card.tone == .stopped ? 0.6 : 1)
            .contentShape(shape)
        }
        .buttonStyle(PressableStyle())
        // Hover lifts the card and lights its border in the channel playing (or the accent).
        .hoverLift(radius: Theme.Radius.card, color: card.workingAgent.map { channel($0) } ?? Theme.accent)
        .allowsHitTesting(progress.currentRunId != nil)
        .help(details(card))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(task.label), \(task.title), \(pill(card).text)")
        // Outside the card's button, so its click is its own.
        .overlay(alignment: .bottomTrailing) {
            HStack(spacing: 0) {
                if let onTakeOver {
                    TakeOverButton(action: onTakeOver, taskId: task.id, color: card.tone == .takenOver ? Theme.accentText : Theme.textTertiary)
                }
                if let terminal {
                    OpenTerminalButton(target: terminal)
                }
            }
            .padding(.trailing, 7)
            .padding(.bottom, 8)
        }
    }

    /// The channel of the agent playing; amber, red or green when the task needs or ended something.
    private func border(_ card: ScoreCard) -> Color {
        if isSelected { return Theme.accent }
        switch card.tone {
        case .working, .reviewing: return channel(card.workingAgent).opacity(0.5)
        case .decision, .takenOver: return Theme.accent.opacity(0.5)
        case .failed: return Theme.danger.opacity(0.55)
        case .merged, .waiting, .stopped: return .clear
        }
    }

    private func ring(_ card: ScoreCard) -> Color? {
        switch card.tone {
        case .working, .reviewing: channel(card.workingAgent).opacity(0.07)
        case .decision, .takenOver: Theme.accent.opacity(0.08)
        default: nil
        }
    }

    private func header(_ card: ScoreCard) -> some View {
        HStack(spacing: 8) {
            if card.tone == .reviewing {
                HStack(spacing: -3) {
                    LED(color: channel(card.executor), isOn: false)
                    LED(color: channel(card.reviewer))
                }
            } else {
                LED(color: channel(card.executor), isOn: card.executorLit)
            }
            SilkLabel(task.label, color: isDim(card) ? nil : channelText(card.executor))
                .layoutPriority(1)
            Spacer(minLength: 4)
            let pill = pill(card)
            StatePill(text: pill.text, color: pill.color, background: pill.background, dot: false)
        }
    }

    private func pill(_ card: ScoreCard) -> (text: String, color: Color, background: Color?) {
        switch card.tone {
        case .working: (progress.status == .resolvingConflict ? "Conflito" : "Executando", Theme.accentText, nil)
        case .reviewing: ("Revisando", channelText(card.reviewer), channel(card.reviewer).opacity(0.12))
        case .decision: ("Decisão", Theme.accentText, Theme.accent.opacity(0.14))
        case .takenOver: ("Com você", Theme.accentText, Theme.accent.opacity(0.14))
        case .failed: ("Falhou", Theme.dangerText, nil)
        case .merged: ("Mesclada", Theme.successText, nil)
        case .waiting: ("Na fila", Theme.textTertiary, Theme.inset)
        case .stopped: (progress.status == .skipped ? "Pulada" : "Cancelada", Theme.textTertiary, Theme.inset)
        }
    }

    /// The agent playing now with its model: the reviewer while it reviews, otherwise the executor.
    private func agent(_ card: ScoreCard) -> some View {
        let id = card.tone == .reviewing ? card.reviewer : card.executor
        return HStack(spacing: 6) {
            Text(id.map { AgentLabel.text(agentId: $0, catalog: catalog) } ?? "sem executor")
                .foregroundStyle(id == nil ? Theme.dangerText : (isDim(card) ? Theme.textLabel : channelText(id)))
            if card.tone == .reviewing {
                Text("revisa").foregroundStyle(Theme.textLabel)
            }
        }
        .font(.system(size: 12, weight: .medium))
        .lineLimit(1)
    }

    private func footer(_ card: ScoreCard) -> some View {
        HStack(spacing: 8) {
            RoundPips(pips: card.pips)
            Spacer(minLength: 4)
            costText
                .font(Theme.mono)
                .lineLimit(1)
            // Room for "Assumir" and "Abrir terminal", drawn over the card.
            Color.clear.frame(width: (terminal == nil ? 0 : 16) + (onTakeOver == nil ? 0 : 22), height: 1)
        }
        .frame(height: 14)
    }

    /// The real cost once measured, else the estimate.
    @ViewBuilder
    private var costText: some View {
        if let real = cost?.real, real.isMeasured, let usd = real.costUSD {
            Text(CostFormat.usd(usd, .portuguese) + (real.isPartial ? " +" : ""))
                .foregroundStyle(Theme.textSecondary)
        } else if let estimate = task.estimate?.costUSD ?? cost?.estimatedUSD {
            Text(CostFormat.estimate(estimate, .portuguese)).foregroundStyle(Theme.textTertiary)
        }
    }

    /// What the clean card leaves for the hover.
    private func details(_ card: ScoreCard) -> String {
        var lines = ["\(task.label) · \(task.kind.title) · complexidade \(task.complexity)"]
        if let executor = card.executor { lines.append("faz: " + name(executor)) }
        if let reviewer = card.reviewer { lines.append("revisa: " + name(reviewer)) }
        if progress.round > 0 { lines.append("rodada \(progress.round) de \(progress.maxRounds)") }
        if progress.attempt > 1 { lines.append("tentativa \(progress.attempt)") }
        if let verdict = progress.lastVerdict {
            lines.append((verdict.approved ? "✓ " : "✗ ") + verdict.summary)
        } else if let because = progress.skippedBecause {
            lines.append("Depende de \(because.uppercased())")
        } else if let detail = progress.detail {
            lines.append(detail)
        } else if progress.round == 0, !task.dependsOn.isEmpty, progress.status == .pending {
            lines.append("Espera " + task.dependsOn.map { $0.uppercased() }.joined(separator: " · "))
        }
        if let why = task.why { lines.append("Maestro: " + why) }
        if let real = cost?.real, real.isMeasured { lines.append("Custo real: " + CostFormat.real(real, .portuguese)) }
        if progress.currentRunId != nil { lines.append("Clique para abrir a execução.") }
        return lines.joined(separator: "\n")
    }

    private func name(_ agent: String) -> String {
        let model = catalog?.agents.first { $0.id == agent }?.model
        return agentName(agent) + (model.map { " (\($0))" } ?? "")
    }
}

/// The channel LED: lit with a glow while the agent works, dim when it waits, grey without agent.
struct AgentLED: View {
    let color: Color
    var isOn: Bool
    var isLit = true
    var size: CGFloat = 8

    var body: some View {
        Circle()
            .fill(isLit ? (isOn ? color : color.opacity(0.45)) : Theme.ledOff)
            .frame(width: size, height: size)
            .shadow(color: isOn ? color.opacity(0.75) : .clear, radius: 3)
            .accessibilityHidden(true)
    }
}
