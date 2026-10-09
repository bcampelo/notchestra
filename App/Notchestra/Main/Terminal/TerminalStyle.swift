import AppKit
import NotchestraCore
import SwiftUI

/// Colors and fonts of the terminal. Always dark, like Terminal and the Xcode console in dark mode,
/// so agent output reads the same in light and dark appearance.
@MainActor
enum TerminalStyle {
    /// MASTER `terminal` of the dark theme. The terminal views force the dark scheme on their content,
    /// so the window's scheme is passed explicitly: `background(for:)` gives the warm graphite of the
    /// light theme (`#1C1B19`, `JanelaClaro.dc.html`).
    static let background = NSColor(hex: Theme.Hex.terminalDark)
    /// Tab bar above the output (`Janela.dc.html`).
    static let bar = NSColor(hex: Theme.Hex.terminalBar)
    static let separator = NSColor(white: 1, alpha: 0.06)

    static func background(for scheme: ColorScheme) -> NSColor {
        NSColor(hex: scheme == .dark ? Theme.Hex.terminalDark : Theme.Hex.terminalLight)
    }

    static func bar(for scheme: ColorScheme) -> NSColor {
        NSColor(hex: scheme == .dark ? Theme.Hex.terminalBar : Theme.Hex.terminalBarLight)
    }

    /// The picked tab of the bar.
    static func tab(for scheme: ColorScheme) -> NSColor {
        NSColor(hex: scheme == .dark ? Theme.Hex.terminalTab : Theme.Hex.terminalTabLight)
    }

    /// Unpicked tab titles (`text.label` on the dark terminal, `#9A958A` on the warm one).
    static func label(for scheme: ColorScheme) -> NSColor {
        NSColor(hex: scheme == .dark ? 0x6E6E78 : Theme.Hex.terminalLabelLight)
    }

    static func ledOff(for scheme: ColorScheme) -> NSColor {
        NSColor(hex: scheme == .dark ? 0x3A3A42 : Theme.Hex.terminalLEDOffLight)
    }

    /// Terminal text (#C9C9D0).
    static let text = NSColor(hex: Theme.Hex.logText)
    /// Headers and timestamps (MASTER `text.tertiary`, #8A8A94).
    static let secondary = NSColor(hex: Theme.Hex.logTimestamp)
    /// Commands after `$` (MASTER `text.secondary`, #A1A1AA).
    static let command = NSColor(hex: Theme.Hex.logCommand)
    /// `$` before a command (MASTER `text.tertiary`, #8A8A94).
    static let commandPrompt = NSColor(hex: Theme.Hex.logTimestamp)
    /// stderr and failures (MASTER `danger` text in dark mode, #FF6B68).
    static let error = NSColor(hex: Theme.Hex.dangerTextDark)

    /// Search matches in the accent.
    static let match = NSColor(hex: Theme.Hex.accent, alpha: 0.28)
    static let currentMatch = NSColor(hex: Theme.Hex.accent)
    /// Text on the current match (MASTER text on the accent).
    static let onMatch = NSColor(hex: Theme.Hex.onAccent)

    /// SF Mono.
    static let font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
    static let headerFont = NSFont.systemFont(ofSize: 11, weight: .semibold)

    // Interactive sessions (SwiftTerm).
    static let sessionFont = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
    static let caret = NSColor(hex: Theme.Hex.logText, alpha: 0.85)
    static let selection = NSColor(white: 1, alpha: 0.22)

    /// Color of the symbol that starts a tool or command line (`✎ `, `• `, `$ `), as in the stage
    /// canvas: the agent's channel for tools, grey for the shell prompt. Nil leaves the line as is.
    static func symbolColor(for kind: TerminalLine.Kind, channel: NSColor?) -> NSColor? {
        switch kind {
        case .tool: channel
        case .command: commandPrompt
        default: nil
        }
    }

    static func attributes(for kind: TerminalLine.Kind) -> [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 2
        switch kind {
        case .stdout, .prompt, .tool:
            return [.font: font, .foregroundColor: text, .paragraphStyle: paragraph]
        case .command:
            return [.font: font, .foregroundColor: command, .paragraphStyle: paragraph]
        case .stderr, .error:
            return [.font: font, .foregroundColor: error, .paragraphStyle: paragraph]
        case .failure:
            return [.font: NSFont.monospacedSystemFont(ofSize: 12, weight: .semibold), .foregroundColor: error, .paragraphStyle: paragraph]
        case .header:
            paragraph.paragraphSpacingBefore = 10
            paragraph.paragraphSpacing = 4
            return [.font: headerFont, .foregroundColor: secondary, .paragraphStyle: paragraph, .kern: 0.3]
        }
    }
}
