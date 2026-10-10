import Foundation
import NotchestraCore
import Observation

/// "Mandar para revisão" of one session: the panel fields (`ReviewDraft`), the folder changes, and
/// one `review-once` run at a time. The rules live in the core; this reads git and drives the workflow.
@MainActor
@Observable
final class SessionReviewModel {
    enum Phase: Equatable {
        /// Filling the panel.
        case editing
        /// The reviewer is running (or the preconditions are being checked).
        case reviewing
        /// Finished or failed: `state` has the verdict or the reason.
        case done
    }

    /// What git says about the folder.
    struct FolderChanges: Sendable, Equatable {
        var isRepository: Bool
        var changes: [ChangedFile]
        var commits: [CommitSummary]

        static let notARepository = FolderChanges(isRepository: false, changes: [], commits: [])
    }

    let sessionId: UUID
    let directory: String
    let sessionAgent: String

    var draft = ReviewDraft()
    private(set) var folder: FolderChanges?
    private(set) var availability: [String: AgentAvailability] = [:]
    private(set) var phase: Phase = .editing
    private(set) var state = RunState(outputLimit: 6)
    /// "Colar no terminal" was used for the current verdict.
    private(set) var pasted = false
    /// Why the review ended without a verdict (agent failure, invalid verdict, precondition).
    private(set) var failure: String?

    @ObservationIgnored var catalogProvider: () -> AgentCatalog? = { nil }
    // Replaced by the demo and the debug check.
    @ObservationIgnored var folderProvider: @Sendable (String) async -> FolderChanges = { path in
        await SessionReviewModel.readFolder(path)
    }
    @ObservationIgnored var availabilityProvider: @Sendable (AgentCatalog) async -> [String: AgentAvailability] = { catalog in
        AgentAvailability.check(catalog, searchPath: await LoginShell.shared.path())
    }
    /// Where reviews are logged and which runner calls the agent.
    @ObservationIgnored var contextProvider: @Sendable (AgentCatalog) -> RunContext = { catalog in
        RunContext(
            agents: catalog, store: RunStore(root: NotchestraPaths.reviews), ignoredPaths: AppSettings.load().ignoredPaths,
            profiles: (try? ModelProfiles.load()) ?? .standard
        )
    }

    @ObservationIgnored private var reviewTask: Task<Void, Never>?
    @ObservationIgnored private var folderTask: Task<Void, Never>?

    init(sessionId: UUID, directory: String, sessionAgent: String) {
        self.sessionId = sessionId
        self.directory = directory
        self.sessionAgent = sessionAgent
    }

    // MARK: Derived

    var catalog: AgentCatalog? { catalogProvider() }

    var isReviewing: Bool { phase == .reviewing }

    var blockers: [ReviewDraft.Blocker] {
        draft.blockers(
            catalog: catalog, availability: availability, changes: folder?.changes, commits: folder?.commits,
            isRepository: folder?.isRepository ?? true, reviewInProgress: isReviewing
        )
    }

    var canStart: Bool { blockers.isEmpty }

    /// Files shown in the panel for the chosen scope: the uncommitted ones, or nil for commits (shown
    /// as the list of commits after the base).
    var commitsAfterBase: [CommitSummary] {
        guard let commits = folder?.commits, let base = draft.baseCommit,
              let index = commits.firstIndex(where: { $0.hash == base }) else { return [] }
        return Array(commits[..<index])
    }

    var reviewerName: String {
        catalog?.agents.first { $0.id == draft.reviewer }?.name ?? draft.reviewer
    }

    /// The last verdict, when the review finished with one.
    var verdict: Verdict? { phase == .done ? state.lastVerdict?.verdict : nil }

    // MARK: Actions

    /// The panel opened: reads the folder and the agents, and suggests the task.
    func prepare(suggestedTask: String) {
        if phase == .editing { draft.suggestTask(suggestedTask) }
        if let catalog { draft.applyDefaults(from: catalog, availability: availability, avoiding: sessionAgent) }
        refresh()
    }

