import NotchestraCore
import SwiftUI

/// The strip under the header (`Janela.dc.html`): one card per agent (executor and reviewer) and the
/// "Rodadas" card. Picking a round there filters the terminal, the verdict and the files.
struct RunAgentsStrip: View {
    let detail: RunDetail
    let catalog: AgentCatalog?
    let agentName: (String) -> String
    let selectedRound: Int?
    let onSelect: (Int) -> Void
    let onSelectAll: () -> Void

    var body: some View {
        // The cards follow the clock (elapsed time, lines per second) only while the run is live.
        TimelineView(.periodic(from: .now, by: detail.state.isActive ? 0.5 : 3600)) { context in
            HStack(alignment: .top, spacing: 12) {
                RunAgentCardView(
                    card: RunAgentCard.make(.executor, detail: detail, round: selectedRound, now: context.date),
                    catalog: catalog, agentName: agentName
                )
                RunAgentCardView(
                    card: RunAgentCard.make(.reviewer, detail: detail, round: selectedRound, now: context.date),
                    catalog: catalog, agentName: agentName
                )
                RoundsCard(
                    timeline: RoundTimeline(progress: detail.rounds, maxRounds: detail.maxRounds, isActive: detail.state.isActive),
                    executor: Theme.channel(agentId: detail.record?.config.executor ?? "", catalog: catalog),
                    reviewer: Theme.channel(agentId: detail.record?.config.reviewer ?? "", catalog: catalog),
                    selection: selectedRound, onSelect: onSelect, onSelectAll: onSelectAll
                )
                .frame(minWidth: 0, maxWidth: .infinity)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// "KIRO · EXEC", what it does now or how its turn ended, and "2m 41s · 14 linhas/s". The LED and the
/// border light in the channel color while the agent plays; the meter follows its lines per second.
private struct RunAgentCardView: View {
    let card: RunAgentCard
    let catalog: AgentCatalog?
    let agentName: (String) -> String

    private var channel: AgentChannel { AgentChannel.of(agentId: card.agentId, in: catalog) }

    var body: some View {
        HStack(spacing: 12) {
            VStack(spacing: 8) {
                LED(color: Theme.channel(channel), isOn: card.isPlaying)
                ChannelMeter(reading: MeterReading(rate: card.linesPerSecond, segments: 4), color: Theme.channel(channel), segments: 4)
            }
            VStack(alignment: .leading, spacing: 4) {
                SilkLabel("\(agentName(card.agentId)) · \(card.role.channelName)", color: Theme.channelText(channel))
                    .minimumScaleFactor(0.8)
                Text(headline)
                    .font(.system(size: 13))
                    .minimumScaleFactor(0.85)
                    .foregroundStyle(card.isPlaying ? Theme.textPrimary : Theme.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text(numbers)
                    .font(Theme.mono)
                    .foregroundStyle(Theme.textLabel)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 14)
        .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .themePanel(radius: Theme.Radius.tile, padding: nil, background: Theme.card, channel: card.isPlaying ? Theme.channel(channel) : nil)
        .help(card.lastAction ?? headline)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(agentName(card.agentId)), \(card.role.label): \(headline), \(numbers)")
    }

    private var headline: String {
        let executor = card.role == .executor
        switch card.state {
        case .waiting: return "Aguardando"
        case .playing: return card.lastAction ?? (executor ? "Começando a rodada" : "Começando a revisão")
        case .finished(let round): return executor ? "Terminou a rodada \(round)" : "Respondeu na rodada \(round)"
        case .approved(let round): return "Aprovou a rodada \(round)"
        case .rejected(let round): return "Reprovou a rodada \(round)"
        case .failed(let round): return "Falhou na rodada \(round)"
        case .cancelled(let round): return "Cancelado na rodada \(round)"
        }
    }

    private var numbers: String {
        guard card.state != .waiting else { return "—" }
        let time = card.elapsed.map(Self.duration) ?? "—"
        if card.isPlaying { return "\(time) · \(Int(card.linesPerSecond.rounded())) linhas/s" }
        return "\(time) · \(card.lineCount == 1 ? "1 linha" : "\(card.lineCount) linhas")"
    }

    /// "41s", "2m 41s", "1h 02m".
    static func duration(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds))
        if total < 60 { return "\(total)s" }
        if total < 3600 { return "\(total / 60)m \(String(format: "%02d", total % 60))s" }
        return "\(total / 3600)h \(String(format: "%02d", (total % 3600) / 60))m"
    }
}

/// "RODADAS" with `R1 R2 R3` and two segments per round. A played round is a button that filters the
/// detail; "Todas" goes back to the whole run.
private struct RoundsCard: View {
    let timeline: RoundTimeline
    let executor: Color
    let reviewer: Color
    let selection: Int?
    let onSelect: (Int) -> Void
    let onSelectAll: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                SilkLabel(selection.map { "Rodadas · R\($0)" } ?? "Rodadas")
                Spacer(minLength: 8)
                if selection != nil {
                    Button("Todas", action: onSelectAll)
                        .buttonStyle(.plain)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Theme.accentText)
                        .help("Mostrar todas as rodadas")
                }
            }
            // 26 pt segments as in the canvas (3 rounds); narrower ones when more rounds would be cut at
            // the edge, and scrolling only when even those do not fit.
            ViewThatFits(in: .horizontal) {
                rounds(segmentWidth: 26)
                rounds(segmentWidth: 16)
                rounds(segmentWidth: 10)
                ScrollView(.horizontal, showsIndicators: false) { rounds(segmentWidth: 10) }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .themePanel(radius: Theme.Radius.tile, padding: nil, background: Theme.card)
    }

    private func rounds(segmentWidth: CGFloat) -> some View {
        HStack(alignment: .bottom, spacing: 6) {
            ForEach(Array(timeline.rounds.enumerated()), id: \.element.id) { index, round in
                Button { onSelect(round.number) } label: { column(round, segmentWidth: segmentWidth) }
                    .buttonStyle(PressableStyle())
                    .cascadeItem(index)
                    .disabled(!round.isPlayed)
                    .help(selection == round.number ? "Mostrar todas as rodadas" : "Mostrar só a rodada \(round.number)")
                    .accessibilityLabel(accessibility(round))
                    .accessibilityAddTraits(selection == round.number ? .isSelected : [])
            }
        }
        .fixedSize()
        // A new run brings its rounds in `cascata`; the selection moves with `resposta`.
        .cascadeList(id: 0)
        .themeAnimation(.resposta, value: selection)
    }

    private func column(_ round: RoundTimeline.Round, segmentWidth: CGFloat) -> some View {
        let isSelected = selection == round.number
        return VStack(alignment: .leading, spacing: 4) {
            Text("R\(round.number)")
                .font(.system(size: 10, weight: isSelected ? .semibold : .regular, design: .monospaced))
                .foregroundStyle(round.isCurrent || isSelected ? Theme.accentText : round.isPlayed ? Theme.textLabel : Theme.ledOff)
            HStack(spacing: 3) {
                segment(round.executor, channel: executor, width: segmentWidth)
                segment(round.reviewer, channel: reviewer, width: segmentWidth)
            }
        }
        .padding(4)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(isSelected ? Theme.selection : .clear)
        )
        .contentShape(Rectangle())
    }

    private func segment(_ segment: RoundTimeline.Segment, channel: Color, width: CGFloat) -> some View {
        let fill: Color
        var glows = false
        switch segment {
        case .empty: fill = Theme.control
        case .channel(let glowing): fill = channel; glows = glowing
        case .approved: fill = Theme.success
        case .rejected, .failed: fill = Theme.danger
        case .stopped: fill = Theme.idle
        }
        return RoundedRectangle(cornerRadius: 3, style: .continuous)
            .fill(fill)
            .frame(width: width, height: 6)
            .shadow(color: glows ? fill.opacity(0.7) : .clear, radius: 4)
    }

    private func accessibility(_ round: RoundTimeline.Round) -> String {
        func text(_ segment: RoundTimeline.Segment) -> String {
            switch segment {
            case .empty: "não jogou"
            case .channel(let glows): glows ? "rodando" : "terminou"
            case .approved: "aprovou"
            case .rejected: "reprovou"
            case .failed: "falhou"
            case .stopped: "cancelado"
            }
        }
        return "Rodada \(round.number): executor \(text(round.executor)), revisor \(text(round.reviewer))"
    }
}
