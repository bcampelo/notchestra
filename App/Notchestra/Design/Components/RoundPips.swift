import NotchestraCore
import SwiftUI

/// Round pips of the MASTER for lists and tiles: 14×4 pt per round. Approved green, rejected red,
/// the round being played amber, the next ones on the track.
struct RoundPips: View {
    let pips: [RoundPip]
    var width: CGFloat = 14
    var height: CGFloat = 4

    var body: some View {
        HStack(spacing: 3) {
            ForEach(Array(pips.enumerated()), id: \.offset) { _, pip in
                RoundedRectangle(cornerRadius: height / 2, style: .continuous)
                    .fill(Self.color(pip))
                    .frame(width: width, height: height)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(pips.isEmpty ? "" : "Rodadas: " + pips.map(Self.title).joined(separator: ", "))
    }

    static func color(_ pip: RoundPip) -> Color {
        switch pip {
        case .approved: Theme.success
        case .rejected: Theme.danger
        case .current: Theme.accent
        case .stopped: Theme.idle
        case .upcoming: Theme.track
        }
    }

    static func title(_ pip: RoundPip) -> String {
        switch pip {
        case .approved: "aprovada"
        case .rejected: "reprovada"
        case .current: "rodando"
        case .stopped: "parada"
        case .upcoming: "por vir"
        }
    }
}

/// Round pips of the timeline: two 26×6 pt segments per round, executor and reviewer, under `R1`.
/// A segment is nil before its agent plays; the one playing now glows.
struct RoundTimelinePips: View {
    struct Round: Identifiable {
        let number: Int
        let executor: Color?
        let reviewer: Color?
        var isCurrent = false
        var id: Int { number }
    }

    let rounds: [Round]

    var body: some View {
        HStack(alignment: .bottom, spacing: 10) {
            ForEach(rounds) { round in
                VStack(alignment: .leading, spacing: 4) {
                    Text("R\(round.number)")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(round.isCurrent ? Theme.accentText : Theme.textLabel)
                    HStack(spacing: 3) {
                        segment(round.executor, glows: round.isCurrent && round.reviewer == nil)
                        segment(round.reviewer, glows: round.isCurrent && round.reviewer != nil)
                    }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(rounds.count) rodadas")
    }

    private func segment(_ color: Color?, glows: Bool) -> some View {
        RoundedRectangle(cornerRadius: 3, style: .continuous)
            .fill(color ?? Theme.control)
            .frame(width: 26, height: 6)
            .shadow(color: glows ? (color ?? .clear).opacity(0.7) : .clear, radius: 4)
    }
}
