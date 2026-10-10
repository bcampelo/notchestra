import CryptoKit
import Foundation

/// A file the reviewer created, modified or deleted. Paths are relative to the repository root.
public struct WorkspaceChange: Sendable, Equatable, Codable {
    public enum Kind: String, Sendable, Codable {
        case created, modified, deleted
    }

    public let path: String
    public let kind: Kind

    public init(path: String, kind: Kind) {
        self.path = path
        self.kind = kind
    }
}

/// Protects the project from a reviewer that changes it. Reviewers are told not to modify files, but
/// some CLIs only run headless with every tool approved (`agy --dangerously-skip-permissions`), so the
/// workflow checks instead of trusting.
///
/// Before the reviewer runs, `snapshot` records HEAD, the branch, the index (as a tree) and every path
/// `git status` reports, with a SHA-256 of its content and a copy of it. After the reviewer, `restore`
/// compares, puts HEAD, branch and index back, and undoes only the paths whose state changed: a file
/// that was already dirty gets its old content back, a clean one is checked out from the index, a new
/// one is removed. What was dirty before the review is kept.
///
/// Limits: files ignored by `.gitignore` are not checked; empty folders the reviewer created are left.
/// Tool folders in `ignored` (`.claude-flow/`) are neither checked nor undone. Files in `ignored` (lock
/// files like `Package.resolved`) are checked and put back, but go to `tolerated` instead of failing.
struct WorkspaceGuard: Sendable {
    let git: Git
    var ignored: IgnoredPaths = .standard

    enum FileState: Equatable, Sendable {
        case missing
        case content(sha256: String)
        /// A directory (a nested repository, for example). Not copied, only compared by existence.
        case directory
    }

    struct Snapshot: Sendable {
        let head: String?
        let branchRef: String?
        let indexTree: String?
        /// Paths dirty before the review and their state.
        let files: [String: FileState]
        let root: URL
        let backup: URL
    }

    struct Report: Sendable, Equatable {
        var changes: [WorkspaceChange] = []
        /// Changes only to the files of `ignored` (lock files a build rewrote). Put back, not a failure.
        var tolerated: [WorkspaceChange] = []
        /// HEAD or the branch moved (commit, reset, switch).
        var movedHead = false
        /// The index changed (`git add` without a commit).
        var changedIndex = false
        /// Paths that could not be put back.
        var notRestored: [String] = []

        var isClean: Bool { changes.isEmpty && !movedHead && !changedIndex }
    }

