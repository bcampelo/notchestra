import NotchestraCore
import SwiftUI

/// Detail of a session: the terminal fills the column.
struct SessionDetailView: View {
    @Bindable var model: MainWindowModel
    let session: TerminalSession

    var body: some View {
        VStack(spacing: 0) {
            if let terminal = model.sessions.terminals[session.id] {
                SessionTerminalView(terminal: terminal)
            }
        }
        .background(Color(nsColor: TerminalStyle.background))
        .navigationTitle(model.sessions.displayName(of: session))
    }
}
