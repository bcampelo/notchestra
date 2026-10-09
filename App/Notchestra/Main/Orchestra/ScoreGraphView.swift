import NotchestraCore
import SwiftUI

/// The plan as a graph: one column per dependency depth (`ScoreLayout`), lines from each task to the
/// tasks that wait for it, and a card per task.
struct ScoreGraphView<Card: View>: View {
    let score: Score
    let state: OrchestraState?
    var cardHeight: CGFloat = 150
    @ViewBuilder let card: (ScoreTask) -> Card

    static var cardWidth: CGFloat { 224 }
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
                    let color = done ? StatusColor.success.opacity(0.7) : Color.secondary.opacity(0.45)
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

/// One task while the orchestra runs: label (id and the maestro's role) and state, title, agent with
/// its LED and model, round and the last verdict. Clicking opens the run of the task.
struct ScoreCardView: View {
    let task: ScoreTask
    let progress: OrchestraState.TaskProgress
    let catalog: AgentCatalog?
    let agentName: (String) -> String
    var isSelected = false
    let onOpen: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    private var executor: String? { progress.executor ?? task.executor }
    private var reviewer: String? { progress.reviewer ?? task.reviewer }
    private var isActive: Bool { progress.status == .running || progress.status == .resolvingConflict }
    private var channel: Color { executor.map { Color(agentId: $0, catalog: catalog) } ?? .accentColor }

    var body: some View {
        Button(action: onOpen) {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 6) {
                    // "T3 · TESTES" with the maestro's role; the kind when there is none.
                    Text(task.label)
                        .font(.caption.monospaced().weight(.semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .help(task.role == nil ? task.id.uppercased() : "\(task.label) · \(task.kind.title)")
                    if task.role == nil {
                        Text(task.kind.title)
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    Spacer(minLength: 4)
                    Label(progress.status.title, systemImage: progress.status.symbol)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(progress.status.color)
                        .labelStyle(.titleAndIcon)
                        .lineLimit(1)
                }
                Text(task.title.isEmpty ? "Sem título" : task.title)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(task.title.isEmpty ? .secondary : .primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                agentLine
                footerLine
            }
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(colorScheme == .dark ? Color(white: 0.2) : Color.white)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(isSelected ? Color.accentColor : (isActive ? channel.opacity(0.85) : Color.primary.opacity(0.1)),
                                  lineWidth: isSelected || isActive ? 1.5 : 0.5)
            )
            .shadow(color: .black.opacity(colorScheme == .dark ? 0.3 : 0.06), radius: 3, y: 1)
            .opacity(progress.status == .skipped || progress.status == .cancelled ? 0.6 : 1)
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .allowsHitTesting(progress.currentRunId != nil)
        .help(progress.currentRunId == nil ? "Ainda não rodou" : "Abrir a execução de \(task.id.uppercased())")
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(task.label), \(task.title), \(progress.status.title)")
    }

    private var agentLine: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                AgentLED(color: channel, isOn: isActive, isLit: executor != nil)
                if let executor {
                    Text(agentName(executor))
                        .font(.caption.weight(.medium))
                        .lineLimit(1)
                        .layoutPriority(1)
                    if let model = catalog?.agents.first(where: { $0.id == executor })?.model {
                        Text(model)
                            .font(.caption2.monospaced())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                } else {
                    Text("Sem executor").font(.caption).foregroundStyle(StatusColor.failure)
                }
            }
            if let reviewer {
                Text("revisa: \(agentName(reviewer))")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .padding(.leading, 14)
            }
        }
    }

    @ViewBuilder
    private var footerLine: some View {
        HStack(spacing: 6) {
            if progress.round > 0 {
                Text(progress.attempt > 1 ? "Rodada \(progress.round)/\(progress.maxRounds) · tentativa \(progress.attempt)"
                                          : "Rodada \(progress.round)/\(progress.maxRounds)")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .layoutPriority(1)
            }
            if let verdict = progress.lastVerdict {
                Label(verdict.summary, systemImage: verdict.approved ? "checkmark" : "xmark")
                    .foregroundStyle(verdict.approved ? StatusColor.success : StatusColor.failure)
                    .lineLimit(1)
            } else if let because = progress.skippedBecause {
                Text("Depende de \(because.uppercased())").foregroundStyle(.secondary)
            } else if progress.status == .waitingDecision, let detail = progress.detail {
                Text(detail).foregroundStyle(StatusColor.warning).lineLimit(1)
            } else if progress.round == 0, !task.dependsOn.isEmpty, progress.status == .pending {
                Text("Depois de " + task.dependsOn.map { $0.uppercased() }.joined(separator: ", "))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
        }
        .font(.caption2)
        .frame(height: 14)
    }
}

/// The channel LED: lit with a glow while the agent works, dim when it waits, grey without agent.
struct AgentLED: View {
    let color: Color
    var isOn: Bool
    var isLit = true
    var size: CGFloat = 8

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Circle()
            .fill(isLit ? (isOn ? color : color.opacity(0.45)) : (colorScheme == .dark ? Color(white: 0.3) : Color(white: 0.8)))
            .frame(width: size, height: size)
            .shadow(color: isOn ? color.opacity(0.75) : .clear, radius: 3)
            .accessibilityHidden(true)
    }
}
