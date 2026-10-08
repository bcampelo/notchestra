import Foundation

/// Rebuilds the lines the user submitted in a session from the bytes typed into the terminal, so
/// "Mandar para revisão" can suggest the task. Approximate on purpose: the agent's own line editor
/// (history, cursor keys) is not replayed. Escape sequences are skipped, Backspace erases, Ctrl-U and
/// Ctrl-C clear the line, Return submits, Ctrl-J (newline) and pasted newlines stay in the line.
/// Pasted text (bracketed paste) counts as typed.
public struct TypedInput: Sendable, Equatable {
    public static let limit = 50

    /// Submitted lines, oldest first, at most `limit`.
    public private(set) var submitted: [String] = []
    private var line: [UInt8] = []
    private var escape: Escape = .none
    private var csi: [UInt8] = []
    private var inPaste = false

    private enum Escape: Sendable, Equatable {
        case none, start, csi, ss3
    }

    public init() {}

    public mutating func feed<S: Sequence>(_ bytes: S) where S.Element == UInt8 {
        for byte in bytes { feed(byte) }
    }

    public mutating func feed(_ text: String) {
        feed(Array(text.utf8))
    }

    private mutating func feed(_ byte: UInt8) {
        switch escape {
        case .start:
            switch byte {
            case 0x5B: escape = .csi; csi = [] // [
            case 0x4F: escape = .ss3 // O
            default: escape = .none // Alt+key
            }
            return
        case .ss3:
            escape = .none
            return
        case .csi:
            if (0x40...0x7E).contains(byte) {
                escape = .none
                if byte == 0x7E { // ~
                    let code = String(decoding: csi, as: UTF8.self)
                    if code == "200" { inPaste = true }
                    if code == "201" { inPaste = false }
                }
            } else {
                csi.append(byte)
            }
            return
        case .none:
            break
        }

        switch byte {
        case 0x1B:
            escape = .start
        case 0x0D:
            if inPaste { line.append(0x0A) } else { submit() }
        case 0x0A:
            line.append(0x0A)
        case 0x7F, 0x08:
            eraseCharacter()
        case 0x15, 0x03:
            line.removeAll()
        case 0x09:
            if inPaste { line.append(byte) }
        case 0x00..<0x20:
            break
        default:
            line.append(byte)
        }
    }

    private mutating func eraseCharacter() {
        // Drops UTF-8 continuation bytes, then the lead byte.
        while let last = line.last, last & 0xC0 == 0x80 { line.removeLast() }
        if !line.isEmpty { line.removeLast() }
    }

    private mutating func submit() {
        let text = String(decoding: line, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        line.removeAll()
        guard !text.isEmpty else { return }
        submitted.append(text)
        if submitted.count > Self.limit { submitted.removeFirst(submitted.count - Self.limit) }
    }

    /// Requests to the agent: submitted lines without slash commands (`/exit`, `/model`) and
    /// one-word answers to its questions ("y", "1", "ok").
    public var prompts: [String] {
        submitted.filter { !$0.hasPrefix("/") && $0.contains(" ") }
    }

    /// Suggested task for the review: the requests made in the session, one paragraph each.
    public var suggestedTask: String {
        prompts.joined(separator: "\n\n")
    }
}
