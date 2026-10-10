import Foundation

/// "Abrir no Terminal": a `.command` file that the macOS Terminal runs, following the saved log with
/// `tail -f`. Opening a file needs no Automation permission, unlike scripting Terminal.
public enum TailCommand {
    /// Script contents for `log` with a window title.
    public static func script(log: URL, title: String) -> String {
        """
        #!/bin/sh
        # Notchestra: follows the log of an agent. Read-only; close the window to stop.
        printf '\\033]0;%s\\007' \(shellQuote(title))
        exec tail -n +1 -f \(shellQuote(log.path))

        """
    }

    /// Single-quoted for /bin/sh: every `'` becomes `'\''`.
    public static func shellQuote(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// Writes `follow.command` next to the log, executable, and returns its URL.
    public static func write(log: URL, title: String) throws -> URL {
        let url = log.deletingLastPathComponent().appendingPathComponent("follow.command")
        try Data(script(log: log, title: title).utf8).write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        return url
    }
}
