import NotchestraCore
import SwiftUI

/// Refused tool calls, rounds without changes and the reason of a failure.
struct NoticesPanel: View {
    let notices: [RunNotice]
    let agentName: (String) -> String

    var body: some View {
        DetailPanel(title: "Avisos", systemImage: "exclamationmark.bubble") {
            if !notices.isEmpty {
                Text("\(notices.count)")
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        } content: {
            if notices.isEmpty {
                PanelEmptyText("Nenhum aviso.")
            } else {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(notices) { notice in
                        NoticeRow(notice: notice, agentName: agentName)
                    }
                }
            }
        }
    }
}

private struct NoticeRow: View {
    let notice: RunNotice
    let agentName: (String) -> String

    private var color: Color { notice.severity == .error ? StatusColor.failure : StatusColor.warning }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: notice.severity == .error ? "xmark.octagon.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(color)
                .symbolRenderingMode(.hierarchical)
                .frame(width: 16)
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.callout.weight(.medium))
                    .fixedSize(horizontal: false, vertical: true)
                details
            }
            .textSelection(.enabled)
        }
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
        }
    }

    @ViewBuilder
    private var details: some View {
        switch notice.kind {
        case .failure(let message):
            Text(message)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        case .permissionDenied(_, _, let denials):
            VStack(alignment: .leading, spacing: 3) {
                ForEach(Array(denials.enumerated()), id: \.offset) { _, denial in
                    Text("\(denial.tool): \(denial.detail)")
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .truncationMode(.middle)
                }
            }
            Text("A revisão pode ter sido parcial. Ajuste as ferramentas permitidas no agents.json.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        case .noChanges:
            Text("O executor terminou sem alterar nenhum arquivo. Confira se a pasta do projeto é a certa.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        case .reviewerChangedFiles(_, let changes, let movedHead, let notRestored):
            VStack(alignment: .leading, spacing: 3) {
                ForEach(Array(changes.enumerated()), id: \.offset) { _, change in
                    Text("\(Self.label(change.kind)): \(change.path)")
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                if movedHead {
                    Text("Também fez commit, trocou de branch ou mexeu no index.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Text(notRestored.isEmpty
                ? "As mudanças do revisor foram desfeitas. O que já estava alterado antes da revisão foi mantido."
                : "Não deu para desfazer: \(notRestored.joined(separator: ", ")). Confira a pasta.")
                .font(.caption)
                .foregroundStyle(.secondary)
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
