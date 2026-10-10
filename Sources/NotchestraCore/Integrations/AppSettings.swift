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

    public init(
        openWindowShortcut: HotKey = .defaultOpenWindow, openWindowShortcutEnabled: Bool = true,
        ignoredPaths: IgnoredPaths = .standard, agentSetup: FirstRunSetup.Progress? = nil
    ) {
        self.openWindowShortcut = openWindowShortcut
        self.openWindowShortcutEnabled = openWindowShortcutEnabled
        self.ignoredPaths = ignoredPaths
        self.agentSetup = agentSetup
    }

    /// The shortcut to register with the system, nil when it is off.
    public var activeOpenWindowShortcut: HotKey? {
        openWindowShortcutEnabled ? openWindowShortcut : nil
    }

    private enum CodingKeys: String, CodingKey {
        case openWindowShortcut, openWindowShortcutEnabled, ignoredPaths, agentSetup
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
