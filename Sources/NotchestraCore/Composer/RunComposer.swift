import Foundation

/// Fields and rules of the "new run" composer. The app only draws it and forwards edits.
///
/// Criteria are edited as a list (one row per criterion) and there is always at least one row,
/// so the user has somewhere to type. Empty rows are ignored when the run starts.
public struct RunComposer: Sendable, Equatable {
    /// Why the run cannot start yet, in the order the composer explains them.
    public enum Blocker: Sendable, Equatable {
        case runInProgress
        case draft(ReviewLoopDraft.Problem)
        /// The git state of the chosen folder is still being read.
        case checkingProject
        case project(ProjectReadiness.State)
        case agentNotFound(String)

        /// Empty fields only disable the start button; the other blockers are explained.
        public var isEmptyField: Bool {
            switch self {
            case .draft(.missingDirectory), .draft(.missingTask), .draft(.missingExecutor), .draft(.missingReviewer): true
            default: false
            }
        }
    }

    public enum Warning: Sendable, Equatable {
        /// The folder is the Notchestra repository: the agents would change the app itself.
        case notchestraRepository
    }

    public var directory: String
    public var task: String
    public private(set) var criteria: [String]
    public var executor: String
    public var reviewer: String
    public var maxRounds: Int

    public init(
        directory: String = "", task: String = "", criteria: [String] = [], executor: String = "",
        reviewer: String = "", maxRounds: Int = ReviewLoopConfig.defaultMaxRounds
    ) {
        self.directory = directory
        self.task = task
        self.criteria = criteria.isEmpty ? [""] : criteria
        self.executor = executor
        self.reviewer = reviewer
        self.maxRounds = maxRounds
    }

    // MARK: Agents

    /// "⇄ inverter" of the composer: the executor reviews and the reviewer executes.
    public mutating func swapAgents() {
        (executor, reviewer) = (reviewer, executor)
    }

    // MARK: Task

    public var taskCharacterCount: Int { task.count }

    // MARK: Criteria

    /// Criteria that will be sent: trimmed, without empty rows or leading bullets.
    public var filledCriteria: [String] { draft.criteria }

    /// Adds an empty row after `index` (at the end when nil) and returns its index.
    @discardableResult
    public mutating func addCriterion(after index: Int? = nil) -> Int {
        let position = index.map { min(max($0 + 1, 0), criteria.count) } ?? criteria.count
        criteria.insert("", at: position)
        return position
    }

    /// Removes a row. The last row is cleared instead, so the list never disappears.
    public mutating func removeCriterion(at index: Int) {
        guard criteria.indices.contains(index) else { return }
        if criteria.count == 1 {
            criteria[0] = ""
        } else {
            criteria.remove(at: index)
        }
    }

    /// Edits a row. Text with line breaks (a pasted list) becomes one row per line.
    public mutating func setCriterion(_ text: String, at index: Int) {
        guard criteria.indices.contains(index) else { return }
        guard text.contains(where: \.isNewline) else {
            criteria[index] = text
            return
        }
        let lines = ReviewLoopDraft(criteriaText: text).criteria
        criteria.replaceSubrange(index...index, with: lines.isEmpty ? [""] : lines)
    }

    public mutating func setCriteria(_ list: [String]) {
        criteria = list.isEmpty ? [""] : list
    }

    // MARK: Agents and rounds

    /// Keeps valid agent choices, otherwise picks the first agent and a different reviewer.
    public mutating func applyDefaults(from catalog: AgentCatalog) {
        var draft = draft
        draft.applyDefaults(from: catalog)
        executor = draft.executor
        reviewer = draft.reviewer
    }

    // MARK: Templates

    /// Loads a template. Its project folder, when it has one, replaces the current folder.
    public mutating func apply(_ template: RunTemplate) {
        task = template.task
        setCriteria(template.criteria)
        executor = template.executor
        reviewer = template.reviewer
        maxRounds = template.maxRounds
        if let folder = template.workingDirectory, !folder.isEmpty { directory = folder }
    }

    /// The current combination as a template. The folder is kept only when asked.
    public func template(named name: String, includingProject: Bool) -> RunTemplate {
        RunTemplate(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            task: task.trimmingCharacters(in: .whitespacesAndNewlines),
            criteria: filledCriteria, executor: executor, reviewer: reviewer, maxRounds: maxRounds,
            workingDirectory: includingProject && !directory.isEmpty ? resolvedDirectory : nil
        )
    }

    // MARK: Validation

    public var draft: ReviewLoopDraft {
        ReviewLoopDraft(
            workingDirectory: directory, task: task, criteriaText: criteria.joined(separator: "\n"),
            executor: executor, reviewer: reviewer, maxRounds: maxRounds
        )
    }

    /// Absolute folder, as compared with `ProjectReadiness.path`.
    public var resolvedDirectory: String {
        NotchestraPaths.resolve(directory.trimmingCharacters(in: .whitespaces)).path
    }

    /// The readiness only counts when it is about the folder chosen now.
    public func readiness(_ readiness: ProjectReadiness?) -> ProjectReadiness? {
        guard let readiness, !directory.isEmpty, readiness.path == resolvedDirectory else { return nil }
        return readiness
    }

    /// Empty when the run can start.
    public func blockers(
        catalog: AgentCatalog?, project: ProjectReadiness?, availability: [String: AgentAvailability],
        runInProgress: Bool
    ) -> [Blocker] {
        var blockers: [Blocker] = runInProgress ? [.runInProgress] : []
        // A missing folder comes from the project check (`.project(.notFound)`), which also covers
        // folders removed after they were chosen. `makeConfig` still checks the disk.
        blockers += draft.problems(catalog: catalog).filter { $0 != .directoryNotFound }.map(Blocker.draft)
        if !directory.isEmpty {
            if let project = readiness(project) {
                if project.blocksStart { blockers.append(.project(project.state)) }
            } else {
                blockers.append(.checkingProject)
            }
        }
        for id in Set([executor, reviewer]).sorted() where availability[id] == .notFound {
            blockers.append(.agentNotFound(id))
        }
        return blockers
    }

    public func warnings(project: ProjectReadiness?) -> [Warning] {
        readiness(project)?.isNotchestraRepository == true ? [.notchestraRepository] : []
    }

    /// The config to start, or nil while something blocks it.
    public func makeConfig(
        catalog: AgentCatalog?, project: ProjectReadiness?, availability: [String: AgentAvailability],
        runInProgress: Bool
    ) -> ReviewLoopConfig? {
        guard blockers(catalog: catalog, project: project, availability: availability, runInProgress: runInProgress).isEmpty
        else { return nil }
        return draft.makeConfig(catalog: catalog)
    }
}
