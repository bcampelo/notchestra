import AppKit
import NotchestraCore

/// Colors and fonts of the terminal. Always dark, like Terminal and the Xcode console in dark mode,
/// so agent output reads the same in light and dark appearance.
@MainActor
enum TerminalStyle {
    static let background = NSColor(white: 0.11, alpha: 1)
    static let bar = NSColor(white: 0.145, alpha: 1)
    static let separator = NSColor(white: 1, alpha: 0.08)

    static let text = NSColor(white: 0.87, alpha: 1)
    static let secondary = NSColor(white: 0.55, alpha: 1)
    /// Commands after `$` (MASTER `text.secondary`, #A1A1AA).
    static let command = NSColor(srgbRed: 0.63, green: 0.63, blue: 0.67, alpha: 1)
    /// `$` before a command (MASTER `text.tertiary`, #8A8A94).
    static let commandPrompt = NSColor(srgbRed: 0.54, green: 0.54, blue: 0.58, alpha: 1)
    /// stderr and failures: a muted red that does not shout over the output.
    static let error = NSColor(srgbRed: 0.96, green: 0.49, blue: 0.46, alpha: 1)

    static let match = NSColor(srgbRed: 1, green: 0.84, blue: 0.2, alpha: 0.28)
    static let currentMatch = NSColor(srgbRed: 1, green: 0.84, blue: 0.2, alpha: 1)

    /// SF Mono.
    static let font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
    static let headerFont = NSFont.systemFont(ofSize: 11, weight: .semibold)

    // Interactive sessions (SwiftTerm).
    static let sessionFont = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
    static let caret = NSColor(white: 0.87, alpha: 0.85)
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
