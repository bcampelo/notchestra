import NotchestraCore
import SwiftUI

/// One column per round with the executor and reviewer states. Clicking a round filters the detail.
struct RoundTimelineView: View {
    let rounds: [RoundProgress]
    let maxRounds: Int
    let executor: String
    let reviewer: String
    let selection: Int?
    let onSelect: (Int) -> Void
    let onSelectAll: () -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                Button(action: onSelectAll) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Todas")
                            .font(.subheadline.weight(.semibold))
                        Text(rounds.count == 1 ? "1 rodada" : "\(rounds.count) rodadas")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text("de \(maxRounds)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(minWidth: 72, alignment: .leading)
                    .roundCard(isSelected: selection == nil)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Todas as rodadas")
                .accessibilityAddTraits(selection == nil ? .isSelected : [])

                ForEach(rounds) { round in
                    Button { onSelect(round.round) } label: {
                        RoundColumn(round: round, executor: executor, reviewer: reviewer)
                            .roundCard(isSelected: selection == round.round)
                    }
                    .buttonStyle(.plain)
                    .help(selection == round.round ? "Mostrar todas as rodadas" : "Mostrar só a rodada \(round.round)")
                    .accessibilityAddTraits(selection == round.round ? .isSelected : [])
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 28)
        }
    }
}

private struct RoundColumn: View {
    let round: RoundProgress
    let executor: String
    let reviewer: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Rodada \(round.round)")
                .font(.subheadline.weight(.semibold))
            StepRow(name: executor, role: .executor, step: round.executor)
            StepRow(name: reviewer, role: .reviewer, step: round.reviewer)
        }
        .frame(minWidth: 150, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

private struct StepRow: View {
    let name: String
    let role: AgentRole
    let step: RoundProgress.Step

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: step.symbol)
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(step.color)
                .frame(width: 16)
            Text(name)
                .font(.caption)
                .lineLimit(1)
            Text(step.title)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(role.label) \(name): \(step.title)")
    }
}

private extension View {
    func roundCard(isSelected: Bool) -> some View {
        padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(maxHeight: .infinity, alignment: .topLeading)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isSelected ? Color.accentColor.opacity(0.12) : Color.primary.opacity(0.04))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(isSelected ? Color.accentColor.opacity(0.7) : Color.primary.opacity(0.08), lineWidth: isSelected ? 1.5 : 0.5)
            )
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

extension RoundProgress.Step {
    var symbol: String {
        switch self {
        case .pending: "circle.dashed"
        case .running: "circle.dotted.circle.fill"
        case .succeeded: "checkmark.circle.fill"
        case .failed: "exclamationmark.circle.fill"
        case .approved: "checkmark.seal.fill"
        case .rejected: "xmark.seal.fill"
        case .cancelled: "stop.circle.fill"
        }
    }

    var color: Color {
        switch self {
        case .pending, .cancelled: StatusColor.neutral
        case .running: StatusColor.running
        case .succeeded, .approved: StatusColor.success
        case .failed, .rejected: StatusColor.failure
        }
    }

    var title: String {
        switch self {
        case .pending: "aguardando"
        case .running: "rodando"
        case .succeeded: "ok"
        case .failed: "falhou"
        case .approved: "aprovou"
        case .rejected: "reprovou"
        case .cancelled: "cancelado"
        }
    }
}
