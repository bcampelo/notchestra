import NotchestraCore
import SwiftUI

/// Colors and type of the stage, from docs/design/MASTER.md and the `Palco.dc.html` canvas.
/// Local to the stage until the app-wide theme (Fase 3.4, passo 3) replaces it.
enum StageStyle {
    static let accent = Color(hex: 0xF5A524)
    static let onAccent = Color(hex: 0x1A1205)
    static let success = Color(hex: 0x34C77B)
    static let danger = Color(hex: 0xF0524F)
    static let idle = Color(hex: 0x5A5A63)
    /// The log is always dark, like the terminal.
    static let terminal = Color(hex: 0x0C0C0E)
    static let terminalLight = Color(hex: 0x1C1B19)
    static let logText = Color(hex: 0xC9C9D0)
    static let logDim = Color(hex: 0x5A5A63)
    static let logCommand = Color(hex: 0xA1A1AA)
    static let logError = Color(hex: 0xFF6B68)
    static let logSuccess = Color(hex: 0x3FD487)

    static func panel(_ scheme: ColorScheme) -> Color { scheme == .dark ? Color(hex: 0x1D1D23) : Color(hex: 0xFBFAF6) }
    static func control(_ scheme: ColorScheme) -> Color { scheme == .dark ? Color(hex: 0x26262D) : Color(hex: 0xE2DDD1) }
    static func hairline(_ scheme: ColorScheme) -> Color { scheme == .dark ? Color.white.opacity(0.07) : Color(hex: 0x281E14).opacity(0.11) }
    static func label(_ scheme: ColorScheme) -> Color { scheme == .dark ? Color(hex: 0x6E6E78) : Color(hex: 0x8A867E) }
    static func tertiary(_ scheme: ColorScheme) -> Color { scheme == .dark ? Color(hex: 0x8A8A94) : Color(hex: 0x6B675F) }
    static func secondary(_ scheme: ColorScheme) -> Color { scheme == .dark ? Color(hex: 0xA1A1AA) : Color(hex: 0x3A3833) }
    static func primary(_ scheme: ColorScheme) -> Color { scheme == .dark ? Color(hex: 0xECECEF) : Color(hex: 0x1A1A1C) }
    static func ledOff(_ scheme: ColorScheme) -> Color { scheme == .dark ? Color(hex: 0x3A3A42) : Color(hex: 0xCFC8B9) }
    /// Unlit meter segments and pips.
    static func track(_ scheme: ColorScheme) -> Color { scheme == .dark ? Color(hex: 0x2A2A31) : Color(hex: 0xE2DDD1) }
    static func accentText(_ scheme: ColorScheme) -> Color { scheme == .dark ? accent : Color(hex: 0xA35F00) }
    static func successText(_ scheme: ColorScheme) -> Color { scheme == .dark ? Color(hex: 0x3FD487) : Color(hex: 0x1F8F55) }
    static func dangerText(_ scheme: ColorScheme) -> Color { scheme == .dark ? Color(hex: 0xFF6B68) : Color(hex: 0xC2292E) }

    /// Silk-screened label: 10.5 pt semibold, upper case, tracking +0.14 em.
    static let labelFont = Font.system(size: 10.5, weight: .semibold)
    static let labelTracking: CGFloat = 10.5 * 0.14
    static let mono = Font.system(size: 11, design: .monospaced)
    static let logFont = Font.system(size: 11.5, design: .monospaced)

    /// "03:12", "1:02:40".
    static func clock(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds))
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%02d:%02d", m, s)
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xff) / 255, green: Double((hex >> 8) & 0xff) / 255, blue: Double(hex & 0xff) / 255)
    }
}

/// Silk-screened label of the MASTER (`T3 · TESTES`, `PROGRESSO`).
struct StageLabel: View {
    let text: String
    var color: Color?

    @Environment(\.colorScheme) private var scheme

    init(_ text: String, color: Color? = nil) {
        self.text = text
        self.color = color
    }

    var body: some View {
        Text(text.uppercased())
            .font(StageStyle.labelFont)
            .tracking(StageStyle.labelTracking)
            .foregroundStyle(color ?? StageStyle.label(scheme))
            .lineLimit(1)
    }
}

/// Status pill: full radius, 10.5 pt semibold upper case, tinted background.
struct StagePill: View {
    let text: String
    let color: Color
    var background: Color?
    var dot = false

    var body: some View {
        HStack(spacing: 6) {
            if dot {
                Circle().fill(color).frame(width: 6, height: 6).shadow(color: color, radius: 4)
            }
            Text(text.uppercased())
                .font(.system(size: 10.5, weight: .semibold))
                .tracking(10.5 * 0.08)
                .lineLimit(1)
        }
        .foregroundStyle(color)
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(background ?? color.opacity(0.13), in: Capsule())
        .fixedSize()
    }
}

/// LED of the MASTER: 8 pt, lit with a glow, unlit without.
struct StageLED: View {
    let color: Color
    var isOn = true
    var size: CGFloat = 8

    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Circle()
            .fill(isOn ? color : StageStyle.ledOff(scheme))
            .frame(width: size, height: size)
            .shadow(color: isOn ? color.opacity(0.9) : .clear, radius: 5)
            .accessibilityHidden(true)
    }
}
