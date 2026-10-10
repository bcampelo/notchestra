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

/// One task while the orchestra runs, on the MASTER: LED and `T3 · TESTES` in the channel color,
/// state pill, title, the two agents in their colors, the last verdict and the round pips. The border
/// lights in the channel of the agent playing now (`ScoreCard`). Clicking opens the run of the task.
struct ScoreCardView: View {
    let task: ScoreTask
    let progress: OrchestraState.TaskProgress
    let catalog: AgentCatalog?
    let agentName: (String) -> String
    /// Verdicts by round, from the stage (the pips of rounds before the last).
    var verdicts: [Int: Bool] = [:]
    var isSelected = false
    let onOpen: () -> Void

    private var card: ScoreCard { ScoreCard(task: task, progress: progress, verdicts: verdicts) }

    private func channel(_ agent: String?) -> Color {
        agent.map { Theme.channel(agentId: $0, catalog: catalog) } ?? Theme.ledOff
    }

    private func channelText(_ agent: String?) -> Color {
        agent.map { Theme.channelText(agentId: $0, catalog: catalog) } ?? Theme.textLabel
    }

    var body: some View {
        let card = card
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
        Button(action: onOpen) {
            VStack(alignment: .leading, spacing: 7) {
                header(card)
                Text(task.title.isEmpty ? "Sem título" : task.title)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(card.tone == .waiting || card.tone == .stopped ? Theme.textSecondary : Theme.textPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                agents(card)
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
        .help(progress.currentRunId == nil ? "Ainda não rodou" : "Abrir a execução de \(task.id.uppercased())")
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(task.label), \(task.title), \(pill(card).text)")
    }

    /// The channel of the agent playing; amber, red or green when the task needs or ended something.
    private func border(_ card: ScoreCard) -> Color {
        if isSelected { return Theme.accent }
        switch card.tone {
        case .working, .reviewing: return channel(card.workingAgent).opacity(0.5)
        case .decision: return Theme.accent.opacity(0.5)
        case .failed: return Theme.danger.opacity(0.55)
        case .merged, .waiting, .stopped: return .clear
        }
    }

    private func ring(_ card: ScoreCard) -> Color? {
        switch card.tone {
        case .working, .reviewing: channel(card.workingAgent).opacity(0.07)
        case .decision: Theme.accent.opacity(0.08)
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
                .help("Executor parado, revisor trabalhando")
            } else {
                LED(color: channel(card.executor), isOn: card.executorLit)
            }
            SilkLabel(task.label, color: card.tone == .waiting || card.tone == .stopped ? nil : channelText(card.executor))
                .layoutPriority(1)
                .help(task.role == nil ? task.kind.title : "\(task.label) · \(task.kind.title)")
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
        case .failed: ("Falhou", Theme.dangerText, nil)
        case .merged: ("Mesclada", Theme.successText, nil)
        case .waiting: ("Na fila", Theme.textTertiary, Theme.inset)
        case .stopped: (progress.status == .skipped ? "Pulada" : "Cancelada", Theme.textTertiary, Theme.inset)
        }
    }

    /// "kiro-sonnet → claude-haiku · R2/3", each agent in its channel color, with its model on hover.
    private func agents(_ card: ScoreCard) -> some View {
        let dim = card.tone == .waiting || card.tone == .stopped
        var text = Text(card.executor ?? "sem executor")
            .foregroundStyle(card.executor == nil ? Theme.dangerText : (dim ? Theme.textLabel : channelText(card.executor)))
        if let reviewer = card.reviewer {
            text = text + Text(" → ").foregroundStyle(Theme.textLabel)
                + Text(reviewer).foregroundStyle(dim ? Theme.textLabel : channelText(reviewer))
        }
        if progress.attempt > 1 {
            text = text + Text(" · tentativa \(progress.attempt)").foregroundStyle(Theme.textTertiary)
        }
        return text.font(Theme.mono).lineLimit(1).help(models(card))
    }

    private func models(_ card: ScoreCard) -> String {
        [card.executor.map { "faz: \(name($0))" }, card.reviewer.map { "revisa: \(name($0))" }]
            .compactMap { $0 }.joined(separator: "\n")
    }

    private func name(_ agent: String) -> String {
        let model = catalog?.agents.first { $0.id == agent }?.model
        return agentName(agent) + (model.map { " (\($0))" } ?? "")
    }

    private func footer(_ card: ScoreCard) -> some View {
        HStack(spacing: 8) {
            footerText(card)
                .font(.system(size: 11))
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            RoundPips(pips: card.pips)
        }
        .frame(height: 14)
    }

    @ViewBuilder
    private func footerText(_ card: ScoreCard) -> some View {
        if let verdict = progress.lastVerdict {
            (Text(verdict.approved ? "✓ " : "✗ ").foregroundStyle(verdict.approved ? Theme.successText : Theme.dangerText)
                + Text(verdict.summary).foregroundStyle(Theme.textTertiary))
                .help(verdict.summary)
        } else if let because = progress.skippedBecause {
            Text("Depende de \(because.uppercased())").foregroundStyle(Theme.textTertiary)
        } else if card.tone == .decision || card.tone == .failed, let detail = progress.detail {
            Text(detail).foregroundStyle(card.tone == .failed ? Theme.dangerText : Theme.accentText).help(detail)
        } else if progress.round == 0, !task.dependsOn.isEmpty, progress.status == .pending {
            Text("Espera " + task.dependsOn.map { $0.uppercased() }.joined(separator: " · "))
                .foregroundStyle(Theme.textLabel)
        }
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
