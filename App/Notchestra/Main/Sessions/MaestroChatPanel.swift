import NotchestraCore
import SwiftUI

/// "Conversar com o maestro": the plan next to the maestro's terminal. Waiting for the score file,
/// a warning when the file is not a plan that can run (the maestro may write it again), or the lean
/// approval (`PlanSummaryView`) with Aprovar plano, which ends the conversation and starts the
/// orchestra.
struct MaestroChatPanel: View {
    @Bindable var chat: MaestroChatModel
    let catalog: AgentCatalog?
    let agentName: (String) -> String
    let onOpenOrchestra: (String) -> Void

    static let width: CGFloat = 560

    var body: some View {
        VStack(spacing: 0) {
            header
            Rectangle().fill(Theme.hairline).frame(height: 1)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let notice = chat.guardNotice {
                        NoticeBox(systemImage: "arrow.uturn.backward.circle.fill", color: Theme.dangerText, text: notice)
                    }
                    content
                }
                .padding(16)
                .themeAnimation(.entrada, value: chat.state)
            }
            footer
        }
        .frame(width: Self.width)
        .background(Theme.window)
    }

    private var header: some View {
        HStack(spacing: 10) {
            MascotView(pose: pose, width: 30)
                .accessibilityHidden(true)
            SilkLabel("Plano do maestro")
                .accessibilityAddTraits(.isHeader)
            Spacer()
            StatePill(text: pill.text, color: pill.color, background: pill.background)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private var pose: MascotPose {
        switch chat.state {
        case .waiting: .listening
        case .invalid: .offKey
        case .ready: chat.orchestraId == nil ? .asking : .bravo
        }
    }

    private var pill: (text: String, color: Color, background: Color?) {
        if chat.orchestraId != nil { return ("Orquestra iniciada", Theme.successText, nil) }
        switch chat.state {
        case .waiting: return ("Conversando", Theme.textTertiary, Theme.inset)
        case .invalid: return ("Plano inválido", Theme.dangerText, nil)
        case .ready: return ("Pronto para aprovar", Theme.accentText, Theme.accent.opacity(0.14))
        }
    }

    @ViewBuilder
    private var content: some View {
        switch chat.state {
        case .waiting:
            VStack(alignment: .leading, spacing: 10) {
                Text("Converse com o maestro no terminal.")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.textPrimary)
                Text("Conte o que você quer, responda as perguntas dele e peça o plano. Quando ele gravar, o plano aparece aqui para você aprovar. Nenhum agente mexe no código antes disso.")
                    .font(Theme.bodyFont)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                fileLine
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .themePanel(radius: Theme.Radius.tile, padding: nil, background: Theme.card)
        case .invalid(let reason):
            VStack(alignment: .leading, spacing: 10) {
                NoticeBox(
                    systemImage: "exclamationmark.triangle.fill", color: Theme.dangerText,
                    text: "O plano gravado não pode rodar: \(reason)"
                )
                Text("Peça ao maestro para corrigir e gravar de novo. O painel atualiza sozinho.")
                    .font(Theme.bodyFont)
                    .foregroundStyle(Theme.textSecondary)
                fileLine
            }
        case .ready:
            if let editor = chat.editor {
                PlanSummaryView(
                    score: editor.score,
                    overview: PlanOverview(score: editor.score, maxParallel: chat.maxParallel, speed: chat.speed(of:)),
                    catalog: catalog, agentName: agentName, maxParallel: chat.maxParallel,
                    problems: { editor.blockers(for: $0) }, expanded: $chat.expanded,
                    onExecutor: { agent, id in chat.setExecutor(agent, for: id) },
                    onReviewer: { agent, id in chat.setReviewer(agent, for: id) },
                    showsNote: false
                )
                if !editor.score.summary.isEmpty {
                    Text(editor.score.summary)
                        .font(Theme.bodyFont)
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var fileLine: some View {
        HStack(spacing: 6) {
            Image(systemName: "doc.text").foregroundStyle(Theme.textLabel).accessibilityHidden(true)
            Text(chat.scoreFileDisplay)
                .font(.system(size: 11.5, design: .monospaced))
                .foregroundStyle(Theme.textTertiary)
                .lineLimit(1)
                .truncationMode(.middle)
                .textSelection(.enabled)
        }
        .help("O maestro grava o plano neste arquivo, fora do projeto")
    }

    @ViewBuilder
    private var footer: some View {
        VStack(spacing: 0) {
            Rectangle().fill(Theme.hairline).frame(height: 1)
            HStack(spacing: 10) {
                status
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let id = chat.orchestraId {
                    Button {
                        onOpenOrchestra(id)
                    } label: {
                        Label("Abrir orquestra", systemImage: "music.quarternote.3").padding(.horizontal, 8)
                    }
                    .buttonStyle(.themePrimary)
                    .fixedSize()
                } else {
                    Button {
                        chat.approve()
                    } label: {
                        HStack(spacing: 8) {
                            Text("Aprovar plano")
                            Text("⌘↩").font(.system(size: 12, weight: .medium, design: .monospaced)).opacity(0.6)
                        }
                        .padding(.horizontal, 8)
                    }
                    .buttonStyle(.themePrimary)
                    .keyboardShortcut(.return, modifiers: .command)
                    .fixedSize()
                    .disabled(chat.editor?.canApprove != true || chat.isApproving)
                    .help("Encerrar a conversa e começar a orquestra com este plano (⌘↩)")
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
        }
        .background(Theme.card)
    }

    @ViewBuilder
    private var status: some View {
        if let error = chat.startError {
            Label(error, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(Theme.dangerText)
                .font(.callout)
                .lineLimit(2)
        } else if let blocker = chat.editor?.blockers.first {
            Label(blocker.message(agentName: agentName), systemImage: "xmark.octagon.fill")
                .foregroundStyle(Theme.dangerText)
                .font(.callout)
                .lineLimit(2)
        } else {
            Text(chat.orchestraId != nil
                ? "A conversa terminou e a orquestra começou."
                : chat.editor == nil ? "O maestro só lê o projeto." : "Aprovar encerra a conversa.")
                .font(.callout)
                .foregroundStyle(Theme.textTertiary)
                .lineLimit(2)
        }
    }
}
