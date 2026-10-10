import Foundation

/// Writes the first use assistant's files into Application Support, copying the ones that already
/// exist to `backups/setup-<date>/` first. `plan` says what will happen, for the summary shown
/// before writing; `write` does it.
public struct SetupFiles: Sendable {
    public struct Entry: Sendable, Equatable, Identifiable {
        public let name: String
        public let url: URL
        /// The file exists and will be copied to the backup folder before being replaced.
        public let exists: Bool
        /// The new content differs from the file on disk (always true when it does not exist).
        public let changes: Bool

        public var id: String { name }
    }

    public struct Plan: Sendable, Equatable {
        public let entries: [Entry]
        /// Where the existing files go, nil when none exists.
        public let backupDirectory: URL?
    }

    public enum WriteError: Error, Sendable, Equatable {
        case nothingToWrite
        case unwritable(path: String, reason: String)
    }

    public static let fileNames = ["agents.json", "routing.json", "models.json"]

    public let directory: URL
    public let backupRoot: URL

    public init(
        directory: URL = NotchestraPaths.applicationSupport,
        backupRoot: URL? = nil
    ) {
        self.directory = directory
        self.backupRoot = backupRoot ?? directory.appendingPathComponent("backups", isDirectory: true)
    }

    public func plan(_ setup: AgentSetup, now: Date = Date()) -> Plan {
        let contents = (try? Self.encode(setup)) ?? [:]
        let entries = Self.fileNames.map { name in
            let url = directory.appendingPathComponent(name)
            let current = try? Data(contentsOf: url)
            return Entry(name: name, url: url, exists: current != nil, changes: current != contents[name])
        }
        let backup = entries.contains(where: \.exists) ? backupDirectory(now: now) : nil
        return Plan(entries: entries, backupDirectory: backup)
    }

    /// Copies the existing files to the backup folder, then writes the three files atomically.
    @discardableResult
    public func write(_ setup: AgentSetup, now: Date = Date()) throws(WriteError) -> Plan {
        guard setup.canWrite else { throw .nothingToWrite }
        let plan = plan(setup, now: now)
        let contents: [String: Data]
        do {
            contents = try Self.encode(setup)
        } catch {
            throw .unwritable(path: directory.path, reason: error.localizedDescription)
        }
        let fm = FileManager.default
        if let backup = plan.backupDirectory {
            do {
                try fm.createDirectory(at: backup, withIntermediateDirectories: true)
                for entry in plan.entries where entry.exists {
                    let target = backup.appendingPathComponent(entry.name)
                    try? fm.removeItem(at: target)
                    try fm.copyItem(at: entry.url, to: target)
                }
            } catch {
                throw .unwritable(path: backup.path, reason: error.localizedDescription)
            }
        }
        for entry in plan.entries {
            do {
                try fm.createDirectory(at: directory, withIntermediateDirectories: true)
                try contents[entry.name, default: Data()].write(to: entry.url, options: .atomic)
            } catch {
                throw .unwritable(path: entry.url.path, reason: error.localizedDescription)
            }
        }
        return plan
    }

    /// `backups/setup-20261010-062216/`; a second write in the same second adds `-2`.
    func backupDirectory(now: Date) -> URL {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let base = "setup-\(formatter.string(from: now))"
        var url = backupRoot.appendingPathComponent(base, isDirectory: true)
        var suffix = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = backupRoot.appendingPathComponent("\(base)-\(suffix)", isDirectory: true)
            suffix += 1
        }
        return url
    }

    static func encode(_ setup: AgentSetup) throws -> [String: Data] {
        let encoder = JSONFiles.encoder()
        return [
            "agents.json": try encoder.encode(setup.catalog) + Data("\n".utf8),
            "routing.json": try encoder.encode(setup.routing) + Data("\n".utf8),
            "models.json": try encoder.encode(setup.models) + Data("\n".utf8),
        ]
    }
}
