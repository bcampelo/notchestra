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
    /// Off for the maestro conversation and taken over tasks, whose panel is their own.
    var showsReview = true
    /// "MAESTRO" or "T3 ASSUMIDA" next to the name.
    var badge: String?
    let onReview: () -> Void

    private var folder: URL { URL(fileURLWithPath: session.workingDirectory, isDirectory: true) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 16) {
                HStack(spacing: 10) {
                    SessionLED(session: session, executable: executable, size: 10)
                    Text(name)
                        .font(.system(size: 20, weight: .bold))
                        .tracking(-0.4)
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                    if let badge {
                        StatePill(text: badge, color: Theme.accentText, background: Theme.accent.opacity(0.14), dot: false)
                    }
                    if let command = session.commandLine {
                        Text(command)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(Theme.textTertiary)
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
                    Text((folder.path as NSString).abbreviatingWithTildeInPath)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(Theme.textTertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .buttonStyle(.plain)
                .help("Mostrar no Finder")
                if let branch {
                    Text("·").foregroundStyle(Theme.textLabel)
                    Text(branch)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(Theme.textLabel)
                        .lineLimit(1)
                        .textSelection(.enabled)
                }
                Text("·").foregroundStyle(Theme.textLabel)
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text("\(session.statusText) · \(StageClock.text(session.elapsed(at: context.date)))")
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(Theme.textTertiary)
                        .lineLimit(1)
                }
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 20)
        .padding(.bottom, 14)
    }

    private var actions: some View {
        HStack(spacing: 8) {
            Button(action: onRestart) {
                Label("Reiniciar", systemImage: "arrow.clockwise")
            }
            .buttonStyle(.themeSecondary)
            .disabled(!session.canRestart)
            .help("Encerrar e abrir o agente de novo na mesma pasta")
            Button(role: .cancel, action: onStop) {
                Label(session.status == .stopping ? "Encerrando…" : "Encerrar", systemImage: "stop.fill")
            }
            .buttonStyle(.themeDanger)
            .disabled(!session.canStop)
            .help("Encerrar o processo do agente")
            if showsReview {
                Button(action: onReview) {
                    Label("Mandar para revisão", systemImage: isReviewOpen ? "checkmark.seal.fill" : "checkmark.seal")
                }
                .buttonStyle(isReviewOpen ? .theme(.primary) : .theme(.secondary))
                .checkAnchor("review-toggle")
                .help(isReviewOpen ? "Fechar o painel de revisão" : "Rodar um revisor uma vez sobre as mudanças da pasta")
            }
        }
        .controlSize(.regular)
        .fixedSize()
    }
}
