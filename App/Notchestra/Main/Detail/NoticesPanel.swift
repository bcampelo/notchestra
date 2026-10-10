import NotchestraCore
import SwiftUI

/// Refused tool calls, rounds without changes and the reason of a failure, each on its own tinted card
/// (`Janela.dc.html`): amber for warnings, red for errors. Nothing when there is nothing to say.
struct NoticesPanel: View {
    let notices: [RunNotice]
    let agentName: (String) -> String

    var body: some View {
        if !notices.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(notices) { notice in
                    NoticeRow(notice: notice, agentName: agentName)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(notices.count == 1 ? "1 aviso" : "\(notices.count) avisos")
        }
    }
}

private struct NoticeRow: View {
    let notice: RunNotice
    let agentName: (String) -> String

    private var isError: Bool { notice.severity == .error }
    private var tint: Color { isError ? Theme.danger : Theme.accent }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: isError ? "xmark.octagon" : "exclamationmark.triangle")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(isError ? Theme.dangerText : Theme.accentText)
                .frame(width: 16)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                details
            }
            .textSelection(.enabled)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tint.opacity(0.07), in: RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous).strokeBorder(tint.opacity(0.25), lineWidth: 1))
        .accessibilityElement(children: .combine)
    }

    private var title: String {
        let suffix = notice.round.map { " · rodada \($0)" } ?? ""
        switch notice.kind {
        case .failure: return "Motivo da falha" + suffix
        case .permissionDenied(let agentId, let role, let denials):
            let who = role == .reviewer ? "ao revisor" : "ao executor"
            let what = denials.count == 1 ? "1 comando negado" : "\(denials.count) comandos negados"
            return "\(what) \(who) (\(agentName(agentId)))" + suffix
        case .noChanges:
            return "Rodada sem mudanças" + suffix
        case .reviewerChangedFiles(let agentId, let changes, _, _):
            let what = changes.isEmpty ? "O revisor mexeu no git" : "O revisor alterou arquivos"
            return "\(what) (\(agentName(agentId)))" + suffix
        case .reviewerChangedIgnoredFiles(let agentId, _):
            return "O revisor reescreveu arquivos de lock (\(agentName(agentId)))" + suffix
        case .agentRetried(let agentId, _, let attempt, _):
            return "\(agentName(agentId)) teve erro de serviço · tentativa \(attempt)" + suffix
        }
    }

    @ViewBuilder
    private var details: some View {
        switch notice.kind {
        case .failure(let message):
            Text(message)
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        case .permissionDenied(_, _, let denials):
            VStack(alignment: .leading, spacing: 3) {
                ForEach(Array(denials.enumerated()), id: \.offset) { _, denial in
                    Text("\(denial.tool): \(denial.detail)")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(2)
                        .truncationMode(.middle)
                }
            }
            Text("A revisão pode ter sido parcial. Ajuste as ferramentas permitidas no agents.json.")
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        case .noChanges:
            Text("O executor terminou sem alterar nenhum arquivo. Confira se a pasta do projeto é a certa.")
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        case .reviewerChangedFiles(_, let changes, let movedHead, let notRestored):
            VStack(alignment: .leading, spacing: 3) {
                ForEach(Array(changes.enumerated()), id: \.offset) { _, change in
                    Text("\(Self.label(change.kind)): \(change.path)")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                if movedHead {
                    Text("Também fez commit, trocou de branch ou mexeu no index.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            Text(notRestored.isEmpty
                ? "As mudanças do revisor foram desfeitas. O que já estava alterado antes da revisão foi mantido."
                : "Não deu para desfazer: \(notRestored.joined(separator: ", ")). Confira a pasta.")
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        case .reviewerChangedIgnoredFiles(_, let changes):
            VStack(alignment: .leading, spacing: 3) {
                ForEach(Array(changes.enumerated()), id: \.offset) { _, change in
                    Text("\(Self.label(change.kind)): \(change.path)")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
            Text("Estão nos caminhos ignorados (Ajustes). Voltaram como estavam e a revisão seguiu.")
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        case .agentRetried(_, _, _, let reason):
            Text(reason)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(Theme.textSecondary)
                .lineLimit(2)
                .truncationMode(.tail)
            Text("O CLI do agente falhou por um problema do serviço. A mesma chamada rodou de novo depois de 1 minuto, sem contar rodada nova.")
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private static func label(_ kind: WorkspaceChange.Kind) -> String {
        switch kind {
        case .created: "criado"
        case .modified: "alterado"
        case .deleted: "apagado"
        }
    }
}
