import Foundation

/// Fields of the "new run" form, before they become a `ReviewLoopConfig`.
public struct ReviewLoopDraft: Sendable, Equatable {
    public enum Problem: Sendable, Equatable {
        case missingDirectory
        case directoryNotFound
        case missingTask
        case missingExecutor
        case missingReviewer
        case unknownAgent(String)
        case invalidMaxRounds
    }

    public static let maxRoundsRange = 1...20

    public var workingDirectory: String
    public var task: String
    /// One criterion per line. Blank lines and leading "- " or "* " are ignored.
    public var criteriaText: String
    public var executor: String
    public var reviewer: String
    public var maxRounds: Int

    public init(
        workingDirectory: String = "",
        task: String = "",
        criteriaText: String = "",
        executor: String = "",
        reviewer: String = "",
        maxRounds: Int = ReviewLoopConfig.defaultMaxRounds
    ) {
        self.workingDirectory = workingDirectory
        self.task = task
        self.criteriaText = criteriaText
        self.executor = executor
        self.reviewer = reviewer
        self.maxRounds = maxRounds
    }

    public var criteria: [String] {
        criteriaText.split(whereSeparator: \.isNewline).compactMap { raw in
            var line = raw.trimmingCharacters(in: .whitespaces)
            for bullet in ["- ", "* ", "• "] where line.hasPrefix(bullet) {
                line = String(line.dropFirst(bullet.count)).trimmingCharacters(in: .whitespaces)
            }
            return line.isEmpty ? nil : line
        }
    }

    /// Picks agents that exist: keeps valid choices, otherwise the first agent as executor and
    /// the first different one as reviewer.
    public mutating func applyDefaults(from catalog: AgentCatalog) {
        let ids = catalog.agents.map(\.id)
        if !ids.contains(executor) { executor = ids.first ?? "" }
        if !ids.contains(reviewer) { reviewer = ids.first { $0 != executor } ?? ids.first ?? "" }
    }

    /// Empty when the run can start. Checks the folder on disk, but not git (the workflow does that).
    public func problems(catalog: AgentCatalog?) -> [Problem] {
        var problems: [Problem] = []
        let directory = workingDirectory.trimmingCharacters(in: .whitespaces)
        if directory.isEmpty {
            problems.append(.missingDirectory)
        } else {
            var isDir: ObjCBool = false
            let path = NotchestraPaths.resolve(directory).path
            if !FileManager.default.fileExists(atPath: path, isDirectory: &isDir) || !isDir.boolValue {
                problems.append(.directoryNotFound)
            }
        }
        if task.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { problems.append(.missingTask) }
        if executor.isEmpty { problems.append(.missingExecutor) }
        if reviewer.isEmpty { problems.append(.missingReviewer) }
        if let catalog {
            let ids = Set(catalog.agents.map(\.id))
            for id in [executor, reviewer] where !id.isEmpty && !ids.contains(id) {
                problems.append(.unknownAgent(id))
            }
        }
        if !Self.maxRoundsRange.contains(maxRounds) { problems.append(.invalidMaxRounds) }
        return problems
    }

    /// The config, or nil when there are problems.
    public func makeConfig(catalog: AgentCatalog?) -> ReviewLoopConfig? {
        guard problems(catalog: catalog).isEmpty else { return nil }
        return ReviewLoopConfig(
            executor: executor,
            reviewer: reviewer,
            maxRounds: maxRounds,
            workingDirectory: NotchestraPaths.resolve(workingDirectory.trimmingCharacters(in: .whitespaces)).path,
            task: task.trimmingCharacters(in: .whitespacesAndNewlines),
            acceptanceCriteria: criteria,
            gitCheckpoints: true
        )
    }
}
