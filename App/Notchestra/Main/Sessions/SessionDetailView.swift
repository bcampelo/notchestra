import NotchestraCore
import SwiftUI

/// Detail of a session: header and the terminal filling the rest of the column.
struct SessionDetailView: View {
    @Bindable var model: MainWindowModel
    let session: TerminalSession

    var body: some View {
        let sessions = model.sessions
        VStack(spacing: 0) {
            SessionHeaderView(
                session: session,
                name: sessions.displayName(of: session),
                branch: sessions.branches[session.id],
                executable: sessions.agent(of: session)?.executable,
                onRestart: { sessions.restart(session.id) },
                onStop: { sessions.stop(session.id) },
                isReviewOpen: sessions.isReviewPanelOpen(session.id),
                onReview: { sessions.toggleReview(session.id) }
            )
            Divider()
            HStack(spacing: 0) {
                ZStack {
                    Color(nsColor: TerminalStyle.background)
                    if let terminal = sessions.terminals[session.id] {
                        SessionTerminalView(terminal: terminal)
                    }
                }
                if sessions.isReviewPanelOpen(session.id), let review = sessions.reviews[session.id] {
                    Divider()
                    SessionReviewPanel(
                        review: review, canPaste: session.isRunning,
                        onPaste: { sessions.pasteFeedback(session.id) }
                    ) { sessions.toggleReview(session.id) }
                        .transition(.move(edge: .trailing))
                }
            }
        }
        .navigationTitle(sessions.displayName(of: session))
        .onAppear { sessions.refreshBranch(session.id) }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            // The agent may have switched branches meanwhile.
            sessions.refreshBranch(session.id)
        }
    }
}
