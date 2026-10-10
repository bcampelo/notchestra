import NotchestraCore
import SwiftUI

/// "Assumir": the task next to the session working in its worktree. While the agent runs, what was
/// taken over and how to finish; once the session closes, the three ways back: Mandar para revisão,
/// Marcar como pronta and Descartar mudanças.
struct TakeOverPanel: View {
    @Bindable var takeOver: TakeOverSession
    let session: TerminalSession
    let catalog: AgentCatalog?
    let onStop: () -> Void
    let onOpenOrchestra: () -> Void

    @State private var confirmsDiscard = false

    static let width: CGFloat = 400

    private var channel: Color { Theme.channel(agentId: takeOver.agentId, catalog: catalog) }
    private var channelText: Color { Theme.channelText(agentId: takeOver.agentId, catalog: catalog) }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                LED(color: channel, isOn: session.isAlive)
                SilkLabel(takeOver.task.label, color: channelText)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                StatePill(text: pill.text, color: pill.color, background: pill.background)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            Rectangle().fill(Theme.hairline).frame(height: 1)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    taskBlock
                    if let verdict = takeOver.lastVerdict { verdictBlock(verdict) }
                    howItWorks
                }
                .padding(16)
            }
            footer
        }
        .frame(width: Self.width)
        .background(Theme.window)
        .confirmationDialog("Descartar o que foi feito nesta sessão?", isPresented: $confirmsDiscard) {
            Button("Descartar mudanças", role: .destructive) { takeOver.choose(.discard) }
        } message: {
            Text("O que não foi commitado no worktree volta ao último checkpoint do agente, e a tarefa volta para \(AgentLabel.text(agentId: takeOver.agentId, catalog: catalog)).")
        }
    }

    private var pill: (text: String, color: Color, background: Color?) {
        switch takeOver.choice {
        case .review?: ("Em revisão", Theme.accentText, nil)
        case .done?: ("Pronta", Theme.successText, nil)
        case .discard?: ("Devolvida", Theme.textTertiary, Theme.inset)
        case nil: session.isAlive ? ("Com você", Theme.accentText, Theme.accent.opacity(0.14)) : ("Decida", Theme.accentText, Theme.accent.opacity(0.14))
        }
    }

    private var taskBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(takeOver.task.title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Text(takeOver.resumes
                ? "Continua a conversa de \(AgentLabel.text(agentId: takeOver.agentId, catalog: catalog)) nesta tarefa."
                : "Sessão nova de \(AgentLabel.text(agentId: takeOver.agentId, catalog: catalog)), com a tarefa e o último veredito na primeira mensagem.")
                .font(.system(size: 12))
                .foregroundStyle(Theme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
            if !takeOver.task.criteria.isEmpty {
                SilkLabel("Critérios").padding(.top, 4)
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(Array(takeOver.task.criteria.enumerated()), id: \.offset) { index, criterion in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text("\(index + 1)").font(Theme.mono).foregroundStyle(Theme.textLabel)
                            Text(criterion).font(Theme.bodyFont).foregroundStyle(Theme.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .themePanel(radius: Theme.Radius.tile, padding: nil, background: Theme.card)
    }

    private func verdictBlock(_ verdict: Verdict) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: verdict.approved ? "checkmark.seal.fill" : "xmark.seal.fill")
                    .foregroundStyle(verdict.approved ? Theme.successText : Theme.dangerText)
                    .accessibilityHidden(true)
                SilkLabel("Último veredito")
            }
            Text(verdict.summary)
                .font(Theme.bodyFont)
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(Array(verdict.issues.prefix(3).enumerated()), id: \.offset) { _, issue in
                Text("• " + issue.description + (issue.file.map { " (\($0))" } ?? ""))
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .themePanel(radius: Theme.Radius.tile, padding: nil, background: Theme.card)
    }

    @ViewBuilder
    private var howItWorks: some View {
        if takeOver.choice != nil {
            Text("A orquestra seguiu com a sua escolha.")
                .font(.system(size: 12))
                .foregroundStyle(Theme.textTertiary)
        } else if session.isAlive {
            Text("O agente da orquestra parou e o worktree é seu. Saia do agente (ou Encerrar) quando terminar para decidir o que fazer com a tarefa.")
                .font(.system(size: 12))
                .foregroundStyle(Theme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            VStack(alignment: .leading, spacing: 4) {
                explain("Mandar para revisão", "o revisor da tarefa confere tudo; se reprovar, volta para o executor.")
                explain("Marcar como pronta", "commit e merge na integração, como uma tarefa aprovada.")
                explain("Descartar mudanças", "volta ao último checkpoint do agente e devolve a tarefa a ele.")
            }
        }
    }

    private func explain(_ title: String, _ text: String) -> some View {
        (Text(title).fontWeight(.semibold).foregroundColor(Theme.textSecondary) + Text(": " + text).foregroundColor(Theme.textTertiary))
            .font(.system(size: 12))
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private var footer: some View {
        VStack(spacing: 0) {
            Rectangle().fill(Theme.hairline).frame(height: 1)
            Group {
                if takeOver.choice != nil {
                    HStack {
                        Spacer()
                        Button("Ir para a orquestra", action: onOpenOrchestra).buttonStyle(.themeSecondary)
                    }
                } else if session.isAlive {
                    HStack {
                        Spacer()
                        Button(role: .cancel, action: onStop) {
                            Label("Encerrar e decidir", systemImage: "stop.fill")
                        }
                        .buttonStyle(.themeDanger)
                        .disabled(!session.canStop)
                    }
                } else {
                    VStack(spacing: 8) {
                        Button {
                            takeOver.choose(.review)
                        } label: {
                            Label("Mandar para revisão", systemImage: "checkmark.seal").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.themePrimary)
                        HStack(spacing: 8) {
                            Button {
                                takeOver.choose(.done)
                            } label: {
                                Label("Marcar como pronta", systemImage: "checkmark").frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.themeSecondary)
                            Button(role: .destructive) {
                                confirmsDiscard = true
                            } label: {
                                Label("Descartar mudanças", systemImage: "trash").frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.themeDanger)
                        }
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
        }
        .background(Theme.card)
    }
}
