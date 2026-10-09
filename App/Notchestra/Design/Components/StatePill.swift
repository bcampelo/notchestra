import SwiftUI

/// State pill of the MASTER: full radius, 6 pt dot, 11 pt semibold upper case text, tinted
/// background (`REVISANDO`, `APROVADO`).
struct StatePill: View {
    let text: String
    /// Text and dot.
    let color: Color
    /// Background. Defaults to `color` at 12%.
    var background: Color?
    var dot = true
    /// The dot glows like a lit LED (a state that is alive: running, reviewing).
    var glows = false

    var body: some View {
        HStack(spacing: 6) {
            if dot {
                Circle()
                    .fill(color)
                    .frame(width: 6, height: 6)
                    .shadow(color: glows ? color.opacity(0.9) : .clear, radius: 4)
                    .accessibilityHidden(true)
            }
            Text(text.uppercased())
                .font(Theme.pillFont)
                .tracking(Theme.pillTracking)
                .lineLimit(1)
        }
        .foregroundStyle(color)
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(background ?? color.opacity(0.12), in: Capsule())
        .fixedSize()
    }
}
