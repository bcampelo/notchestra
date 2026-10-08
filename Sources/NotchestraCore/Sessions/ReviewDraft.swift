import Foundation

/// Fields of the "Mandar para revisão" panel: task, criteria, reviewer and what to review.
/// `blockers` says why the review cannot start; `makeConfig` builds the `ReviewOnceConfig`.
public struct ReviewDraft: Sendable, Equatable {
    public enum ScopeKind: String, Sendable, CaseIterable {
        case uncommitted, commits
    }

    public var task: String
    /// One per line in the panel; blank lines are dropped.
    public var criteriaText: String
    public var reviewer: String
    public var scopeKind: ScopeKind
    /// Hash of the base commit when reviewing commits.
    public var baseCommit: String?

    public init(task: String = "", criteriaText: String = "", reviewer: String = "", scopeKind: ScopeKind = .uncommitted, baseCommit: String? = nil) {
        self.task = task
        self.criteriaText = criteriaText
        self.reviewer = reviewer
        self.scopeKind = scopeKind
        self.baseCommit = baseCommit
    }

    public enum Blocker: Sendable, Equatable {
        case reviewInProgress
        case noReviewer
        case reviewerNotFound(executable: String)
        case emptyTask
        case checkingChanges
        case noUncommittedChanges
        case noBaseCommit
        /// The base is HEAD: there is nothing after it.
        case noCommitsAfterBase
        case notARepository
    }

    public var criteria: [String] {
        criteriaText.split(whereSeparator: \.isNewline)
            .map { line -> String in
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                let bullet = trimmed.hasPrefix("-") || trimmed.hasPrefix("•") ? String(trimmed.dropFirst()) : trimmed
                return bullet.trimmingCharacters(in: .whitespaces)
            }
            .filter { !$0.isEmpty }
    }

    public var scope: ReviewScope? {
        switch scopeKind {
        case .uncommitted: .uncommitted
        case .commits: baseCommit.map { .commits(since: $0) }
        }
    }

    /// Picks a reviewer when none (or one that no longer exists) is chosen: the first installed agent
    /// that is not `avoiding` (the agent of the session, which did the work), then any installed one.
    public mutating func applyDefaults(from catalog: AgentCatalog, availability: [String: AgentAvailability], avoiding sessionAgent: String?) {
        guard !catalog.agents.contains(where: { $0.id == reviewer }) else { return }
        let installed = catalog.agents.filter { availability[$0.id]?.isInstalled != false }
        reviewer = (installed.first { $0.id != sessionAgent } ?? installed.first ?? catalog.agents.first)?.id ?? ""
    }

    /// Fills the task with what was typed in the session, unless the user already wrote one.
    public mutating func suggestTask(_ text: String) {
        guard task.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        task = text
    }

    /// The base defaults to the commit before the newest, so "Commits desde" reviews the last commit.
    public mutating func applyDefaultBase(_ commits: [CommitSummary]) {
        if let baseCommit, commits.contains(where: { $0.hash == baseCommit }) { return }
        baseCommit = commits.count > 1 ? commits[1].hash : commits.first?.hash
    }

    /// - Parameters:
    ///   - changes: uncommitted changed files; nil while they are being read.
    ///   - commits: latest commits, newest first; nil while they are being read.
    ///   - isRepository: false when the folder is not a git repository with commits.
    public func blockers(
        catalog: AgentCatalog?, availability: [String: AgentAvailability],
        changes: [ChangedFile]?, commits: [CommitSummary]?, isRepository: Bool, reviewInProgress: Bool
    ) -> [Blocker] {
        var result: [Blocker] = []
        if reviewInProgress { result.append(.reviewInProgress) }
        if let agent = catalog?.agents.first(where: { $0.id == reviewer }) {
            if availability[agent.id] == .notFound { result.append(.reviewerNotFound(executable: agent.executable)) }
        } else {
            result.append(.noReviewer)
        }
        if task.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { result.append(.emptyTask) }
        guard isRepository else { return result + [.notARepository] }
        switch scopeKind {
        case .uncommitted:
            if let changes {
                if changes.isEmpty { result.append(.noUncommittedChanges) }
            } else {
                result.append(.checkingChanges)
            }
        case .commits:
            if let commits {
                if let baseCommit {
                    if baseCommit == commits.first?.hash { result.append(.noCommitsAfterBase) }
                } else {
                    result.append(.noBaseCommit)
                }
            } else {
                result.append(.checkingChanges)
            }
        }
        return result
    }

    public func makeConfig(directory: String) -> ReviewOnceConfig? {
        guard let scope else { return nil }
        return ReviewOnceConfig(
            reviewer: reviewer, workingDirectory: directory,
            task: task.trimmingCharacters(in: .whitespacesAndNewlines), acceptanceCriteria: criteria, scope: scope
        )
    }
}

extension ReviewDraft.Blocker {
    public var message: String {
        switch self {
        case .reviewInProgress: "A revisão está rodando."
        case .noReviewer: "Escolha um revisor."
        case .reviewerNotFound(let executable): "\(executable) não foi encontrado no PATH do shell."
        case .emptyTask: "Descreva a tarefa para o revisor."
        case .checkingChanges: "Lendo as mudanças da pasta…"
        case .noUncommittedChanges: "Não há mudanças não commitadas."
        case .noBaseCommit: "Escolha o commit base."
        case .noCommitsAfterBase: "Não há commits depois do commit base."
        case .notARepository: "A pasta não é um repositório git com commits."
        }
    }
}
