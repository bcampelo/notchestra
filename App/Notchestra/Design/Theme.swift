import AppKit
import NotchestraCore
import SwiftUI

/// Tokens of docs/design/MASTER.md, the single source of colors, type, radii and spacing.
/// Colors follow the appearance: graphite in dark mode, console beige in light mode. They resolve
/// with the SwiftUI color scheme, so `.environment(\.colorScheme, …)` works like the window
/// appearance. Motion is in `Theme+Motion.swift`, the numbers in `NotchestraCore.Motion`.
enum Theme {
    /// The MASTER values, for colors drawn by AppKit (the terminal) and SwiftUI alike.
    enum Hex {
        static let terminalDark: UInt32 = 0x0C0C0E
        static let terminalLight: UInt32 = 0x1C1B19
        /// Tab bar above the terminal output (`Janela.dc.html`), and the picked tab.
        static let terminalBar: UInt32 = 0x121215
        static let terminalBarLight: UInt32 = 0x22211E
        static let terminalTab: UInt32 = 0x1D1D23
        static let terminalTabLight: UInt32 = 0x2E2C28
        /// Terminal text on the warm graphite of the light theme (`JanelaClaro.dc.html`).
        static let logTextLight: UInt32 = 0xDCD7CC
        /// Unpicked tab titles and unlit LEDs on the light theme's terminal.
        static let terminalLabelLight: UInt32 = 0x9A958A
        static let terminalLEDOffLight: UInt32 = 0x4A4740
        static let controlDark: UInt32 = 0x26262D
        static let accent: UInt32 = 0xF5A524
        static let onAccent: UInt32 = 0x1A1205
        static let success: UInt32 = 0x34C77B
        static let successTextDark: UInt32 = 0x3FD487
        static let danger: UInt32 = 0xF0524F
        static let dangerTextDark: UInt32 = 0xFF6B68
        static let idle: UInt32 = 0x5A5A63
        static let logText: UInt32 = 0xC9C9D0
        /// `text.secondary` of the dark theme.
        static let logCommand: UInt32 = 0xA1A1AA
        /// `text.tertiary` of the dark theme.
        static let logTimestamp: UInt32 = 0x8A8A94
    }

    // MARK: Surfaces

    /// The terminal is always dark, also in the light theme.
    static let terminal = Color(light: Hex.terminalLight, dark: Hex.terminalDark)

    /// `terminal` for an explicit scheme, for views that force the dark scheme on their content
    /// (the log boxes) but keep the terminal of the window's theme.
    static func terminal(for scheme: ColorScheme) -> Color {
        Color(hex: scheme == .dark ? Hex.terminalDark : Hex.terminalLight)
    }

    static let window = Color(light: 0xF4F1EA, dark: 0x111114)
    static let list = Color(light: 0xEFEBE3, dark: 0x131317)
    static let sidebar = Color(light: 0xEBE7DD, dark: 0x17171B)
    static let panel = Color(light: 0xFBFAF6, dark: 0x1D1D23)
    /// Cards of the main window (`Janela.dc.html`): the sidebar graphite in dark mode, `panel` in light mode.
    static let card = Color(light: 0xFBFAF6, dark: 0x17171B)
    static let control = Color(light: 0xE2DDD1, dark: Hex.controlDark)
    /// A box inside a card (a decision on a tile, a waiting pill): `panel` on the dark card, the
    /// window beige on the light one (`Palco.dc.html`).
    static let inset = Color(light: 0xF4F1EA, dark: 0x1D1D23)
    /// Text fields and editors: the list color in dark mode, `panel` in light mode.
    static let field = Color(light: 0xFFFEFB, dark: 0x16161A)
    /// White 7% in dark mode, `#281E14` 11% in light mode.
    static let hairline = Color(dynamic: NSColor(hex: 0x281E14, alpha: 0.11), dark: NSColor(white: 1, alpha: 0.07))
    /// Border of the terminal panel: white 7% on graphite, `#281E14` 20% on beige.
    static let terminalBorder = Color(dynamic: NSColor(hex: 0x281E14, alpha: 0.2), dark: NSColor(white: 1, alpha: 0.07))
    /// Border of secondary buttons and chips: white 10% in dark mode, `#281E14` 14% in light mode.
    static let buttonBorder = Color(dynamic: NSColor(hex: 0x281E14, alpha: 0.14), dark: NSColor(white: 1, alpha: 0.10))
    /// Selected row in the sidebar: the accent at 10% (dark) or 18% (light).
    static let selection = Color(dynamic: NSColor(hex: Hex.accent, alpha: 0.18), dark: NSColor(hex: Hex.accent, alpha: 0.10))

    // MARK: Text

    static let textPrimary = Color(light: 0x1A1A1C, dark: 0xECECEF)
    static let textSecondary = Color(light: 0x3A3833, dark: Hex.logCommand)
    static let textTertiary = Color(light: 0x6B675F, dark: Hex.logTimestamp)
    static let textLabel = Color(light: 0x8A867E, dark: 0x6E6E78)

    // MARK: Accent and states

