#if DEBUG
import NotchestraCore
import SwiftUI

/// Debug only: the mascot in its five poses and the island in the six states of `Notch.dc.html`, for
/// `scripts/snapshots.sh docs/screens/fase-3-4 "" fase-3-4`. Each island page shows it on the notch
/// (black, as on the hardware) and floating (Macs without a notch, in the theme).
@MainActor
enum IslandGallery {
    static let mascotSize = CGSize(width: 1180, height: 640)
    static let islandSize = CGSize(width: 1300, height: 560)

    enum State: CaseIterable {
        case compact, expanded, asking, askingTask, approved, rejected, limits, orchestra

        var title: String {
            switch self {
            case .compact: "1 · Compacta · trabalhando"
            case .expanded: "2 · Expandida · passar o mouse"
            case .asking: "3 · Pedindo autorização · plano"
            case .askingTask: "3 · Pedindo autorização · tarefa"
            case .approved: "4 · Aprovado"
            case .rejected: "5 · Sem aprovação"
            case .limits: "6 · Parado · limites"
            case .orchestra: "Orquestra · passar o mouse"
            }
        }

        var caption: String {
            switch self {
            case .compact: "Sempre visível. Mascote e LED do canal à esquerda, medidor e rodada à direita."
            case .expanded: "Clique abre a janela."
            case .asking, .askingTask: "Contorno âmbar. Fica até você decidir."
            case .approved: "Contorno verde. Some em 5 s."
            case .rejected: "Contorno vermelho. Fica até você decidir."
            case .limits: "Ponteiro no notch sem execução."
            case .orchestra: "A última ação de cada agente ativo."
            }
        }

        var mode: IslandMode {
            switch self {
            case .compact: .compact
            case .expanded: .expanded
            case .asking, .askingTask: .orchestraApproval
            case .approved, .rejected: .result
            case .limits: .limits
            case .orchestra: .orchestraExpanded
            }
        }
    }

    // MARK: Models

    static func viewModel(_ state: State, now: Date = Date()) -> RunViewModel {
        let vm = RunViewModel()
        vm.setCatalog(DemoOrchestra.catalog)
        let start = now.addingTimeInterval(-363)
        let config = ReviewLoopConfig(executor: "kiro", reviewer: "claude", maxRounds: 3,
                                      workingDirectory: "\(DemoFixtures.home)/site-pessoal",
                                      task: "Validar e-mail e senha no cadastro")
        func play(_ events: [RunEvent]) {
            vm.begin(at: start)
            for (index, event) in events.enumerated() { vm.apply(event, at: start.addingTimeInterval(Double(index))) }
            vm.setRecord(RunRecord(runId: "demo-ilha", workflow: "review-loop", config: config, startedAt: start))
        }
        let rejected = Verdict(approved: false, summary: "1 issue alta em parser.ts", issues: [])
        let round1: [RunEvent] = [
            .runStarted(runId: "demo-ilha", workflow: "review-loop"),
            .roundStarted(round: 1, maxRounds: 3),
            .agentStarted(agentId: "kiro", role: .executor),
            .agentFinished(agentId: "kiro", exitCode: 0, duration: .seconds(60)),
            .agentStarted(agentId: "claude", role: .reviewer),
            .verdict(round: 1, Verdict(approved: false, summary: "Falta limitar o tamanho da senha.", issues: [])),
            .agentFinished(agentId: "claude", exitCode: 0, duration: .seconds(30)),
            .roundStarted(round: 2, maxRounds: 3),
            .agentStarted(agentId: "kiro", role: .executor),
        ]
        switch state {
        case .compact:
            play(round1)
            // A busy executor: the meter is up when the snapshot is taken.
            for index in 0..<22 {
                vm.apply(.agentOutput(agentId: "kiro", line: "✎ Edit src/signup/validate.ts \(index)"), at: now.addingTimeInterval(-0.4))
            }
        case .expanded:
            play(round1 + [
                .agentFinished(agentId: "kiro", exitCode: 0, duration: .seconds(60)),
                .agentStarted(agentId: "claude", role: .reviewer),
            ])
            for index in 0..<14 {
                vm.apply(.agentOutput(agentId: "claude", line: index < 13 ? "$ npm test" : "✓ 31 testes passaram · conferindo o limite da senha…"),
                         at: now.addingTimeInterval(-0.4))
            }
        case .approved:
            play(round1 + [
                .agentFinished(agentId: "kiro", exitCode: 0, duration: .seconds(60)),
                .agentStarted(agentId: "claude", role: .reviewer),
                .verdict(round: 2, Verdict(approved: true, summary: "Todos os critérios atendidos.", issues: [])),
            ])
            vm.apply(.runFinished(.approved), at: now)
        case .rejected:
            play(round1 + [
                .agentFinished(agentId: "kiro", exitCode: 0, duration: .seconds(60)),
                .agentStarted(agentId: "claude", role: .reviewer),
                .verdict(round: 2, rejected),
                .roundStarted(round: 3, maxRounds: 3),
                .agentStarted(agentId: "kiro", role: .executor),
                .agentStarted(agentId: "claude", role: .reviewer),
                .verdict(round: 3, rejected),
            ])
            vm.apply(.runFinished(.maxRoundsReached), at: now)
        case .asking:
            vm.setOrchestra(DemoOrchestra.awaitingApproval(now: now))
        case .askingTask:
            vm.setOrchestra(DemoOrchestra.failed(now: now))
        case .orchestra:
            let (orchestra, stage) = DemoStage.make(.running, now: now)
            vm.setOrchestra(orchestra)
            vm.setOrchestraStage(stage)
        case .limits:
            break
        }
        return vm
    }
}

