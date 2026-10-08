import AppKit
import NotchestraCore
import SwiftUI

/// Top of a session: agent with its LED, folder, branch, state and time, and the actions.
struct SessionHeaderView: View {
    let session: TerminalSession
    let name: String
    let branch: String?
    let executable: String?
    let onRestart: () -> Void
    let onStop: () -> Void
    /// The review panel is open: the button shows as pressed.
    var isReviewOpen = false
    let onReview: () -> Void

    private var folder: URL { URL(fileURLWithPath: session.workingDirectory, isDirectory: true) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 16) {
                HStack(spacing: 10) {
                    SessionLED(session: session, executable: executable, size: 10)
                    Text(name)
                        .font(.title2.weight(.semibold))
                        .lineLimit(1)
                    if let command = session.commandLine {
                        Text(command)
                            .font(.system(.callout, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .textSelection(.enabled)
                    }
                }
                Spacer(minLength: 12)
                actions
            }

            HStack(spacing: 6) {
                Button {
                    NSWorkspace.shared.activateFileViewerSelecting([folder])
                } label: {
                    Label((folder.path as NSString).abbreviatingWithTildeInPath, systemImage: "folder")
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .buttonStyle(.link)
                .help("Mostrar no Finder")
                if let branch {
                    Text("·").foregroundStyle(.tertiary)
                    Label(branch, systemImage: "arrow.triangle.branch")
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .textSelection(.enabled)
                }
                Text("·").foregroundStyle(.tertiary)
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Label("\(session.statusText) · \(Formatters.elapsed(session.elapsed(at: context.date)))", systemImage: "clock")
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .lineLimit(1)
                }
            }
            .font(.callout)
            .labelStyle(.titleAndIcon)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    private var actions: some View {
        HStack(spacing: 8) {
            Button(action: onRestart) {
                Label("Reiniciar", systemImage: "arrow.clockwise")
            }
            .disabled(!session.canRestart)
            .help("Encerrar e abrir o agente de novo na mesma pasta")
            Button(role: .cancel, action: onStop) {
                Label(session.status == .stopping ? "Encerrando…" : "Encerrar", systemImage: "stop.fill")
            }
            .disabled(!session.canStop)
            .help("Encerrar o processo do agente")
            Button(action: onReview) {
                Label("Mandar para revisão", systemImage: isReviewOpen ? "checkmark.seal.fill" : "checkmark.seal")
            }
            .checkAnchor("review-toggle")
            .help(isReviewOpen ? "Fechar o painel de revisão" : "Rodar um revisor uma vez sobre as mudanças da pasta")
        }
        .controlSize(.regular)
        .fixedSize()
    }
}
