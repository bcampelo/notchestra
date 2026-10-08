/// A global keyboard shortcut: a physical key (macOS virtual key code, the same numbers as Carbon's
/// `kVK_*` constants) and modifiers. Pure value type: the app registers it with the system and converts
/// key events into it; naming, validation and the recorder decisions live here.
public struct HotKey: Sendable, Hashable {
    public struct Modifiers: OptionSet, Sendable, Hashable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }

        public static let control = Modifiers(rawValue: 1 << 0)
        public static let option = Modifiers(rawValue: 1 << 1)
        public static let shift = Modifiers(rawValue: 1 << 2)
        public static let command = Modifiers(rawValue: 1 << 3)

        /// In the order Apple menus draw them: ⌃⌥⇧⌘.
        static let ordered: [(Modifiers, String, String)] = [
            (.control, "⌃", "control"), (.option, "⌥", "option"), (.shift, "⇧", "shift"), (.command, "⌘", "command"),
        ]
    }

    public var keyCode: UInt16
    public var modifiers: Modifiers

    public init(keyCode: UInt16, modifiers: Modifiers) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    /// ⌥⌘N: opens the main window from any app.
    public static let defaultOpenWindow = HotKey(keyCode: KeyCode.n, modifiers: [.option, .command])

    // MARK: Display

    /// Name of the key on a US layout ("N", "F5", "Espaço"), nil for keys that cannot be a shortcut
    /// (modifiers alone, unknown codes).
    public var keyName: String? { Self.keyNames[keyCode] }

    /// "⌥⌘N".
    public var displayString: String {
        Modifiers.ordered.filter { modifiers.contains($0.0) }.map(\.1).joined() + (keyName ?? "?")
    }

    /// Modifier mask for Carbon's `RegisterEventHotKey` (`cmdKey`, `shiftKey`, `optionKey`, `controlKey`).
    public var carbonModifiers: UInt32 {
        var mask: UInt32 = 0
        if modifiers.contains(.command) { mask |= 1 << 8 }
        if modifiers.contains(.shift) { mask |= 1 << 9 }
        if modifiers.contains(.option) { mask |= 1 << 11 }
        if modifiers.contains(.control) { mask |= 1 << 12 }
        return mask
    }

    // MARK: Validation

    public enum Problem: Sendable, Equatable {
        /// Modifier keys alone, or a key without a name.
        case unsupportedKey
        /// A plain key (or with ⇧ only) would stop working in every app.
        case needsModifier
        /// ⌘ or ⇧⌘ with a common key: apps use those for their own menus.
        case tooCommon
        /// Used by macOS itself (switch apps, Spotlight, Mission Control, force quit...).
        case reserved

        public var message: String {
            switch self {
            case .unsupportedKey: "Essa tecla não pode ser usada num atalho. Escolha uma letra, número ou tecla de função."
            case .needsModifier: "Inclua ⌘, ⌥ ou ⌃ para o atalho não atrapalhar a digitação nos outros apps."
            case .tooCommon: "Atalhos só com ⌘ já são usados pelos apps. Inclua ⌥ ou ⌃."
            case .reserved: "Esse atalho é do macOS. Escolha outro."
            }
        }
    }

    /// Why this cannot be a global shortcut; nil when it can.
    public var problem: Problem? {
        guard keyName != nil else { return .unsupportedKey }
        let strong: Modifiers = [.command, .option, .control]
        if modifiers.isDisjoint(with: strong) {
            return KeyCode.functionKeys.contains(keyCode) ? nil : .needsModifier
        }
        if Self.reserved.contains(self) || (modifiers == .control && KeyCode.arrows.contains(keyCode)) {
            return .reserved
        }
        if modifiers.isSubset(of: [.command, .shift]), !KeyCode.functionKeys.contains(keyCode) {
            return .tooCommon
        }
        return nil
    }

    /// Shortcuts of macOS that are not caught by the other rules (they have ⌥ or ⌃).
    static let reserved: Set<HotKey> = [
        HotKey(keyCode: KeyCode.space, modifiers: [.control]),                  // previous input source
        HotKey(keyCode: KeyCode.space, modifiers: [.control, .option]),         // next input source
        HotKey(keyCode: KeyCode.space, modifiers: [.command, .option]),         // Finder search
        HotKey(keyCode: KeyCode.space, modifiers: [.control, .command]),        // emoji and symbols
        HotKey(keyCode: KeyCode.escape, modifiers: [.option, .command]),        // force quit
        HotKey(keyCode: KeyCode.q, modifiers: [.control, .command]),            // lock screen
        HotKey(keyCode: KeyCode.f, modifiers: [.control, .command]),            // full screen
        HotKey(keyCode: KeyCode.d, modifiers: [.option, .command]),             // show or hide the Dock
        HotKey(keyCode: KeyCode.h, modifiers: [.option, .command]),             // hide others
        HotKey(keyCode: KeyCode.m, modifiers: [.option, .command]),             // minimize all
        HotKey(keyCode: KeyCode.w, modifiers: [.option, .command]),             // close all
        HotKey(keyCode: KeyCode.tab, modifiers: [.control]),                    // next tab in most apps
    ]

    // MARK: Recording

    /// What a key press means while the shortcut field is recording.
    public enum RecordingResult: Sendable, Equatable {
        /// Esc without modifiers: stop recording, keep the old shortcut.
        case cancel
        /// The new shortcut.
        case accept(HotKey)
        /// Keep recording and explain why.
        case reject(Problem)
    }

    public static func record(keyCode: UInt16, modifiers: Modifiers) -> RecordingResult {
        if keyCode == KeyCode.escape, modifiers.isEmpty { return .cancel }
        let candidate = HotKey(keyCode: keyCode, modifiers: modifiers)
        if let problem = candidate.problem { return .reject(problem) }
        return .accept(candidate)
    }
}