// MARK: Mascot

/// The five poses of the MASTER table, at the sizes the app uses (compact island, island, empty state).
struct MascotGallery: View {
    private let rows: [(MascotPose, String, String, String)] = [
        (.conducting, "Executor trabalha", "Olhos de lado · batuta para cima", "Âmbar · a batuta bate no ritmo da saída"),
        (.listening, "Revisor avalia · parado", "Traços horizontais · batuta abaixada", "Âmbar · parada"),
        (.asking, "Autorização", "Círculos grandes · batuta erguida", "Âmbar com contorno"),
        (.bravo, "Aprovado", "Arcos ^ ^ · batuta bem alta", "Verde"),
        (.offKey, "Reprovado ou falha", "Traços caídos · batuta caída", "Vermelho"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 8) {
                SilkLabel("Mascote", color: Theme.accentText)
                Text("\(Mascot.name) · cinco estados")
                    .font(Theme.titleFont)
                    .tracking(Theme.titleTracking)
                    .foregroundStyle(Theme.textPrimary)
                Text("Desenhado com Shape do SwiftUI, sem imagem. O nome fica numa constante só (Mascot.name).")
                    .font(Theme.bodyFont)
                    .foregroundStyle(Theme.textTertiary)
            }
            HStack(alignment: .top, spacing: 14) {
                ForEach(rows, id: \.0) { pose, when, shape, tone in
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(alignment: .bottom, spacing: 16) {
                            MascotView(pose: pose, width: 96)
                            VStack(spacing: 10) {
                                MascotView(pose: pose, width: 46)
                                MascotView(pose: pose, width: 26, showsBowTie: false)
                                    .padding(6)
                                    .background(Color.black, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                    .environment(\.colorScheme, .dark)
                            }
                        }
                        StatePill(text: pose.title, color: color(pose), glows: pose != .listening)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(when).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.textPrimary)
                            Text(shape).font(.system(size: 12)).foregroundStyle(Theme.textSecondary)
                            Text(tone).font(.system(size: 12)).foregroundStyle(Theme.textTertiary)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .themePanel()
                }
            }
            Spacer(minLength: 0)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.window)
    }

    private func color(_ pose: MascotPose) -> Color {
        switch pose {
        case .bravo: Theme.successText
        case .offKey: Theme.dangerText
        default: Theme.accentText
        }
    }
}

