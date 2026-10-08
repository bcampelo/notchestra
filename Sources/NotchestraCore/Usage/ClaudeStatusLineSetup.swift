import CryptoKit
import Foundation

/// Turns the Notchestra status line on and off in Claude Code's `settings.json`.
///
/// Rules: show what will change before writing (`plan`), never overwrite a status line the user
/// already has (the script chains it: runs it and prints its output), back up the file before every
/// write, and refuse to write if the file changed after the plan was shown.
public struct ClaudeStatusLineSetup: Sendable {
    public let settingsFile: URL
    public let scriptFile: URL
    public let usageFile: URL
    /// Remembers the status line that was there before, to chain it and to put it back on disable.
    public let stateFile: URL
    public let backupDirectory: URL

    public init(
        settingsFile: URL = Self.defaultSettingsFile,
        scriptFile: URL = NotchestraPaths.applicationSupport.appendingPathComponent("bin/claude-statusline.sh"),
        usageFile: URL = NotchestraPaths.usage.appendingPathComponent("claude.json"),
        stateFile: URL = NotchestraPaths.usage.appendingPathComponent("claude-statusline-setup.json"),
        backupDirectory: URL = NotchestraPaths.applicationSupport.appendingPathComponent("backups", isDirectory: true)
    ) {
        self.settingsFile = settingsFile
        self.scriptFile = scriptFile
        self.usageFile = usageFile
        self.stateFile = stateFile
        self.backupDirectory = backupDirectory
    }

