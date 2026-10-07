import Foundation

/// Standard locations on disk.
public enum NotchestraPaths {
    /// `~/Library/Application Support/Notchestra/`
    public static var applicationSupport: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("Notchestra", isDirectory: true)
    }

    /// `~/Library/Application Support/Notchestra/runs/`
    public static var runs: URL {
        applicationSupport.appendingPathComponent("runs", isDirectory: true)
    }

    /// Expands `~` and makes relative paths absolute against `base` (current directory by default).
    public static func resolve(_ path: String, relativeTo base: URL? = nil) -> URL {
        let expanded = (path as NSString).expandingTildeInPath
        if expanded.hasPrefix("/") { return URL(fileURLWithPath: expanded).standardizedFileURL }
        let root = base ?? URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        return root.appendingPathComponent(expanded).standardizedFileURL
    }
}