// MARK: Island

/// One state of the island: on a desktop with a notch, and floating.
struct IslandGalleryPage: View {
    let state: IslandGallery.State
    let viewModel: RunViewModel
    var usage: UsageModel?

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 8) {
                SilkLabel("Ilha no notch", color: Theme.accentText)
                HStack(alignment: .firstTextBaseline) {
                    Text(state.title)
                        .font(Theme.titleFont)
                        .tracking(Theme.titleTracking)
                        .foregroundStyle(Theme.textPrimary)
                    Spacer()
                    Text(state.caption)
                        .font(Theme.bodyFont)
                        .foregroundStyle(Theme.textTertiary)
                }
            }
            HStack(alignment: .top, spacing: 24) {
                VStack(alignment: .leading, spacing: 10) {
                    SilkLabel("Com notch")
                    desktop { notched }
                }
                VStack(alignment: .leading, spacing: 10) {
                    SilkLabel("Sem notch · flutuante")
                    floating
                }
            }
            Spacer(minLength: 0)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.window)
    }

    private func presentation(hasNotch: Bool) -> IslandPresentation {
        let presentation = IslandPresentation()
        presentation.mode = state.mode
        presentation.hasNotch = hasNotch
        return presentation
    }

    /// A screen of the canvas: a blue grey desktop and the menu bar.
    private func desktop(@ViewBuilder _ island: () -> some View) -> some View {
        ZStack(alignment: .top) {
            Color(hex: 0x232838)
            HStack {
                HStack(spacing: 14) { dot(34); dot(34) }
                Spacer()
                HStack(spacing: 14) { dot(20); dot(34) }
            }
            .padding(.horizontal, 16)
            .frame(height: 30)
            .background(Color(hex: 0x0A0A0E, opacity: 0.35))
            island()
        }
        .frame(width: 640, height: 380)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.white.opacity(0.06)))
    }

    private func dot(_ width: CGFloat) -> some View {
        Capsule().fill(Color.white.opacity(0.18)).frame(width: width, height: 6)
    }

    /// Black like the hardware notch: the compact layout around a 190 pt notch, or the expanded
    /// content under it, with the 15 pt inset of DynamicNotchKit.
    @ViewBuilder
    private var notched: some View {
        if state.mode == .compact {
            HStack(spacing: 0) {
                IslandCompactLeadingView(viewModel: viewModel, mode: .compact)
                Spacer().frame(width: 190)
                IslandCompactTrailingView(viewModel: viewModel, mode: .compact)
            }
            .padding(.horizontal, 14)
            .frame(height: 32)
            .background(Color.black)
            .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: 14, bottomTrailingRadius: 14, style: .continuous))
            .environment(\.colorScheme, .dark)
        } else {
            VStack(spacing: 0) {
                Color.clear.frame(height: 32)
                IslandExpandedView(viewModel: viewModel, presentation: presentation(hasNotch: true), usage: usage)
            }
            .fixedSize()
            .padding(.horizontal, IslandOutline.inset)
            .padding(.bottom, IslandOutline.inset)
            .background(Color.black)
            .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: 20, bottomTrailingRadius: 20, style: .continuous))
            .scaleEffect(scale, anchor: .top)
        }
    }

    /// The widest states are scaled down to fit the desktop of the page.
    private var scale: CGFloat { 0.95 }

    private var floating: some View {
        IslandExpandedView(viewModel: viewModel, presentation: presentation(hasNotch: false), usage: usage)
            .fixedSize()
            .padding(IslandOutline.inset)
            .background(Theme.panel, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .themeShadow()
            .padding(.top, 4)
    }
}
#endif
