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
                canReview: false, // The review panel comes in the next step.
                onReview: {}
            )
            Divider()
            ZStack {
                Color(nsColor: TerminalStyle.background)
                if let terminal = sessions.terminals[session.id] {
                    SessionTerminalView(terminal: terminal)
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