    /// `$CLAUDE_CONFIG_DIR/settings.json`, or `~/.claude/settings.json`.
    public static var defaultSettingsFile: URL {
        if let dir = ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"], !dir.isEmpty {
            return URL(fileURLWithPath: (dir as NSString).expandingTildeInPath).appendingPathComponent("settings.json")
        }
        return URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".claude/settings.json")
    }

    /// The command written to `statusLine.command` (quoted: the path has a space).
    public var command: String { ClaudeStatusLine.quoted(scriptFile.path) }

    public enum Status: Sendable, Equatable {
        case disabled
        /// On. `chained` is the previous status line command the script runs, if any.
        case enabled(chained: String?)
        /// `settings.json` could not be read as a JSON object.
        case invalidSettings(String)
    }

    public func status() -> Status {
        let root: [String: Any]
        do {
            root = try readSettings().root
        } catch {
            return .invalidSettings(error.description)
        }
        guard isOurs(root["statusLine"]) else { return .disabled }
        return .enabled(chained: savedPrevious().flatMap(Self.commandOf))
    }

    public var isEnabled: Bool {
        if case .enabled = status() { true } else { false }
    }

    // MARK: - Plan

    /// What `enable` will do, to show before doing it.
    public struct Plan: Sendable, Equatable, Identifiable {
        public let settingsFile: URL
        /// The file does not exist yet and will be created.
        public let createsSettingsFile: Bool
        /// Current `statusLine` value (pretty JSON), nil when there is none.
        public let currentStatusLine: String?
        /// `statusLine` value after enabling (pretty JSON).
        public let newStatusLine: String
        /// Command of the existing status line the script will run and whose output it will show.
        public let chainedCommand: String?
        /// Where the copy of `settings.json` goes. Nil when the file does not exist.
        public let backupFile: URL?
        public let scriptFile: URL
        /// The settings are rewritten with sorted keys (the content stays the same).
        public let reformatsFile: Bool
        /// SHA-256 of the file when the plan was made; `enable` refuses if it changed.
        let fingerprint: String?
        let previousStatusLine: JSONValue?

        public var id: String { (fingerprint ?? "new") + newStatusLine }
    }

    public func plan(now: Date = Date()) throws(ClaudeStatusLineError) -> Plan {
        let settings = try readSettings()
        let current = settings.root["statusLine"]
        var previous: JSONValue?
        if isOurs(current) {
            previous = savedPrevious() // Re-enabling keeps what it chained the first time.
        } else if let current {
            guard let object = current as? [String: Any] else { throw .unsupportedStatusLine("not an object") }
            let type = object["type"] as? String ?? "command"
            guard type == "command", Self.commandOf(JSONValue(object)) != nil else { throw .unsupportedStatusLine(type) }
            previous = JSONValue(object)
        }
        let new = newStatusLine(previous: previous)
        let pretty = settings.data.flatMap { try? Self.encode(JSONSerialization.jsonObject(with: $0)) }
        return Plan(
            settingsFile: settingsFile,
            createsSettingsFile: settings.data == nil,
            currentStatusLine: current.map { Self.prettyFragment($0) },
            newStatusLine: Self.prettyFragment(new),
            chainedCommand: previous.flatMap(Self.commandOf),
            backupFile: settings.data == nil ? nil : backupDirectory.appendingPathComponent("claude-settings-\(Self.stamp(now)).json"),
            scriptFile: scriptFile,
            reformatsFile: settings.data.map { pretty.map { Data($0.utf8) + Data("\n".utf8) } != $0 } ?? false,
            fingerprint: settings.data.map(Self.digest),
            previousStatusLine: previous
        )
    }

    // MARK: - Enable and disable

    /// Applies a plan: backup, script, then `settings.json`.
    public func enable(_ plan: Plan) throws(ClaudeStatusLineError) {
        var settings = try readSettings()
        guard settings.data.map(Self.digest) == plan.fingerprint else { throw .changedSinceReview }
        let fm = FileManager.default
        do {
            if let data = settings.data, let backup = plan.backupFile {
                try fm.createDirectory(at: backup.deletingLastPathComponent(), withIntermediateDirectories: true)
                try data.write(to: backup, options: .withoutOverwriting)
            }
            try fm.createDirectory(at: stateFile.deletingLastPathComponent(), withIntermediateDirectories: true)
            let state: [String: Any] = ["previousStatusLine": plan.previousStatusLine?.object ?? NSNull()]
            try JSONSerialization.data(withJSONObject: state, options: [.prettyPrinted, .sortedKeys]).write(to: stateFile, options: .atomic)
            try fm.createDirectory(at: scriptFile.deletingLastPathComponent(), withIntermediateDirectories: true)
            let script = ClaudeStatusLine.script(usageFile: usageFile, previousCommand: plan.chainedCommand)
            try Data(script.utf8).write(to: scriptFile, options: .atomic)
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptFile.path)
        } catch {
            throw .unwritable(path: settingsFile.path, reason: error.localizedDescription)
        }
        settings.root["statusLine"] = newStatusLine(previous: plan.previousStatusLine).object
        try write(settings.root)
    }

    /// Puts the previous status line back (or removes it), after a backup. Keeps the saved limits.
    /// Returns the backup file, if one was written.
    @discardableResult
    public func disable(now: Date = Date()) throws(ClaudeStatusLineError) -> URL? {
        var settings = try readSettings()
        guard isOurs(settings.root["statusLine"]) else { return nil }
        var backup: URL?
        if let data = settings.data {
            let url = backupDirectory.appendingPathComponent("claude-settings-\(Self.stamp(now)).json")
            do {
                try FileManager.default.createDirectory(at: backupDirectory, withIntermediateDirectories: true)
                try data.write(to: url, options: .withoutOverwriting)
            } catch {
                throw .unwritable(path: url.path, reason: error.localizedDescription)
            }
            backup = url
        }
        if let previous = savedPrevious() {
            settings.root["statusLine"] = previous.object
        } else {
            settings.root.removeValue(forKey: "statusLine")
        }
        try write(settings.root)
        try? FileManager.default.removeItem(at: stateFile)
        try? FileManager.default.removeItem(at: scriptFile)
        return backup
    }

    // MARK: - Helpers

    private struct Settings {
        var root: [String: Any]
        /// Raw bytes; nil when the file does not exist.
        let data: Data?
    }

    private func readSettings() throws(ClaudeStatusLineError) -> Settings {
        guard FileManager.default.fileExists(atPath: settingsFile.path) else { return Settings(root: [:], data: nil) }
        let data: Data
        do {
            data = try Data(contentsOf: settingsFile)
        } catch {
            throw .invalidSettings(path: settingsFile.path, reason: error.localizedDescription)
        }
        if data.allSatisfy({ [0x20, 0x0A, 0x0D, 0x09].contains($0) }) { return Settings(root: [:], data: data) }
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw .invalidSettings(path: settingsFile.path, reason: "not a JSON object")
        }
        return Settings(root: root, data: data)
    }

    private func write(_ root: [String: Any]) throws(ClaudeStatusLineError) {
        do {
            try FileManager.default.createDirectory(at: settingsFile.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data((Self.encode(root) + "\n").utf8).write(to: settingsFile, options: .atomic)
        } catch {
            throw .unwritable(path: settingsFile.path, reason: error.localizedDescription)
        }
    }

    private func newStatusLine(previous: JSONValue?) -> JSONValue {
        var object = previous?.object as? [String: Any] ?? [:]
        object["type"] = "command"
        object["command"] = command
        return JSONValue(object)
    }

    private func isOurs(_ statusLine: Any?) -> Bool {
        guard let command = (statusLine as? [String: Any])?["command"] as? String else { return false }
        return command.contains(scriptFile.path)
    }

    private func savedPrevious() -> JSONValue? {
        guard let data = try? Data(contentsOf: stateFile),
              let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let previous = root["previousStatusLine"] as? [String: Any] else { return nil }
        return JSONValue(previous)
    }

    private static func commandOf(_ value: JSONValue) -> String? {
        guard let command = (value.object as? [String: Any])?["command"] as? String,
              !command.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        return command
    }

    private static func encode(_ object: Any) throws -> String {
        let data = try JSONSerialization.data(
            withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes, .fragmentsAllowed]
        )
        return String(decoding: data, as: UTF8.self)
    }

    private static func prettyFragment(_ value: Any) -> String {
        let object = (value as? JSONValue)?.object ?? value
        return (try? encode(object)) ?? String(describing: object)
    }

    private static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private static func stamp(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter.string(from: date)
    }
}

/// A JSON value from `JSONSerialization`, wrapped to be `Sendable` and comparable.
struct JSONValue: @unchecked Sendable, Equatable {
    let object: Any

    init(_ object: Any) { self.object = object }

    static func == (lhs: JSONValue, rhs: JSONValue) -> Bool {
        (lhs.object as? NSObject)?.isEqual(rhs.object) ?? false
    }
}

public enum ClaudeStatusLineError: Error, Sendable, Equatable, CustomStringConvertible {
    case invalidSettings(path: String, reason: String)
    /// The current status line is not a command (or has no command), so it cannot be chained.
    case unsupportedStatusLine(String)
    /// `settings.json` changed after the plan was shown.
    case changedSinceReview
    case unwritable(path: String, reason: String)

    public var description: String {
        switch self {
        case .invalidSettings(let path, let reason): "Could not read \(path): \(reason)."
        case .unsupportedStatusLine(let type): "The current status line cannot be chained (type: \(type))."
        case .changedSinceReview: "The settings file changed after the changes were shown. Review them again."
        case .unwritable(let path, let reason): "Could not write \(path): \(reason)."
        }
    }
}