    /// Active, running, main button.
    static let accent = Color(hex: Hex.accent)
    /// Text on the accent.
    static let onAccent = Color(hex: Hex.onAccent)
    /// Amber text: the accent in dark mode, `accent.text.light` in light mode.
    static let accentText = Color(light: 0xA35F00, dark: Hex.accent)
    static let success = Color(hex: Hex.success)
    static let successText = Color(light: 0x1F8F55, dark: Hex.successTextDark)
    static let danger = Color(hex: Hex.danger)
    static let dangerText = Color(light: 0xC2292E, dark: Hex.dangerTextDark)
    /// Stopped, cancelled.
    static let idle = Color(hex: Hex.idle)
    /// Unlit LED.
    static let ledOff = Color(light: 0xCFC8B9, dark: 0x3A3A42)
    /// Unlit meter segments and pips.
    static let track = Color(light: 0xE2DDD1, dark: 0x2A2A31)

    // MARK: Terminal content (always on the dark terminal)

    static let logText = Color(hex: Hex.logText)
    static let logDim = Color(hex: Hex.idle)
    static let logCommand = Color(hex: Hex.logCommand)
    static let logTimestamp = Color(hex: Hex.logTimestamp)
    static let logError = Color(hex: Hex.dangerTextDark)
    static let logSuccess = Color(hex: Hex.successTextDark)

    // MARK: Channels

    /// The channel color itself: LED, meter, borders.
    static func channel(_ channel: AgentChannel) -> Color { Color(hex: channel.hex) }

    /// Text in the channel color: darker on the light theme ("Texto no claro").
    static func channelText(_ channel: AgentChannel) -> Color { Color(light: channel.lightText, dark: channel.hex) }

    static func channel(of agent: AgentDefinition) -> Color { channel(AgentChannel.of(agent)) }

    static func channel(agentId: String, catalog: AgentCatalog?) -> Color {
        channel(AgentChannel.of(agentId: agentId, in: catalog))
    }

    static func channelText(agentId: String, catalog: AgentCatalog?) -> Color {
        channelText(AgentChannel.of(agentId: agentId, in: catalog))
    }

    // MARK: Type

    /// Screen title: 25 pt bold, tracking −0.02 em.
    static let titleFont = Font.system(size: 25, weight: .bold)
    static let titleTracking: CGFloat = -0.02 * 25
    /// Section title: 17 pt bold.
    static let sectionFont = Font.system(size: 17, weight: .bold)
    /// Body: 13 pt, line height 1.5.
    static let bodyFont = Font.system(size: 13)
    static let bodyLineSpacing: CGFloat = 13 * 0.5 - 2.5
    /// Silk-screened label: 10.5 pt semibold, upper case, tracking +0.14 em, `textLabel`.
    static let labelFont = Font.system(size: 10.5, weight: .semibold)
    static let labelTracking: CGFloat = 10.5 * 0.14
    /// State pill: 11 pt semibold, upper case.
    static let pillFont = Font.system(size: 11, weight: .semibold)
    static let pillTracking: CGFloat = 11 * 0.08
    /// Numbers, times and paths.
    static let mono = Font.system(size: 11, design: .monospaced)
    static let monoBody = Font.system(size: 12, design: .monospaced)
    static let logFont = Font.system(size: 11.5, design: .monospaced)

    // MARK: Shape and space

    enum Radius {
        /// Buttons, fields, segmented controls (9 to 10 pt).
        static let control: CGFloat = 9
        /// Rows and cards (12 to 14 pt).
        static let card: CGFloat = 12
        static let tile: CGFloat = 14
        /// Large panels.
        static let panel: CGFloat = 16
        /// The island (28 to 30 pt).
        static let island: CGFloat = 28
    }

    enum Spacing {
        /// The 8 pt grid.
        static let unit: CGFloat = 8
        /// Panel padding (14 to 18 pt).
        static let panelPadding: CGFloat = 16
        /// Gap between panels (12 to 16 pt).
        static let panelGap: CGFloat = 12
    }
}

extension Color {
    /// sRGB from `0xRRGGBB`.
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xff) / 255, green: Double((hex >> 8) & 0xff) / 255,
                  blue: Double(hex & 0xff) / 255, opacity: opacity)
    }

    /// One color per appearance, resolved by SwiftUI with the current color scheme.
    init(light: UInt32, dark: UInt32) {
        self.init(dynamic: NSColor(hex: light), dark: NSColor(hex: dark))
    }

    init(dynamic light: NSColor, dark: NSColor) {
        self.init(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
        })
    }
}

extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255,
                  blue: CGFloat(hex & 0xff) / 255, alpha: alpha)
    }

    /// `0xRRGGBB` of a color in sRGB, for agents.json.
    var hexValue: UInt32? {
        guard let rgb = usingColorSpace(.sRGB) else { return nil }
        func byte(_ value: CGFloat) -> UInt32 { UInt32((min(1, max(0, value)) * 255).rounded()) }
        return byte(rgb.redComponent) << 16 | byte(rgb.greenComponent) << 8 | byte(rgb.blueComponent)
    }
}