// MARK: - Coding

/// `{"key": 45, "modifiers": ["option", "command"]}`, readable in settings.json.
extension HotKey: Codable {
    private enum CodingKeys: String, CodingKey {
        case key, modifiers
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        keyCode = try container.decode(UInt16.self, forKey: .key)
        let names = try container.decode([String].self, forKey: .modifiers)
        var modifiers: Modifiers = []
        for name in names {
            guard let match = Modifiers.ordered.first(where: { $0.2 == name }) else {
                throw DecodingError.dataCorruptedError(forKey: .modifiers, in: container, debugDescription: "Unknown modifier '\(name)'")
            }
            modifiers.insert(match.0)
        }
        self.modifiers = modifiers
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(keyCode, forKey: .key)
        try container.encode(Modifiers.ordered.filter { modifiers.contains($0.0) }.map(\.2), forKey: .modifiers)
    }
}

// MARK: - Key codes

/// macOS virtual key codes (ANSI layout positions, same values as `kVK_*`).
public enum KeyCode {
    public static let a: UInt16 = 0x00, s: UInt16 = 0x01, d: UInt16 = 0x02, f: UInt16 = 0x03, h: UInt16 = 0x04
    public static let k: UInt16 = 0x28, m: UInt16 = 0x2E, n: UInt16 = 0x2D, q: UInt16 = 0x0C, w: UInt16 = 0x0D
    public static let tab: UInt16 = 0x30, space: UInt16 = 0x31, escape: UInt16 = 0x35
    public static let `return`: UInt16 = 0x24, delete: UInt16 = 0x33
    public static let command: UInt16 = 0x37, shift: UInt16 = 0x38, option: UInt16 = 0x3A, control: UInt16 = 0x3B
    public static let leftArrow: UInt16 = 0x7B, rightArrow: UInt16 = 0x7C, downArrow: UInt16 = 0x7D, upArrow: UInt16 = 0x7E
    public static let f1: UInt16 = 0x7A, f19: UInt16 = 0x50

    static let arrows: Set<UInt16> = [leftArrow, rightArrow, downArrow, upArrow]

    /// F1...F20.
    static let functionKeys: Set<UInt16> = Set(functionKeyNames.keys)

    static let functionKeyNames: [UInt16: String] = [
        0x7A: "F1", 0x78: "F2", 0x63: "F3", 0x76: "F4", 0x60: "F5", 0x61: "F6", 0x62: "F7", 0x64: "F8",
        0x65: "F9", 0x6D: "F10", 0x67: "F11", 0x6F: "F12", 0x69: "F13", 0x6B: "F14", 0x71: "F15",
        0x6A: "F16", 0x40: "F17", 0x4F: "F18", 0x50: "F19", 0x5A: "F20",
    ]
}

extension HotKey {
    static let keyNames: [UInt16: String] = {
        var names: [UInt16: String] = [
            0x00: "A", 0x0B: "B", 0x08: "C", 0x02: "D", 0x0E: "E", 0x03: "F", 0x05: "G", 0x04: "H", 0x22: "I",
            0x26: "J", 0x28: "K", 0x25: "L", 0x2E: "M", 0x2D: "N", 0x1F: "O", 0x23: "P", 0x0C: "Q", 0x0F: "R",
            0x01: "S", 0x11: "T", 0x20: "U", 0x09: "V", 0x0D: "W", 0x07: "X", 0x10: "Y", 0x06: "Z",
            0x1D: "0", 0x12: "1", 0x13: "2", 0x14: "3", 0x15: "4", 0x17: "5", 0x16: "6", 0x1A: "7", 0x1C: "8", 0x19: "9",
            0x18: "=", 0x1B: "-", 0x1E: "]", 0x21: "[", 0x27: "'", 0x29: ";", 0x2A: "\\", 0x2B: ",", 0x2C: "/",
            0x2F: ".", 0x32: "`",
            KeyCode.space: "Espaço", KeyCode.return: "↩", KeyCode.tab: "⇥", KeyCode.delete: "⌫", KeyCode.escape: "⎋",
            0x75: "⌦", 0x73: "↖", 0x77: "↘", 0x74: "⇞", 0x79: "⇟",
            KeyCode.leftArrow: "←", KeyCode.rightArrow: "→", KeyCode.downArrow: "↓", KeyCode.upArrow: "↑",
        ]
        names.merge(KeyCode.functionKeyNames) { first, _ in first }
        return names
    }()
}
