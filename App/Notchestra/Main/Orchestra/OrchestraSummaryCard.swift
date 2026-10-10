import AppKit
import NotchestraCore
import SwiftUI

/// The card at the end of an orchestra (`OrchestraSummary`): tasks, time, estimated and real cost,
/// problems the reviewers caught, the tests and what only the priciest model would have cost.
/// \"Copiar imagem\" copies the card (without the buttons) as a PNG; \"Abrir PR\" pushes the
/// integration branch and opens the pull request with gh, only on the click.
struct OrchestraSummaryCard: View {
    let state: OrchestraState
    let summary: OrchestraSummary
    let catalog: AgentCatalog?
    let agentName: (String) -> String
    /// Nil hides the pull request row (an orchestra with nothing merged).
    var pullRequest: OrchestraModel.PullRequestStatus?
    var showsPullRequest = true
    var onOpenPullRequest: () -> Void = {}
    var onCheckPullRequest: () -> Void = {}
    /// The image copied to the pasteboard: no buttons, the Notchestra mark at the bottom.
    var isSharing = false

    @Environment(\.colorScheme) private var scheme
    @State private var copied = false

    static let shareWidth: CGFloat = 680

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            header
            stats
            if let priciest = summary.priciest, priciest.isMeaningful {
                PriciestBars(priciest: priciest)
            }
            details
            if isSharing {
                shareMark
            } else {
                Rectangle().fill(Theme.hairline).frame(height: 1)
                actions
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .themePanel(radius: Theme.Radius.panel, padding: nil, background: Theme.card, channel: tint)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Resumo da orquestra")
    }

    // MARK: Parts