    /// Reads the changes again (the agent may have written files meanwhile).
    func refresh() {
        folderTask?.cancel()
        let provider = folderProvider
        let path = directory
        folderTask = Task {
            let result = await provider(path)
            guard !Task.isCancelled else { return }
            self.folder = result
            self.draft.applyDefaultBase(result.commits)
        }
        guard let catalog else { return }
        let availabilityProvider = availabilityProvider
        Task {
            let result = await availabilityProvider(catalog)
            self.availability = result
            if let catalog = self.catalog { self.draft.applyDefaults(from: catalog, availability: result, avoiding: self.sessionAgent) }
        }
    }

    func start() {
        guard canStart, let catalog, let config = draft.makeConfig(directory: directory) else { return }
        phase = .reviewing
        failure = nil
        pasted = false
        state = RunState(outputLimit: 6)
        state.start()
        let context = contextProvider(catalog)
        let workflow = ReviewOnce(config: config)
        reviewTask = Task {
            do {
                for try await event in workflow.run(context: context) {
                    self.state.apply(event)
                }
            } catch {
                self.state.fail(Self.message(for: error))
            }
            if !self.state.isFinished { self.state.apply(.runFinished(.cancelled)) }
            if let store = context.store, let record = try? ReviewOnce.record(reviewId: context.runId, in: store) {
                self.state.setDetail(record.detail)
            }
            self.failure = Self.failure(of: self.state)
            self.phase = .done
        }
    }

    func markPasted() { pasted = true }

    func cancel() {
        state.requestCancel()
        reviewTask?.cancel()
    }

    /// Back to the form to review again (keeps task, criteria and reviewer).
    func edit() {
        guard phase == .done else { return }
        phase = .editing
        refresh()
    }

    /// The session was closed: stops a running review.
    func close() {
        reviewTask?.cancel()
        folderTask?.cancel()
    }

    #if DEBUG
    /// Demo and snapshots: shows a review that ran these events, without calling an agent.
    func playDemo(_ events: [RunEvent], at start: Date) {
        state = RunState(outputLimit: 6)
        state.start(at: start)
        for event in events { state.apply(event, at: start.addingTimeInterval(48)) }
        failure = Self.failure(of: state)
        phase = state.isFinished ? .done : .reviewing
    }
    #endif

    // MARK: Helpers

    nonisolated static func readFolder(_ path: String, runner: AgentRunner = AgentRunner()) async -> FolderChanges {
        let inspector = GitInspector(directory: URL(fileURLWithPath: path), runner: runner)
        let status = await inspector.status()
        guard status.isRepository, status.hasCommits else { return .notARepository }
        let changes = (try? await inspector.workingChanges()) ?? []
        let commits = (try? await inspector.recentCommits()) ?? []
        return FolderChanges(isRepository: true, changes: changes, commits: commits)
    }

    private static func failure(of state: RunState) -> String? {
        switch state.phase {
        case .failed(let message): message
        case .finished(.reviewerFailed): state.detail.map { "O revisor falhou. \($0)" } ?? "O revisor falhou."
        case .finished(.invalidVerdict): "O revisor não devolveu um veredito no formato pedido, nem na segunda tentativa."
        case .finished(.cancelled): "Revisão cancelada."
        default: nil
        }
    }

    static func message(for error: Error) -> String {
        switch error {
        case ReviewOnceError.nothingToReview(.uncommitted): "Não há mudanças não commitadas para revisar."
        case ReviewOnceError.nothingToReview(.commits): "Não há commits depois do commit base."
        case ReviewOnceError.unknownCommit(let base): "O commit \(base.prefix(10)) não foi encontrado."
        case ReviewOnceError.notAGitRepository: "A pasta não é um repositório git."
        case ReviewOnceError.noCommits: "O repositório ainda não tem commits."
        case ReviewOnceError.workingDirectoryNotFound: "A pasta não existe mais."
        case let error as ConfigError: "Revisor inválido: \(error.description)"
        default: String(describing: error)
        }
    }
}
