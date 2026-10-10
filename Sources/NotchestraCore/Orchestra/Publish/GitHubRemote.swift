import Foundation

/// A GitHub repository read from a git remote URL. Only github.com: the `gh` CLI is logged in
/// there by default, and other hosts would need `--hostname`.
public struct GitHubRemote: Codable, Sendable, Equatable {
    public static let host = "github.com"

    public var owner: String
    public var repository: String

    public init(owner: String, repository: String) {
        self.owner = owner
        self.repository = repository
    }

    /// `owner/repo`, as `gh --repo` takes it.
    public var slug: String { "\(owner)/\(repository)" }

    /// `https://github.com/o/r(.git)`, `http://user@github.com/o/r`, `git@github.com:o/r.git`,
    /// `ssh://git@github.com/o/r.git` and `git://github.com/o/r`. Nil for anything else.
    public static func parse(_ url: String) -> GitHubRemote? {
        var text = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        var path: Substring
        if let scheme = text.range(of: "://") {
            text = String(text[scheme.upperBound...])
            // Drop credentials ("user@", "user:token@").
            if let at = text.firstIndex(of: "@"), let slash = text.firstIndex(of: "/"), at < slash {
                text = String(text[text.index(after: at)...])
            }
            guard let slash = text.firstIndex(of: "/") else { return nil }
            var host = text[..<slash]
            if let colon = host.firstIndex(of: ":") { host = host[..<colon] }
            guard host.lowercased() == Self.host || host.lowercased() == "www.\(Self.host)" else { return nil }
            path = text[text.index(after: slash)...]
        } else {
            // scp-like: git@github.com:owner/repo.git
            guard let colon = text.firstIndex(of: ":") else { return nil }
            var host = text[..<colon]
            if let at = host.firstIndex(of: "@") { host = host[host.index(after: at)...] }
            guard host.lowercased() == Self.host else { return nil }
            path = text[text.index(after: colon)...]
        }
        while path.hasSuffix("/") { path = path.dropLast() }
        if path.hasSuffix(".git") { path = path.dropLast(4) }
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty, !parts[1].isEmpty else { return nil }
        return GitHubRemote(owner: String(parts[0]), repository: String(parts[1]))
    }
}
