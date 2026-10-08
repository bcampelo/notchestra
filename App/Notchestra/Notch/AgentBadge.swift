import SwiftUI

/// Monogram for an agent. Agents have no icon in agents.json yet, so the first letter of the name is used.
struct AgentBadge: View {
    let name: String
    var size: CGFloat = 28
    var isWorking = false

    @State private var pulse = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var initial: String {
        name.first.map { String($0).uppercased() } ?? "?"
    }

    var body: some View {
        Text(initial)
            .font(.system(size: size * 0.5, weight: .semibold, design: .rounded))
            .frame(width: size, height: size)
            .background(.quaternary, in: Circle())
            .overlay {
                if isWorking {
                    Circle()
                        .strokeBorder(.secondary, lineWidth: 1)
                        .opacity(pulse ? 0.15 : 0.7)
                }
            }
            .onAppear {
                guard isWorking, !reduceMotion else { return }
                withAnimation(.easeInOut(duration: 1.2).repeatForever(autoreverses: true)) { pulse = true }
            }
            .accessibilityHidden(true)
    }
}
