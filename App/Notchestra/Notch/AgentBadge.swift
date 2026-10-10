import SwiftUI

/// Monogram for an agent. Agents have no icon in agents.json yet, so the first letter of the name is used.
/// While the agent is tested the ring lights in the accent; it does not pulse (the MASTER forbids a
/// loop that does not follow real activity).
struct AgentBadge: View {
    let name: String
    var size: CGFloat = 28
    var isWorking = false

    private var initial: String {
        name.first.map { String($0).uppercased() } ?? "?"
    }

    var body: some View {
        Text(initial)
            .font(.system(size: size * 0.5, weight: .semibold, design: .rounded))
            .frame(width: size, height: size)
            .background(.quaternary, in: Circle())
            .overlay {
                Circle()
                    .strokeBorder(Theme.accent, lineWidth: 1.5)
                    .opacity(isWorking ? 0.8 : 0)
            }
            .themeAnimation(.resposta, value: isWorking)
            .accessibilityHidden(true)
    }
}
