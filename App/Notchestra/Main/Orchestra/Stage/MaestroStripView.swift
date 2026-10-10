import NotchestraCore
import SwiftUI

/// Top of the stage: the maestro mascot, its state and last line, the progress with one pip per task
/// and the wave, and the time. The baton beats with the lines the stage receives.
struct MaestroStripView: View {
    let summary: MaestroSummary
    let maestro: String?
    let elapsed: TimeInterval
    let pose: MascotPose
    /// Lines received by the stage so far (`OrchestraStage.lineCount`).
    var lineCount = 0
    /// Off while the orchestra on top of the stage shows the maestro.
    var showsMascot = true

    @Environment(\.colorScheme) private var scheme
    @State private var baton = BatonMotion()

    var body: some View {
        HStack(alignment: .center, spacing: 18) {
            if showsMascot { MascotView(pose: pose, baton: baton, width: 52) }
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 10) {
                    SilkLabel(maestro.map { "\(Mascot.name) · \($0)" } ?? Mascot.name, color: Theme.accentText)
                    StatePill(text: moodTitle, color: moodTextColor, glows: summary.mood != .paused)
                }
                Text(summary.line)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(2)
                    .help(summary.line)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 16) {
                    SilkLabel("Progresso")
                    Spacer(minLength: 0)
                    Text("\(summary.done)/\(summary.total) · onda \(summary.wave + 1)")
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(Theme.textPrimary)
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
                SilkLabel("Tempo")
                Text(StageClock.text(elapsed))
                    .font(.system(size: 17, weight: .semibold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(Theme.textPrimary)
            }
            .fixedSize()
            .accessibilityElement(children: .combine)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Theme.card, in: shape)
        .overlay {
            // Inner highlight of 1 pt on dark panels (MASTER).
            if scheme == .dark {
                shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.04), .clear], startPoint: .top, endPoint: .center), lineWidth: 1)
            }
        }
        .overlay(shape.strokeBorder(Theme.accent.opacity(0.22), lineWidth: 1))
        .themeShadow()
        .onAppear { baton = BatonMotion(lineCount: lineCount) }
        .onChange(of: lineCount) { _, count in baton.update(lineCount: count, at: Date()) }
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 16, style: .continuous) }

    private var divider: some View {
        Rectangle().fill(Theme.hairline).frame(width: 1).frame(maxHeight: 38)
    }

    private var moodTitle: String {
        switch summary.mood {
        case .planning: "Planejando"
        case .conducting: "Regendo"
        case .waitingForYou: "Espera você"
        case .paused: "Pausada"
        case .finalReview: "Revisão final"
        case .testing: "Testando"
        case .finished(let outcome): outcome.title
        }
    }

    private var moodTextColor: Color {
        switch summary.mood {
        case .finished(let outcome):
            switch outcome {
            case .approved, .completed: Theme.successText
            case .failed, .notApproved: Theme.dangerText
            default: Theme.textTertiary
            }
        case .paused: Theme.textTertiary
        default: Theme.accentText
        }
    }

    private func color(_ pip: MaestroSummary.Pip) -> Color {
        switch pip {
        case .done: Theme.success
        case .active: Theme.accent
        case .decision: Theme.accent.opacity(0.55)
        case .queued, .waiting: Theme.track
        }
    }
}
