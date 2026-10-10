#if DEBUG
import NotchestraCore
import SwiftUI

/// Debug only: the musicians of the stage in every pose and with every instrument, for the step 12
/// snapshot (`03-musicos`). Still frames: a snapshot cannot show the instrument beating.
struct MusicianGallery: View {
    static let size = CGSize(width: 1280, height: 560)

    @State private var hovered: String?

    private let channels: [(String, AgentChannel)] = [
        ("Kiro · Sonnet", .kiro), ("Claude · Opus", .claude), ("Gemini · Pro", .gemini), ("Codex", .codex),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                SilkLabel("Notchestra · palco")
                Text("Músicos")
                    .font(Theme.titleFont)
                    .tracking(Theme.titleTracking)
                    .foregroundStyle(Theme.textPrimary)
            }
            panel("Estados") {
                ForEach(Array(Musician.Pose.allCases.enumerated()), id: \.offset) { index, pose in
                    cell(musician(pose: pose, instrument: .of(seat: index), id: "p\(index)"), channel: channels[index % 4], caption: pose.title)
                }
            }
            panel("Instrumentos · um por lugar") {
                ForEach(Array(Instrument.allCases.enumerated()), id: \.offset) { index, instrument in
                    cell(musician(pose: .playing, instrument: instrument, id: "i\(index)"), channel: channels[index % 4], caption: "Lugar \(index + 1)\n\(instrument.title)")
                }
            }
            Text("Tocando: o instrumento bate a cada linha do agente (no máximo uma batida a cada 0,18 s) e para 1,2 s depois da última. Reverência dura 2 s depois do merge, enquanto o tile fica verde. Reduzir movimento: tudo parado, o estado fica no LED e na pose.")
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.window)
    }

    private func panel<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SilkLabel(title)
            HStack(alignment: .top, spacing: 20) { content() }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .themePanel()
    }

    private func cell(_ musician: Musician, channel: (String, AgentChannel), caption: String) -> some View {
        VStack(spacing: 8) {
            MusicianView(
                musician: musician, name: channel.0, channel: Theme.channel(channel.1), channelText: Theme.channelText(channel.1),
                terminal: { _ in nil }, hovered: $hovered
            )
            Text(caption)
                .font(Theme.mono)
                .foregroundStyle(Theme.textTertiary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(width: 124)
    }

    private func musician(pose: Musician.Pose, instrument: Instrument, id: String) -> Musician {
        let parts = pose == .idle ? [] : [Musician.Part(
            taskId: "t3", label: "T3 · UI", title: "Telas", pose: pose, lastAction: nil, hasRun: false
        )]
        return Musician(
            agentId: id, seat: 0, instrument: instrument, position: .init(x: 0.5, y: 0.5), pose: pose,
            parts: parts, rate: 0, lineCount: 0
        )
    }
}
#endif
