import NotchestraCore
import SwiftUI

/// "Limites de uso" in Ajustes: turns the Claude status line on or off.
struct ClaudeLimitsSection: View {
    @Bindable var model: ClaudeLimitsModel

    var body: some View {
        Section {
            LabeledContent {
                if model.isEnabled {
                    Button("Desativar") { model.disable() }
                } else {
                    Button("Ativar limites do Claude…") { model.review() }
                        .disabled(isInvalid)
                }
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Claude Code")
                    Text(statusText)
                        .font(.caption)
                        .foregroundStyle(Theme.textTertiary)
                }
            }
            .checkAnchor("claude-limits")
        } header: {
            SilkLabel("Limites de uso")
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                if let error = model.error {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(StatusColor.warning)
                }
                Text("O Claude só informa os limites para quem assina Pro ou Max, depois da primeira resposta de cada sessão. O Notchestra instala uma status line que guarda esses números.")
                    .foregroundStyle(Theme.textTertiary)
                if let backup = model.lastBackup {
                    Button("Mostrar cópia do settings.json anterior") {
                        NSWorkspace.shared.activateFileViewerSelecting([backup])
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.accentText)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .sheet(item: $model.pendingPlan) { plan in
            ClaudeLimitsReview(plan: plan, error: model.error, onConfirm: model.confirm, onCancel: model.cancel)
        }
    }

    private var isInvalid: Bool {
        if case .invalidSettings = model.status { true } else { false }
    }

    private var statusText: String {
        switch model.status {
        case .disabled: "Desativado"
        case .enabled(chained: nil): "Ativado"
        case .enabled(chained: .some): "Ativado, encadeado com a sua status line"
        case .invalidSettings: "settings.json inválido"
        }
    }
}

/// What "Ativar" will write, before writing it.
struct ClaudeLimitsReview: View {
    let plan: ClaudeStatusLineSetup.Plan
    let error: String?
    let onConfirm: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Ativar limites do Claude")
                .font(.title3.weight(.semibold))
            Text(summary)
                .fixedSize(horizontal: false, vertical: true)

            if let current = plan.currentStatusLine {
                block("statusLine hoje", current)
            }
            block(plan.currentStatusLine == nil ? "statusLine que será adicionada" : "statusLine depois", plan.newStatusLine)

            VStack(alignment: .leading, spacing: 4) {
                if let chained = plan.chainedCommand {
                    note("arrow.triangle.branch", "Sua status line continua aparecendo: o script do Notchestra roda \(chained) e mostra a saída dele.")
                }
                note("doc.on.doc", plan.backupFile.map { "Antes de gravar, uma cópia vai para \(Self.path($0))." }
                    ?? "O arquivo ainda não existe e será criado.")
                note("terminal", "Script: \(Self.path(plan.scriptFile)).")
                if plan.reformatsFile {
                    note("textformat", "O arquivo é regravado com as chaves em ordem alfabética. O conteúdo não muda.")
                }
                note("arrow.uturn.backward", "Desativar em Ajustes devolve a status line anterior.")
            }

            if let error {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(StatusColor.warning)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack {
                Spacer()
                Button("Cancelar", role: .cancel, action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button(plan.chainedCommand == nil ? "Ativar" : "Encadear e ativar", action: onConfirm)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 480)
    }

    private var summary: String {
        let file = Self.path(plan.settingsFile)
        return plan.chainedCommand == nil
            ? "O Notchestra vai configurar a status line do Claude Code em \(file). Ela guarda os limites de 5 horas e de 7 dias para o app e mostra uma linha curta no Claude."
            : "Você já tem uma status line em \(file). Ela não será substituída: o script do Notchestra guarda os limites e chama a sua."
    }

    private func block(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(Theme.textTertiary)
            Text(text)
                .font(.system(.caption, design: .monospaced))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Theme.field))
                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Theme.hairline))
        }
    }

    private func note(_ symbol: String, _ text: String) -> some View {
        Label {
            Text(text).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: symbol).foregroundStyle(Theme.textTertiary)
        }
        .font(.callout)
    }

    static func path(_ url: URL) -> String {
        (url.path as NSString).abbreviatingWithTildeInPath
    }
}