    private var header: some View {
        HStack(alignment: .center, spacing: 14) {
            MascotView(pose: MascotPose.of(orchestra: state), width: 46)
            VStack(alignment: .leading, spacing: 4) {
                SilkLabel("Resumo da orquestra")
                Text(PullRequestBody.title(request: summary.request))
                    .font(Theme.sectionFont)
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            if let outcome = summary.outcome {
                StatePill(text: outcome.title, color: outcome.color)
            }
        }
    }

    private var stats: some View {
        HStack(alignment: .top, spacing: 0) {
            StatBlock(label: "Tarefas", value: "\(summary.merged)/\(summary.total)", caption: tasksCaption)
            divider
            StatBlock(label: "Tempo", value: PullRequestBody.duration(summary.durationSeconds), caption: "do pedido ao fim")
            divider
            StatBlock(
                label: "Custo real", value: realValue, caption: "\(CostFormat.estimate(summary.estimatedUSD, .portuguese)) estimado",
                dimmed: !summary.real.isMeasured
            )
            divider
            StatBlock(
                label: "Problemas pegos", value: "\(summary.caughtTotal)", caption: caughtCaption,
                valueColor: summary.caughtTotal > 0 ? Theme.accentText : Theme.textPrimary
            )
        }
        .padding(.vertical, 12)
        .background(Theme.inset.opacity(scheme == .dark ? 0.6 : 1), in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
    }

    private var divider: some View {
        Rectangle().fill(Theme.hairline).frame(width: 1).padding(.vertical, 2)
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .center, spacing: 9) {
                SilkLabel("Testes")
                LED(color: testsColor, isOn: testsLit, size: 7)
                Text(summary.tests?.text ?? "Não rodaram nesta orquestra.")
                    .font(Theme.monoBody)
                    .foregroundStyle(summary.tests?.status == .failed ? Theme.dangerText : Theme.textSecondary)
                    .lineLimit(2)
                    .textSelection(.enabled)
            }
            HStack(alignment: .center, spacing: 9) {
                SilkLabel("Agentes")
                ForEach(summary.agents, id: \.self) { id in
                    HStack(spacing: 6) {
                        LED(color: Theme.channel(agentId: id, catalog: catalog), size: 7)
                        Text(agentName(id))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Theme.channelText(agentId: id, catalog: catalog))
                    }
                    .fixedSize()
                }
            }
        }
    }

    private var shareMark: some View {
        HStack(spacing: 8) {
            Text("Notchestra")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(Theme.textSecondary)
            Text("· agentes de IA tocando juntos no seu Mac")
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.textLabel)
            Spacer()
            if let branch = state.integrationBranch {
                Text(branch).font(Theme.mono).foregroundStyle(Theme.textLabel)
            }
        }
        .padding(.top, 2)
    }

    // MARK: Actions

    private var actions: some View {
        HStack(alignment: .center, spacing: 12) {
            if showsPullRequest {
                PullRequestStatusLine(status: pullRequest, branch: state.integrationBranch, base: state.baseBranch, onCheck: onCheckPullRequest)
            }
            Spacer(minLength: 8)
            Button {
                copyImage()
            } label: {
                Label(copied ? "Copiada" : "Copiar imagem", systemImage: copied ? "checkmark" : "photo.on.rectangle")
            }
            .buttonStyle(.theme(.secondary))
            .help("Copia o resumo como imagem para colar onde quiser")
            .accessibilityLabel(copied ? "Imagem copiada" : "Copiar imagem do resumo")
            if showsPullRequest {
                pullRequestButton
            }
        }
    }

    @ViewBuilder
    private var pullRequestButton: some View {
        if case .opened(let info) = pullRequest, let url = URL(string: info.url) {
            Button {
                NSWorkspace.shared.open(url)
            } label: {
                Label("Ver PR", systemImage: "arrow.up.right.square")
            }
            .buttonStyle(.theme(.primary))
            .help(info.url)
        } else {
            Button {
                onOpenPullRequest()
            } label: {
                Label("Abrir PR", systemImage: "arrow.triangle.pull")
            }
            .buttonStyle(.theme(.primary))
            .disabled(!canOpen)
            .help(canOpen ? "Envia o branch de integração e abre o PR no GitHub" : "Veja ao lado o que falta para abrir o PR")
        }
    }

    private var canOpen: Bool {
        switch pullRequest {
        case .ready?, .failed?: true
        default: false
        }
    }

    private func copyImage() {
        let card = OrchestraSummaryCard(
            state: state, summary: summary, catalog: catalog, agentName: agentName, isSharing: true
        )
        .frame(width: Self.shareWidth)
        .padding(20)
        .background(Theme.window)
        .environment(\.colorScheme, scheme)
        let renderer = ImageRenderer(content: card)
        renderer.scale = 2
        guard let image = renderer.nsImage else { return }
        NSPasteboard.general.clearContents()
        guard NSPasteboard.general.writeObjects([image]) else { return }
        copied = true
        Task {
            try? await Task.sleep(for: .seconds(2))
            copied = false
        }
    }

    // MARK: Text

    private var tasksCaption: String {
        var parts = ["mescladas"]
        if summary.skipped > 0 { parts.append("\(summary.skipped) \(summary.skipped == 1 ? "pulada" : "puladas")") }
        if summary.waves > 0 { parts.append("\(summary.waves) \(summary.waves == 1 ? "onda" : "ondas")") }
        return parts.joined(separator: " · ")
    }

    private var caughtCaption: String {
        if summary.caughtTotal == 0 { return "nenhum" }
        var parts: [String] = []
        if summary.caughtByReviewers > 0 { parts.append("\(summary.caughtByReviewers) nas tarefas") }
        if summary.caughtByFinalReview > 0 { parts.append("\(summary.caughtByFinalReview) na revisão final") }
        return parts.joined(separator: " · ")
    }

    private var realValue: String {
        guard summary.real.isMeasured else { return "não medido" }
        let value = summary.real.costUSD.map { CostFormat.usd($0, .portuguese) } ?? "sem preço"
        return value + (summary.real.isPartial ? "+" : "")
    }

    private var testsLit: Bool {
        switch summary.tests?.status {
        case .passed?, .failed?, .couldNotRun?: true
        default: false
        }
    }

    private var testsColor: Color {
        switch summary.tests?.status {
        case .passed?: Theme.success
        case .failed?, .couldNotRun?: Theme.danger
        default: Theme.idle
        }
    }

    private var tint: Color? {
        switch summary.outcome {
        case .approved?, .completed?: Theme.success
        case .notApproved?, .failed?: Theme.danger
        default: nil
        }
    }
}

/// One number of the card: silk label, big mono value and a caption.
private struct StatBlock: View {
    let label: String
    let value: String
    let caption: String
    var dimmed = false
    var valueColor: Color = Theme.textPrimary

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            SilkLabel(label)
            Text(value)
                .font(.system(size: dimmed ? 15 : 22, weight: .bold, design: .monospaced))
                .foregroundStyle(dimmed ? Theme.textLabel : valueColor)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(caption)
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.textTertiary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14)
        .accessibilityElement(children: .combine)
    }
}

