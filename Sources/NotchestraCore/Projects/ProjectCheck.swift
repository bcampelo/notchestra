import Foundation

/// Checks on a project folder before starting a run.
public enum ProjectCheck {
    /// True when `folder` (or the repository root that contains it) is the Notchestra repository itself.
    /// Running agents there changes the app's own code, which is almost never intended.
    public static func isNotchestraRepository(_ folder: URL) -> Bool {
        let fm = FileManager.default
        let package = folder.appendingPathComponent("Package.swift")
        let core = folder.appendingPathComponent("Sources/NotchestraCore", isDirectory: true)
        guard fm.fileExists(atPath: core.path),
              let manifest = try? String(contentsOf: package, encoding: .utf8)
        else { return false }
        return manifest.contains(#"name: "Notchestra""#)
    }
}
