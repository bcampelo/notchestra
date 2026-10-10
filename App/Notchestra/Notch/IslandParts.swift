import NotchestraCore
import SwiftUI

/// Contour of the island in the states that ask for attention (`Notch.dc.html`): amber while asking,
/// green when approved, red without approval. Drawn on the edge of the island: the content sits 15 pt
/// inside it (DynamicNotchKit), under the notch on top; the part above the island is clipped.
struct IslandOutline: ViewModifier {
    let color: Color?
    let hasNotch: Bool

    static let inset: CGFloat = 15

    func body(content: Content) -> some View {
        content.background {
            if let color {
                let shape = hasNotch
                    ? AnyShape(UnevenRoundedRectangle(bottomLeadingRadius: 20, bottomTrailingRadius: 20, style: .continuous))
                    : AnyShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                ZStack {
                    // Inner glow: the outer one of the canvas would fall outside the island window.
                    shape.stroke(color.opacity(0.35), lineWidth: 6).blur(radius: 6)
                    shape.stroke(color.opacity(0.7), lineWidth: 1.5)
                }
                .padding(.horizontal, -Self.inset)
                .padding(.bottom, -Self.inset)
                .padding(.top, hasNotch ? -80 : -Self.inset)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
    }
}

extension View {
    func islandOutline(_ color: Color?, hasNotch: Bool) -> some View {
        modifier(IslandOutline(color: color, hasNotch: hasNotch))
    }
}

/// Small VU of the compact island: four bars in the channel color, lit by the agent's lines per second.
struct IslandMeter: View {
    let reading: MeterReading
    let color: Color

    private static let heights: [CGFloat] = [4, 6, 8, 10]

    var body: some View {
        // Moves like a VU: up in 80 ms, down in 600 ms (`MeterBallistics`).
        VUMeterLevel(reading: reading) { current in
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(Array(Self.heights.enumerated()), id: \.offset) { index, height in
                    RoundedRectangle(cornerRadius: 1)
                        .fill(fill(current.segment(index, of: Self.heights.count)))
                        .frame(width: 3, height: height)
                }
            }
        }
        .frame(height: 10, alignment: .bottom)
        .accessibilityHidden(true)
    }

    private func fill(_ segment: MeterReading.Segment) -> Color {
        switch segment {
        case .lit: color
        case .partial: color.opacity(0.5)
        case .off: Theme.track
        }
    }
}

/// The line of output in the expanded island: SF Mono on the dark inset of the canvas.
struct IslandOutputLine: View {
    let text: String?
    var placeholder = "Sem saída ainda"
    var color: Color = Theme.textSecondary

    var body: some View {
        Text(text ?? placeholder)
            .font(.system(size: 11.5, design: .monospaced))
            .foregroundStyle(text == nil ? Theme.textLabel : color)
            .lineLimit(1)
            .truncationMode(.tail)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Color(light: 0xEFEBE3, dark: 0x0E0E11), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .help(text ?? "")
    }
}

/// Title and subtitle of an island state (14 pt semibold, 12 pt tertiary).
struct IslandTitle: View {
    let title: String
    var subtitle: String?
    var titleColor: Color = Theme.textPrimary

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(titleColor)
                .lineLimit(1)
            if let subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.textTertiary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// Buttons of the island. The island panel never becomes key, and system buttons take the first
/// click there (a custom `ButtonStyle` does not: `check-integrations` showed it), so the island
/// keeps the system bordered buttons, tinted with the MASTER colors.
struct IslandButton: ViewModifier {
    enum Kind { case secondary, primary, danger }
    let kind: Kind

    func body(content: Content) -> some View {
        switch kind {
        case .secondary:
            content.buttonStyle(.bordered).controlSize(.small)
        case .primary:
            // Not `.borderedProminent`: in a panel that is not key it turns grey.
            content.buttonStyle(.bordered).foregroundStyle(Theme.accentText).fontWeight(.semibold).controlSize(.small)
        case .danger:
            content.buttonStyle(.bordered).foregroundStyle(Theme.dangerText).controlSize(.small)
        }
    }
}

extension View {
    func islandButton(_ kind: IslandButton.Kind = .secondary) -> some View {
        modifier(IslandButton(kind: kind))
    }
}
