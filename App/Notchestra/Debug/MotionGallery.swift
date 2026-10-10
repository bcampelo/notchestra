#if DEBUG
import NotchestraCore
import SwiftUI

/// Debug only: the motions of the MASTER as still frames, for the step 7 snapshot (`48-movimento`).
/// A snapshot cannot show motion, so each one is drawn at its key frames with the same numbers the
/// app animates with (`Motion`, `SlideDirection`, `MeterBallistics`).
struct MotionGallery: View {
    static let size = CGSize(width: 1280, height: 760)

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                SilkLabel("Notchestra · movimento")
                Text("Quadros-chave das animações")
                    .font(Theme.titleFont)
                    .tracking(Theme.titleTracking)
                    .foregroundStyle(Theme.textPrimary)
            }
            HStack(alignment: .top, spacing: Theme.Spacing.panelGap) {
                VStack(spacing: Theme.Spacing.panelGap) {
                    hover
                    entrance
                }
                .frame(width: 560)
                VStack(spacing: Theme.Spacing.panelGap) {
                    cascade
                    meter
                    swap
                }
            }
            Text("Springs: entrada 0.35 · 0.80, resposta 0.25 · 1.00, troca 0.30 · 0.90, cascata 30 ms (até \(Motion.cascadeLimit) itens). Reduzir movimento: fade de 150 ms, sem escala, sem deslize e medidores parados.")
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.textTertiary)
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.window)
    }

    // MARK: Hover and press

    private var hover: some View {
        section("Hover · pressionar · seleção (resposta)") {
            HStack(alignment: .top, spacing: 14) {
                frame("Parado") { card(scale: 1, lit: false) }
                frame("Hover · 1.02 + borda") { card(scale: Motion.hoverScale, lit: true) }
                frame("Pressionado · \(String(format: "%.2f", Motion.pressScale))") { card(scale: Motion.pressScale, lit: true) }
            }
        }
    }

    private func card(scale: Double, lit: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                LED(color: Theme.channel(.kiro))
                Text("Corrigir o loop").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.textPrimary)
            }
            RoundPips(pips: [.rejected, .current, .upcoming])
        }
        .padding(12)
        .frame(width: 160, alignment: .leading)
        .themePanel(radius: Theme.Radius.card, padding: nil, background: Theme.card)
        .overlay(shape.strokeBorder(Theme.accent.opacity(lit ? 0.45 : 0), lineWidth: 1))
        .scaleEffect(scale)
    }

    // MARK: Entrance

    private var entrance: some View {
        section("Painéis, folhas e ilha crescendo de onde vieram (entrada)") {
            HStack(alignment: .top, spacing: 14) {
                ForEach([0.0, 0.5, 1.0], id: \.self) { progress in
                    frame(progress == 0 ? "Início · \(String(format: "%.2f", Motion.entranceScale))" : progress == 1 ? "Fim" : "Meio") {
                        ZStack(alignment: .top) {
                            Capsule().fill(Color.black).frame(width: 70, height: 14)
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(Color.black)
                                .frame(width: 150, height: 74)
                                .overlay(Text("Ilha").font(.system(size: 11)).foregroundStyle(.white.opacity(0.7)))
                                .scaleEffect(Motion.entranceScale + (1 - Motion.entranceScale) * progress, anchor: .top)
                                .opacity(progress == 0 ? 0 : progress == 1 ? 1 : 0.7)
                        }
                        .frame(width: 160, height: 80, alignment: .top)
                    }
                }
            }
        }
    }

    // MARK: Cascade

    private var cascade: some View {
        section("Listas, rodadas e critérios (cascata · 30 ms)") {
            HStack(alignment: .top, spacing: 18) {
                ForEach([0.0, 0.06, 0.2], id: \.self) { time in
                    frame(String(format: "t = %.0f ms", time * 1000)) {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(0..<5, id: \.self) { index in
                                let shown = time >= Motion.cascadeDelay(index: index, reduceMotion: false) + 0.03
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .fill(Theme.panel)
                                    .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(Theme.hairline))
                                    .frame(width: 170, height: 14)
                                    .opacity(shown ? 1 : 0.15)
                                    .offset(y: shown ? 0 : Motion.cascadeRise)
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: Meter

    private var meter: some View {
        section("Medidor como VU · sobe em 80 ms, desce em 600 ms") {
            let start = Date(timeIntervalSinceReferenceDate: 0)
            let samples = Self.vuSamples(start: start)
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(Array(samples.enumerated()), id: \.offset) { _, level in
                    VStack(spacing: 2) {
                        ForEach((0..<5).reversed(), id: \.self) { index in
                            RoundedRectangle(cornerRadius: 1.5)
                                .fill(fill(MeterReading(level: level).segment(index, of: 5)))
                                .frame(width: 8, height: 7)
                        }
                    }
                }
            }
            Text("Cada coluna é o medidor a cada 40 ms: 12 linhas/s chegam e o agente fica quieto em 160 ms.")
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.textTertiary)
        }
    }

    /// The meter every 40 ms: up to 0.8 at 0, back to 0 at 160 ms.
    static func vuSamples(start: Date) -> [Double] {
        var ballistics = MeterBallistics(level: 0, at: start)
        ballistics.retarget(to: 0.8, at: start, reduceMotion: false)
        var samples: [Double] = []
        var dropped = false
        for step in 0..<22 {
            let now = start.addingTimeInterval(Double(step) * 0.04)
            if !dropped, step * 40 >= 160 {
                ballistics.retarget(to: 0, at: now, reduceMotion: false)
                dropped = true
            }
            samples.append(ballistics.level(at: now))
        }
        return samples
    }

    private func fill(_ segment: MeterReading.Segment) -> Color {
        switch segment {
        case .lit: Theme.channel(.claude)
        case .partial: Theme.channel(.claude).opacity(0.4)
        case .off: Theme.track
        }
    }

    // MARK: Swap

    private var swap: some View {
        section("Trocar de execução (troca · desliza na direção)") {
            HStack(spacing: 18) {
                swapFrame("↓ próxima na lista", offset: CGSize(width: 0, height: SlideDirection.forward.entryOffset(reduceMotion: false)))
                swapFrame("↑ anterior", offset: CGSize(width: 0, height: SlideDirection.backward.entryOffset(reduceMotion: false)))
                swapFrame("→ palco para tarefa", offset: CGSize(width: SlideDirection.forward.entryOffset(reduceMotion: false), height: 0))
            }
        }
    }

    private func swapFrame(_ title: String, offset: CGSize) -> some View {
        frame(title) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.panel).opacity(0.35)
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Theme.card)
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Theme.accent.opacity(0.4)))
                    .offset(offset)
                    .opacity(0.8)
            }
            .frame(width: 140, height: 56)
            .clipped()
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Theme.hairline))
        }
    }

    // MARK: Helpers

    private func frame<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            content()
            Text(title).font(Theme.mono).foregroundStyle(Theme.textTertiary)
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            SilkLabel(title)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .themePanel()
    }
}
#endif