    /// Nil when the folder is not a git repository (nothing to compare against).
    func snapshot() async throws -> Snapshot? {
        guard try await git.isRepository() else { return nil }
        let root = URL(fileURLWithPath: try await git.run(["rev-parse", "--show-toplevel"]), isDirectory: true)
        let head = try await git.headCommit()
        let branchRef = try? await git.run(["symbolic-ref", "-q", "HEAD"])
        let indexTree = try? await git.run(["write-tree"])
        let backup = FileManager.default.temporaryDirectory
            .appendingPathComponent("notchestra-guard-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: backup, withIntermediateDirectories: true)
        var files: [String: FileState] = [:]
        for entry in try await status(root: root) {
            let state = Self.state(of: root.appendingPathComponent(entry.path))
            files[entry.path] = state
            if case .content = state {
                let copy = backup.appendingPathComponent(entry.path)
                try FileManager.default.createDirectory(at: copy.deletingLastPathComponent(), withIntermediateDirectories: true)
                try FileManager.default.copyItem(at: root.appendingPathComponent(entry.path), to: copy)
            }
        }
        return Snapshot(
            head: head, branchRef: branchRef?.isEmpty == false ? branchRef : nil,
            indexTree: indexTree, files: files, root: root, backup: backup
        )
    }

    /// Compares with `snapshot`, undoes what the reviewer did and deletes the backup.
    func restore(_ snapshot: Snapshot) async throws -> Report {
        defer { try? FileManager.default.removeItem(at: snapshot.backup) }
        var report = Report()

        // HEAD and branch first, so the comparison below is against the original commit.
        let head = try await git.headCommit()
        let branchRef = try? await git.run(["symbolic-ref", "-q", "HEAD"])
        let currentBranch = branchRef?.isEmpty == false ? branchRef : nil
        if head != snapshot.head || currentBranch != snapshot.branchRef {
            report.movedHead = true
            if let original = snapshot.head {
                if let branch = snapshot.branchRef {
                    if currentBranch != branch { try await git.run(["symbolic-ref", "HEAD", branch]) }
                    // Moves the branch back without touching index or files (handled next).
                    try await git.run(["reset", "--soft", "-q", original])
                } else {
                    // It was detached: detach again at the same commit, without moving any branch.
                    try await git.run(["update-ref", "--no-deref", "HEAD", original])
                }
            }
        }
        if let tree = snapshot.indexTree, (try? await git.run(["write-tree"])) != tree {
            report.changedIndex = true
            try await git.run(["read-tree", tree])
        }

        let after = try await status(root: snapshot.root)
        let afterCodes = Dictionary(after.map { ($0.path, $0.code) }, uniquingKeysWith: { a, _ in a })
        let paths = Set(snapshot.files.keys).union(afterCodes.keys).sorted()
        for path in paths {
            let url = snapshot.root.appendingPathComponent(path)
            let before = snapshot.files[path]
            let now: FileState? = afterCodes[path] == nil ? nil : Self.state(of: url)
            guard before != now else { continue }
            // Not in the status means "same as the index", or gone when it was untracked.
            let kind = now == nil && !Self.exists(url)
                ? .deleted : Self.kind(before: before, now: now, code: afterCodes[path])
            if ignored.isFile(path) {
                report.tolerated.append(WorkspaceChange(path: path, kind: kind))
            } else {
                report.changes.append(WorkspaceChange(path: path, kind: kind))
            }
            do {
                try await put(path, back: before, snapshot: snapshot)
            } catch {
                report.notRestored.append(path)
            }
        }

        // Anything still different could not be undone.
        let check = try await status(root: snapshot.root)
        for entry in check where snapshot.files[entry.path] != Self.state(of: snapshot.root.appendingPathComponent(entry.path)) {
            if !report.notRestored.contains(entry.path) { report.notRestored.append(entry.path) }
        }
        for path in snapshot.files.keys where !check.contains(where: { $0.path == path }) {
            if !report.notRestored.contains(path) { report.notRestored.append(path) }
        }
        report.notRestored.sort()
        return report
    }

    // MARK: - Helpers

    private func put(_ path: String, back before: FileState?, snapshot: Snapshot) async throws {
        let fm = FileManager.default
        let url = snapshot.root.appendingPathComponent(path)
        switch before {
        case .content:
            if Self.exists(url) { try fm.removeItem(at: url) }
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fm.copyItem(at: snapshot.backup.appendingPathComponent(path), to: url)
        case .missing:
            if Self.exists(url) { try fm.removeItem(at: url) }
        case .directory:
            break // Never copied; leave it.
        case nil:
            // Clean before: the index (already restored) has the right content, unless it is a new file.
            let tracked = try await git.run(["ls-files", "--", ":(literal)\(path)"])
            if tracked.isEmpty {
                if Self.exists(url) { try fm.removeItem(at: url) }
            } else {
                try await git.run(["checkout", "-q", "--", ":(literal)\(path)"])
            }
        }
    }

    private static func kind(before: FileState?, now: FileState?, code: String?) -> WorkspaceChange.Kind {
        switch (before, now) {
        case (_, .missing?): return .deleted
        case (.missing?, _): return .created
        case (nil, _?): return code == "??" ? .created : .modified
        case (_?, nil): return .modified // Dirty before, back to the committed version.
        default: return .modified
        }
    }

    private struct Entry { let code: String; let path: String }

    /// `git status --porcelain -z`, every untracked file listed, renames as delete plus add.
    private func status(root: URL) async throws -> [Entry] {
        let raw = try await git.runRaw(["status", "--porcelain=v1", "-z", "--untracked-files=all", "--no-renames", "--ignore-submodules=none"])
        return raw.split(separator: "\0").compactMap { item in
            guard item.count > 3 else { return nil }
            let path = String(item.dropFirst(3))
            return ignored.isToolFolder(path) ? nil : Entry(code: String(item.prefix(2)), path: path)
        }
    }

    private static func exists(_ url: URL) -> Bool {
        // `fileExists` follows symlinks; a dangling link still counts.
        (try? FileManager.default.attributesOfItem(atPath: url.path)) != nil
    }

    static func state(of url: URL) -> FileState {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path) else { return .missing }
        if attributes[.type] as? FileAttributeType == .typeDirectory { return .directory }
        if attributes[.type] as? FileAttributeType == .typeSymbolicLink {
            let target = (try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)) ?? ""
            return .content(sha256: "link:" + digest(Data(target.utf8)))
        }
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return .missing }
        return .content(sha256: digest(data))
    }

    private static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

extension WorkspaceGuard.Report {
    /// "Reviewer 'claude' changed files in round 1: notes.txt (created), README.md (modified). ..."
    func detail(reviewer: String, round: Int) -> String {
        var what: [String] = []
        if !changes.isEmpty {
            what.append("changed files: " + changes.map { "\($0.path) (\($0.kind.rawValue))" }.joined(separator: ", "))
        }
        if movedHead { what.append("moved HEAD (commit, reset or branch switch)") }
        if changedIndex { what.append("changed the git index") }
        var text = "Reviewer '\(reviewer)' \(what.joined(separator: "; ")) in round \(round). A review must not modify the project."
        if notRestored.isEmpty {
            text += " Its changes were undone; what was uncommitted before the review was kept."
        } else {
            text += " Could not undo: \(notRestored.joined(separator: ", ")). Check the folder."
        }
        return text
    }
}
