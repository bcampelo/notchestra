import NotchestraCore
import SwiftUI

/// Detail of a session: header and the terminal filling the rest of the column.
struct SessionDetailView: View {
    @Bindable var model: MainWindowModel
    let session: TerminalSession

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let sessions = model.sessions
        let chat = sessions.maestroChats[session.id]
        let takeOver = sessions.takeOvers[session.id]
        VStack(spacing: 0) {
            SessionHeaderView(
                session: session,
                name: sessions.displayName(of: session),
                branch: sessions.branches[session.id],
                executable: sessions.agent(of: session)?.executable,
                onRestart: { sessions.restart(session.id) },
                onStop: { sessions.stop(session.id) },
                isReviewOpen: sessions.isReviewPanelOpen(session.id),
                showsReview: chat == nil && takeOver == nil,
                badge: chat != nil ? Mascot.name : takeOver.map { "\($0.taskId.uppercased()) assumida" },
                onReview: { sessions.toggleReview(session.id) }
            )
            Rectangle().fill(Theme.hairline).frame(height: 1)
            HStack(spacing: 0) {
                VStack(spacing: 0) {
                    ZStack {
                        Color(nsColor: TerminalStyle.background(for: scheme))
                        if let terminal = sessions.terminals[session.id] {
                            SessionTerminalView(terminal: terminal)
                        }
                    }
                    if let banner = session.endBanner {
                        SessionEndBanner(text: banner.text, isError: banner.isError) {
                            sessions.restart(session.id)
                        }
                    }
                }
                if let chat {
                    Rectangle().fill(Theme.hairline).frame(width: 1)
                    MaestroChatPanel(
                        chat: chat, catalog: model.run.catalog, agentName: model.run.agentName,
                        onOpenOrchestra: { model.showOrchestra($0) }
                    )
                } else if let takeOver {
                    Rectangle().fill(Theme.hairline).frame(width: 1)
                    TakeOverPanel(
                        takeOver: takeOver, session: session, catalog: model.run.catalog,
                        onStop: { sessions.stop(session.id) },
                        onOpenOrchestra: { model.showOrchestra(takeOver.orchestraId) }
                    )
                } else if sessions.isReviewPanelOpen(session.id), let review = sessions.reviews[session.id] {
                    Rectangle().fill(Theme.hairline).frame(width: 1)
                    SessionReviewPanel(
                        review: review, canPaste: session.isRunning,
                        onPaste: { sessions.pasteFeedback(session.id) }
                    ) { sessions.toggleReview(session.id) }
                        // Grows from the "Revisar" button at the top right (`entrada`).
                        .entranceTransition(from: .topTrailing)
                }
            }
            .themeAnimation(.entrada, value: sessions.isReviewPanelOpen(session.id))
        }
        .background(Theme.window.ignoresSafeArea())
        .navigationTitle(sessions.displayName(of: session))
        .onAppear { sessions.refreshBranch(session.id) }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            // The agent may have switched branches meanwhile.
            sessions.refreshBranch(session.id)
        }
    }
}

/// Under the terminal when the process is gone: what happened (exit code) and Reiniciar. The last
/// screen stays above it, so the error the agent printed can still be read.
struct SessionEndBanner: View {
    let text: String
    let isError: Bool
    let onRestart: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: isError ? "exclamationmark.triangle.fill" : "stop.circle")
                .foregroundStyle(isError ? StatusColor.failure : Color(nsColor: TerminalStyle.secondary))
                .accessibilityHidden(true)
            Text(text)
                .font(.callout)
                .foregroundStyle(Color(nsColor: TerminalStyle.text))
                .lineLimit(2)
                .textSelection(.enabled)
            Spacer(minLength: 12)
            Button(action: onRestart) {
                Label("Reiniciar", systemImage: "arrow.clockwise")
            }
            .buttonStyle(.theme(.secondary, size: .small))
            .keyboardShortcut("r", modifiers: [.command, .shift])
            .help("Abrir o agente de novo na mesma pasta (⇧⌘R)")
            .checkAnchor("session-restart")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color(nsColor: TerminalStyle.bar))
        .overlay(alignment: .top) { Rectangle().fill(Color(nsColor: TerminalStyle.separator)).frame(height: 1) }
        .environment(\.colorScheme, .dark)
    }
}
