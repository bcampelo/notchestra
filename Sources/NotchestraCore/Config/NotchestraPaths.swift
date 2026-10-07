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

    /// Expands `~`, makes relative paths absolute against `base` (current directory by default)
    /// and resolves symlinks when the path exists (`/var` → `/private/var`), so git and `pwd` agree.
    public static func resolve(_ path: String, relativeTo base: URL? = nil) -> URL {
        let expanded = (path as NSString).expandingTildeInPath
        let url: URL
        if expanded.hasPrefix("/") {
            url = URL(fileURLWithPath: expanded)
        } else {
            let root = base ?? URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            url = root.appendingPathComponent(expanded)
        }
        if let real = realpath(url.path, nil) {
            defer { free(real) }
            return URL(fileURLWithPath: String(cString: real))
        }
        return url.standardizedFileURL
    }
}