/// \"Esta orquestra\" against \"Só com Opus\", as two level bars, and the saving.
private struct PriciestBars: View {
    let priciest: OrchestraSummary.PriciestComparison

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                SilkLabel("Só com o modelo mais caro")
                Spacer()
                Text("\(Int((priciest.saving * 100).rounded()))% menos")
                    .font(.system(size: 15, weight: .bold, design: .monospaced))
                    .foregroundStyle(Theme.successText)
            }
            bar("Esta orquestra", value: priciest.actualUSD, fraction: priciest.actualUSD / max(priciest.priciestUSD, 0.0001), color: Theme.accent)
            bar("Só com \(priciest.label)", value: priciest.priciestUSD, fraction: 1, color: Theme.idle)
            if priciest.usesEstimates {
                Text("As partes que a CLI não mede (Kiro, Codex) entram pela estimativa do plano, nos dois lados.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            "Esta orquestra custou \(CostFormat.usd(priciest.actualUSD, .portuguese)); só com \(priciest.label) custaria \(CostFormat.usd(priciest.priciestUSD, .portuguese))"
        )
    }

    private func bar(_ title: String, value: Double, fraction: Double, color: Color) -> some View {
        HStack(spacing: 12) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Theme.textSecondary)
                .frame(width: 120, alignment: .leading)
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.track)
                    Capsule().fill(color).frame(width: max(4, proxy.size.width * min(max(fraction, 0), 1)))
                }
            }
            .frame(height: 6)
            Text("≈ " + CostFormat.usd(value, .portuguese))
                .font(Theme.monoBody)
                .foregroundStyle(Theme.textPrimary)
                .frame(width: 92, alignment: .trailing)
        }
    }
}

/// What \"Abrir PR\" will do, what is missing, or the pull request it opened.
struct PullRequestStatusLine: View {
    let status: OrchestraModel.PullRequestStatus?
    let branch: String?
    let base: String?
    var onCheck: () -> Void = {}

    var body: some View {
        HStack(alignment: .center, spacing: 9) {
            switch status {
            case nil, .checking?:
                ProgressView().controlSize(.small)
                note("Conferindo o gh e o remoto do projeto…")
            case .publishing?:
                ProgressView().controlSize(.small)
                note("Enviando \(branch ?? "o branch") e abrindo o PR…")
            case .ready(let readiness)?:
                LED(color: Theme.accent, size: 7)
                if case .ready(_, let remote) = readiness {
                    note("Envia \(branch ?? "o branch") para \(remote.slug) e abre o PR contra \(base ?? "o branch padrão"). Nada sai daqui antes do clique.")
                }
            case .opened(let info)?:
                LED(color: Theme.success, size: 7)
                VStack(alignment: .leading, spacing: 2) {
                    Text(info.number.map { "PR #\($0) aberto" } ?? "PR aberto")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Theme.successText)
                    Text(info.url)
                        .font(Theme.mono)
                        .foregroundStyle(Theme.textTertiary)
                        .textSelection(.enabled)
                        .lineLimit(1)
                }
            case .unavailable(let readiness)?:
                LED(color: Theme.danger, isOn: false, size: 7)
                missing(readiness)
                Button("Conferir de novo", action: onCheck)
                    .buttonStyle(.theme(.secondary))
                    .controlSize(.small)
            case .failed(let message)?:
                LED(color: Theme.danger, size: 7)
                Text(message)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.dangerText)
                    .lineLimit(2)
                    .textSelection(.enabled)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12))
            .foregroundStyle(Theme.textTertiary)
            .lineLimit(2)
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private func missing(_ readiness: PullRequestPublisher.Readiness) -> some View {
        let (text, command) = Self.missing(readiness)
        VStack(alignment: .leading, spacing: 3) {
            Text(text)
                .font(.system(size: 12))
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            if let command {
                Text(command)
                    .font(Theme.monoBody)
                    .foregroundStyle(Theme.accentText)
                    .textSelection(.enabled)
            }
        }
    }

    static func missing(_ readiness: PullRequestPublisher.Readiness) -> (String, String?) {
        switch readiness {
        case .ready: ("Pronto para abrir.", nil)
        case .ghMissing: ("Para abrir o PR daqui, instale o GitHub CLI (gh) e faça login:", "brew install gh && gh auth login")
        case .notLoggedIn: ("O gh está instalado, mas não está logado no GitHub. No Terminal:", "gh auth login")
        case .noGitHubRemote(let remotes):
            remotes.isEmpty
                ? ("O projeto não tem remoto. Crie o repositório no GitHub e ligue:", "git remote add origin git@github.com:voce/projeto.git")
                : ("Nenhum remoto do projeto está no github.com. O PR só funciona com GitHub.", nil)
        case .notARepository: ("A pasta do projeto não é mais um repositório git.", nil)
        }
    }
}
