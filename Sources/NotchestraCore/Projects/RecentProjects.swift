import Foundation

/// Project folders used recently, newest first. Stored in `recent-projects.json`.
public struct RecentProjects: Codable, Sendable, Equatable {
    public struct Entry: Codable, Sendable, Equatable, Identifiable {
        public let path: String
        public let lastUsed: Date

        public init(path: String, lastUsed: Date) {
            self.path = path
            self.lastUsed = lastUsed
        }

        public var id: String { path }
        public var name: String { URL(fileURLWithPath: path).lastPathComponent }
    }

    public static let limit = 10

    public private(set) var entries: [Entry]

    public init(entries: [Entry] = []) {
        self.entries = entries
    }

    /// Moves `path` to the top (or adds it), keeping at most `limit` entries.
    public mutating func add(_ path: String, at date: Date = Date()) {
        entries.removeAll { $0.path == path }
        entries.insert(Entry(path: path, lastUsed: date), at: 0)
        if entries.count > Self.limit { entries.removeLast(entries.count - Self.limit) }
    }

    public mutating func remove(_ path: String) {
        entries.removeAll { $0.path == path }
    }

    /// Adds folders of past runs that are not in the list yet (first launch after an update, for example).
    public mutating func merge(runs: [RunRecord]) {
        for run in runs where !entries.contains(where: { $0.path == run.config.workingDirectory }) {
            entries.append(Entry(path: run.config.workingDirectory, lastUsed: run.startedAt))
        }
        entries.sort { $0.lastUsed > $1.lastUsed }
        if entries.count > Self.limit { entries.removeLast(entries.count - Self.limit) }
    }

    /// Entries whose folder still exists.
    public func existing() -> [Entry] {
        entries.filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    // MARK: Disk

    public static var defaultURL: URL {
        NotchestraPaths.applicationSupport.appendingPathComponent("recent-projects.json")
    }

    /// Empty when the file does not exist or cannot be read: losing the list is not worth an error.
    public static func load(from url: URL = defaultURL) -> RecentProjects {
        guard let data = try? Data(contentsOf: url) else { return RecentProjects() }
        return (try? JSONFiles.decoder().decode(RecentProjects.self, from: data)) ?? RecentProjects()
    }

    public func save(to url: URL = defaultURL) throws {
        try JSONFiles.write(self, to: url)
    }

    /// What the composer offers: the saved list plus folders of past runs, only those that still exist.
    public static func suggestions(runs: [RunRecord], from url: URL = defaultURL) -> [Entry] {
        var recents = load(from: url)
        recents.merge(runs: runs)
        return recents.existing()
    }

    /// Moves `path` to the top of the saved list (used when a run starts).
    public static func record(_ path: String, at date: Date = Date(), in url: URL = defaultURL) throws {
        var recents = load(from: url)
        recents.add(path, at: date)
        try recents.save(to: url)
    }
}
