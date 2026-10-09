import NotchestraCore
import SwiftUI

/// Top of the stage: the maestro (an amber LED until the mascot exists), its state and last line,
/// the progress with one pip per task and the wave, and the time.
struct MaestroStripView: View {
    let summary: MaestroSummary
    let maestro: String?
    let elapsed: TimeInterval

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(alignment: .center, spacing: 18) {
            // Placeholder for the mascot (Fase 3.4, passo 6).
            StageLED(color: moodColor, isOn: summary.mood != .paused, size: 10)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 10) {
                    StageLabel(maestro.map { "Maestro · \($0)" } ?? "Maestro", color: StageStyle.accentText(scheme))
                    StagePill(text: moodTitle, color: moodTextColor, dot: true)
                }
                Text(summary.line)
                    .font(.system(size: 13))
                    .foregroundStyle(StageStyle.secondary(scheme))
                    .lineLimit(2)
                    .help(summary.line)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 16) {
                    StageLabel("Progresso")
                    Spacer(minLength: 0)
                    Text("\(summary.done)/\(summary.total) · onda \(summary.wave + 1)")
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(StageStyle.primary(scheme))
                }
                HStack(spacing: 4) {
                    ForEach(Array(summary.pips.enumerated()), id: \.offset) { _, pip in
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .fill(color(pip))
                            .frame(width: 22, height: 4)
                    }
                }
            }
            .fixedSize()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(summary.done) de \(summary.total) tarefas, onda \(summary.wave + 1)")
            divider
            VStack(alignment: .trailing, spacing: 2) {
                StageLabel("Tempo")
                Text(StageStyle.clock(elapsed))
                    .font(.system(size: 17, weight: .semibold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(StageStyle.primary(scheme))
            }
            .fixedSize()
            .accessibilityElement(children: .combine)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(StageStyle.panel(scheme), in: shape)
        .overlay(shape.strokeBorder(StageStyle.accent.opacity(0.22), lineWidth: 1))
        .shadow(color: scheme == .dark ? .clear : .black.opacity(0.07), radius: 2, y: 1)
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 16, style: .continuous) }

    private var divider: some View {
        Rectangle().fill(StageStyle.hairline(scheme)).frame(width: 1).frame(maxHeight: 38)
    }

    private var moodTitle: String {
        switch summary.mood {
        case .planning: "Planejando"
        case .conducting: "Regendo"
        case .waitingForYou: "Espera você"
        case .paused: "Pausada"
        case .finalReview: "Revisão final"
        case .finished(let outcome): outcome.title
        }
    }

    private var moodColor: Color {
        switch summary.mood {
        case .finished(let outcome):
            switch outcome {
            case .approved, .completed: StageStyle.success
            case .failed, .notApproved: StageStyle.danger
            default: StageStyle.idle
            }
        default: StageStyle.accent
        }
    }

    private var moodTextColor: Color {
        switch summary.mood {
        case .finished(let outcome):
            switch outcome {
            case .approved, .completed: StageStyle.successText(scheme)
            case .failed, .notApproved: StageStyle.dangerText(scheme)
            default: StageStyle.tertiary(scheme)
            }
        case .paused: StageStyle.tertiary(scheme)
        default: StageStyle.accentText(scheme)
        }
    }

    private func color(_ pip: MaestroSummary.Pip) -> Color {
        switch pip {
        case .done: StageStyle.success
        case .active: StageStyle.accent
        case .decision: StageStyle.accent.opacity(0.55)
        case .queued, .waiting: StageStyle.track(scheme)
        }
    }
}
