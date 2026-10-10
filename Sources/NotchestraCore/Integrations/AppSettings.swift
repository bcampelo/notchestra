import Foundation

/// App preferences in `settings.json`. Missing keys take their default, so older files keep working.
public struct AppSettings: Sendable, Equatable, Codable {
    /// Global shortcut that opens the main window from any app.
    public var openWindowShortcut: HotKey
    public var openWindowShortcutEnabled: Bool
    /// Tool folders (`.claude-flow/`) the reviewer guard does not check and the runs do not commit.
    public var ignoredPaths: IgnoredPaths
    /// First use assistant (`FirstRunSetup`). Nil for users from before it existed.
    public var agentSetup: FirstRunSetup.Progress?
    /// Opens the pull request by itself when an orchestra ends with merged tasks (gh ready). Off
    /// by default: nothing is pushed without the user asking.
    public var autoOpenPullRequest: Bool
    /// Test command typed per project folder (`TestCommand.configured`). Projects without one use
    /// the detected command.
    public var testCommands: [String: String]

    public init(
        openWindowShortcut: HotKey = .defaultOpenWindow, openWindowShortcutEnabled: Bool = true,
        ignoredPaths: IgnoredPaths = .standard, agentSetup: FirstRunSetup.Progress? = nil,
        autoOpenPullRequest: Bool = false, testCommands: [String: String] = [:]
    ) {
        self.openWindowShortcut = openWindowShortcut
        self.openWindowShortcutEnabled = openWindowShortcutEnabled
        self.ignoredPaths = ignoredPaths
        self.agentSetup = agentSetup
        self.autoOpenPullRequest = autoOpenPullRequest
        self.testCommands = testCommands
    }

    /// The command typed for `project` (a folder path), nil when none.
    public func testCommand(for project: String) -> String? {
        let line = testCommands[Self.key(project)]?.trimmingCharacters(in: .whitespacesAndNewlines)
        return line?.isEmpty == false ? line : nil
    }

    /// Saves (or, with an empty line, removes) the command typed for `project`.
    public mutating func setTestCommand(_ line: String?, for project: String) {
        let trimmed = line?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        testCommands[Self.key(project)] = trimmed.isEmpty ? nil : trimmed
    }

    private static func key(_ project: String) -> String {
        NotchestraPaths.resolve(project).standardizedFileURL.path
    }

    /// The shortcut to register with the system, nil when it is off.
    public var activeOpenWindowShortcut: HotKey? {
        openWindowShortcutEnabled ? openWindowShortcut : nil
    }

    private enum CodingKeys: String, CodingKey {
        case openWindowShortcut, openWindowShortcutEnabled, ignoredPaths, agentSetup, autoOpenPullRequest, testCommands
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = AppSettings()
        // An invalid saved shortcut (edited by hand) falls back to the default instead of failing.
        let shortcut: HotKey? = try? container.decodeIfPresent(HotKey.self, forKey: .openWindowShortcut)
        openWindowShortcut = shortcut.flatMap { $0.problem == nil ? $0 : nil } ?? defaults.openWindowShortcut
        let enabled: Bool? = try? container.decodeIfPresent(Bool.self, forKey: .openWindowShortcutEnabled)
        openWindowShortcutEnabled = enabled ?? defaults.openWindowShortcutEnabled
        // Missing means the default list; an empty list saved by the user stays empty.
        let ignored: IgnoredPaths? = try? container.decodeIfPresent(IgnoredPaths.self, forKey: .ignoredPaths)
        ignoredPaths = ignored ?? defaults.ignoredPaths
        agentSetup = try? container.decodeIfPresent(FirstRunSetup.Progress.self, forKey: .agentSetup)
        autoOpenPullRequest = ((try? container.decodeIfPresent(Bool.self, forKey: .autoOpenPullRequest)) ?? nil) ?? false
        testCommands = ((try? container.decodeIfPresent([String: String].self, forKey: .testCommands)) ?? nil) ?? [:]
    }

    // MARK: Disk

    public static var defaultURL: URL {
        NotchestraPaths.applicationSupport.appendingPathComponent("settings.json")
    }

    /// Defaults when the file does not exist or cannot be read: a broken preference is not worth an error.
    public static func load(from url: URL = defaultURL) -> AppSettings {
        guard let data = try? Data(contentsOf: url) else { return AppSettings() }
        return (try? JSONFiles.decoder().decode(AppSettings.self, from: data)) ?? AppSettings()
    }

    public func save(to url: URL = defaultURL) throws {
        try JSONFiles.write(self, to: url)
    }
}
