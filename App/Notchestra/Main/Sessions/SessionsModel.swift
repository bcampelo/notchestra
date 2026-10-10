import Foundation
import NotchestraCore
import Observation

/// Interactive sessions of the app: the list (sidebar "Sessões"), the "Nova sessão" form and the
/// terminals. Lives as long as the app (owned by `MainWindowModel`, created by `AppDelegate`), so
/// closing the window keeps every process running.
@MainActor
@Observable
final class SessionsModel {
    private(set) var list = SessionList()
    var draft = NewSessionDraft() {
        didSet {
            guard draft != oldValue else { return }
            if draft.directory != oldValue.directory { checkFolder() }
            remember()
        }
    }
    private(set) var availability: [String: AgentAvailability] = [:]
    private(set) var recentProjects: [RecentProjects.Entry] = []
    /// Whether the folder of the draft exists (checked off the main thread).
    private(set) var draftFolderExists = false
    /// Branch of each session folder (nil: not a repository or detached HEAD).
    private(set) var branches: [UUID: String] = [:]

    /// Sessions whose review panel is open.
    private(set) var reviewPanels = Set<UUID>()
    /// "Mandar para revisão" of each session, created when the panel first opens.
    private(set) var reviews: [UUID: SessionReviewModel] = [:]
    /// Lets the demo and the debug check replace the review providers.
    @ObservationIgnored var configureReview: ((SessionReviewModel) -> Void)?
    /// "Conversar com o maestro": the plan panel of each maestro session.
    private(set) var maestroChats: [UUID: MaestroChatModel] = [:]
    /// "Assumir": the task panel of each taken over session.
    private(set) var takeOvers: [UUID: TakeOverSession] = [:]
    /// Extra arguments and the typed first message of a session (kept for Reiniciar).
    @ObservationIgnored private var starts: [UUID: InteractiveStart] = [:]

    @ObservationIgnored private(set) var terminals: [UUID: SessionTerminal] = [:]
    /// Sessions waiting for the old process to end before starting again.
    @ObservationIgnored private var pendingRestarts = Set<UUID>()
    /// Closed sessions whose process is still ending (kept so the SIGKILL fallback and the reaping happen).
    @ObservationIgnored private var closing: [UUID: SessionTerminal] = [:]

    /// Agents from agents.json, as the run view model read them.
    @ObservationIgnored var catalogProvider: () -> AgentCatalog? = { nil }
    @ObservationIgnored var reloadAgents: () -> Void = {}
    // Replaced by the demo, whose agents and folders do not exist on this Mac.
    @ObservationIgnored var searchPathProvider: @Sendable () async -> String = { await LoginShell.shared.path() }
    @ObservationIgnored var availabilityProvider: @Sendable (AgentCatalog) async -> [String: AgentAvailability] = { catalog in
        AgentAvailability.check(catalog, searchPath: await LoginShell.shared.path())
    }
    @ObservationIgnored var recentsProvider: @Sendable () -> [RecentProjects.Entry] = { RecentProjects.suggestions(runs: []) }
    @ObservationIgnored var recordRecent: @Sendable (String) -> Void = { path in try? RecentProjects.record(path) }
    @ObservationIgnored var folderExists: @Sendable (String) -> Bool = { path in
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDir) && isDir.boolValue
    }
    @ObservationIgnored var branchProvider: @Sendable (String) async -> String? = { path in
        await GitInspector(directory: URL(fileURLWithPath: path)).status().branch
    }
    /// Debug demo: shows canned output instead of starting a process.
    @ObservationIgnored var demoLauncher: ((TerminalSession, SessionTerminal) -> Void)?
    @ObservationIgnored var defaults: UserDefaults?

    @ObservationIgnored private var folderCheck: Task<Void, Never>?

    init(defaults: UserDefaults? = .standard) {
        self.defaults = defaults
        if let defaults {
            draft = NewSessionDraft(
                agentId: defaults.string(forKey: Keys.agent) ?? "",
                directory: defaults.string(forKey: Keys.directory) ?? ""
            )
        }
    }

    private enum Keys {
        static let agent = "newSession.agent"
        static let directory = "newSession.directory"
    }

    // MARK: Derived

    var sessions: [TerminalSession] { list.sessions }

    func session(_ id: UUID) -> TerminalSession? { list[id] }

    func displayName(of session: TerminalSession) -> String { list.displayName(of: session) }

    var catalog: AgentCatalog? { catalogProvider() }

    var blockers: [NewSessionDraft.Blocker] {
        draft.blockers(catalog: catalog, availability: availability, folderExists: draftFolderExists)
    }

    var canOpen: Bool { blockers.isEmpty }

    func agent(of session: TerminalSession) -> AgentDefinition? {
        catalog?.agents.first { $0.id == session.agentId }
    }

    // MARK: New session

    /// Called when the form opens: agents, availability, recent folders.
    func prepare() {
        reloadAgents()
        recentProjects = recentsProvider()
        if let catalog { draft.applyDefaults(from: catalog, availability: availability) }
        refreshAvailability()
        checkFolder()
    }

    func refreshAvailability() {
        guard let catalog else { return }
        let provider = availabilityProvider
        Task {
            let result = await provider(catalog)
            self.availability = result
            if let catalog = self.catalog { self.draft.applyDefaults(from: catalog, availability: result) }
        }
    }

    private func checkFolder() {
        folderCheck?.cancel()
        let path = draft.resolvedDirectory
        let exists = folderExists
        guard !draft.directory.isEmpty else {
            draftFolderExists = false
            return
        }
        folderCheck = Task {
            let result = await Task.detached { exists(path) }.value
            guard !Task.isCancelled else { return }
            self.draftFolderExists = result
        }
    }

    /// Opens a session with the draft. Returns its id, to select it.
    @discardableResult
    func open() -> UUID? {
        guard canOpen, let agent = catalog?.agents.first(where: { $0.id == draft.agentId }) else { return nil }
        let session = TerminalSession(agentId: agent.id, agentName: agent.name, workingDirectory: draft.resolvedDirectory)
        list.add(session)
        recordRecent(session.workingDirectory)
        launch(session.id)
        refreshBranch(session.id)
        return session.id
    }

    /// Opens a session of `agent` in `directory` with extra arguments or a first message. Returns its id.
    @discardableResult
    func open(agent: AgentDefinition, directory: String, start: InteractiveStart) -> UUID {
        let session = TerminalSession(agentId: agent.id, agentName: agent.name, workingDirectory: directory)
        list.add(session)
        starts[session.id] = start
        launch(session.id)
        refreshBranch(session.id)
        return session.id
    }

    /// "Conversar com o maestro": the maestro's session with its plan panel.
    @discardableResult
    func openMaestro(agent: AgentDefinition, directory: String, start: InteractiveStart, chat: MaestroChatModel) -> UUID {
        let id = open(agent: agent, directory: directory, start: start)
        maestroChats[id] = chat
        chat.stopSession = { [weak self] in self?.stop(id) }
        chat.begin()
        return id
    }

    /// "Assumir": a session in the task's worktree with the task panel.
    @discardableResult
    func openTakeOver(agent: AgentDefinition, directory: String, start: InteractiveStart, takeOver: TakeOverSession) -> UUID {
        let id = open(agent: agent, directory: directory, start: start)
        takeOvers[id] = takeOver
        return id
    }

    /// The session of a taken over task, if it is still in the sidebar.
    func takeOverSession(orchestraId: String, taskId: String) -> UUID? {
        takeOvers.first { $0.value.orchestraId == orchestraId && $0.value.taskId == taskId && $0.value.choice == nil }?.key
    }

    /// The maestro conversation that became this orchestra.
    func maestroSession(orchestraId: String) -> UUID? {
        maestroChats.first { $0.value.conversation.orchestraId == orchestraId }?.key
    }

    // MARK: Lifecycle

    func restart(_ id: UUID) {
        guard let session = list[id], session.canRestart else { return }
        if session.isAlive, let terminal = terminals[id] {
            pendingRestarts.insert(id)
            list.update(id) { $0.stopRequested() }
            terminal.stop()
            return
        }
        list.update(id) { $0.restart() }
        launch(id)
    }

    func stop(_ id: UUID) {
        guard list[id]?.canStop == true else { return }
        list.update(id) { $0.stopRequested() }
        terminals[id]?.stop()
    }

    // MARK: Review

    func isReviewPanelOpen(_ id: UUID) -> Bool { reviewPanels.contains(id) }

    /// Opens or closes the review panel of a session.
    func toggleReview(_ id: UUID) {
        if reviewPanels.contains(id) {
            reviewPanels.remove(id)
        } else {
            openReview(id)
        }
    }

    @discardableResult
    func openReview(_ id: UUID) -> SessionReviewModel? {
        guard let session = list[id] else { return nil }
        let review = reviews[id] ?? {
            let review = SessionReviewModel(sessionId: id, directory: session.workingDirectory, sessionAgent: session.agentId)
            review.catalogProvider = { [weak self] in self?.catalog }
            configureReview?(review)
            reviews[id] = review
            return review
        }()
        reviewPanels.insert(id)
        review.prepare(suggestedTask: terminals[id]?.typed.suggestedTask ?? "")
        return review
    }

    /// "Colar no terminal": writes the rejected verdict into the session, without Enter, and gives the
    /// keyboard to the terminal so the user can read, edit and send it.
    @discardableResult
    func pasteFeedback(_ id: UUID) -> Bool {
        guard list[id]?.isRunning == true, let terminal = terminals[id],
              let review = reviews[id], let verdict = review.verdict, !verdict.approved else { return false }
        terminal.send(ReviewFeedback.payload(verdict, bracketedPaste: terminal.acceptsBracketedPaste))
        review.markPasted()
        terminal.focus()
        return true
    }

    /// Removes the session from the sidebar, stopping it first. Returns the session to select next.
    func close(_ id: UUID) -> UUID? {
        pendingRestarts.remove(id)
        if let terminal = terminals[id], list[id]?.isAlive == true {
            closing[id] = terminal
            terminal.onExit = { [weak self] _ in self?.closing[id] = nil }
            terminal.stop()
        }
        terminals[id] = nil
        branches[id] = nil
        reviews[id]?.close()
        reviews[id] = nil
        reviewPanels.remove(id)
        maestroChats[id]?.close()
        maestroChats[id] = nil
        takeOvers[id] = nil
        starts[id] = nil
        return list.remove(id)
    }

    /// Quitting: kills every process at once.
    func killAll() {
        for terminal in terminals.values { terminal.killNow() }
        for terminal in closing.values { terminal.killNow() }
    }

    func refreshBranch(_ id: UUID) {
        guard let path = list[id]?.workingDirectory else { return }
        let provider = branchProvider
        Task {
            let branch = await provider(path)
            self.branches[id] = branch
        }
    }

    // MARK: Launch

    private func launch(_ id: UUID) {
        guard let session = list[id] else { return }
        let terminal = terminals[id] ?? makeTerminal(id)
        if let demoLauncher {
            demoLauncher(session, terminal)
            return
        }
        guard let agent = agent(of: session) else {
            list.update(id) { $0.failedToStart("O agente \(session.agentId) não está mais no agents.json.") }
            return
        }
        let searchPath = searchPathProvider
        let start = starts[id] ?? .plain
        Task {
            let path = await searchPath()
            guard self.list[id]?.status == .starting else { return }
            do throws(SessionLaunch.Problem) {
                let launch = try SessionLaunch.make(agent: agent, directory: session.workingDirectory, searchPath: path, start: start)
                if terminal.start(launch) {
                    self.list.update(id) { $0.started(launch) }
                    if start.typedMessage != nil { self.typeFirstMessage(start, into: id) }
                } else {
                    self.list.update(id) { $0.failedToStart("Não foi possível criar o pseudo-terminal.") }
                }
            } catch {
                self.list.update(id) { $0.failedToStart(Self.message(for: error)) }
            }
        }
    }

    /// CLIs without a first message argument get it typed once their screen is up.
    private func typeFirstMessage(_ start: InteractiveStart, into id: UUID) {
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            guard self.list[id]?.isRunning == true, let terminal = self.terminals[id],
                  let payload = start.typedPayload(bracketedPaste: terminal.acceptsBracketedPaste) else { return }
            terminal.send(payload)
        }
    }

    private func makeTerminal(_ id: UUID) -> SessionTerminal {
        let terminal = SessionTerminal()
        terminal.onExit = { [weak self] exit in self?.ended(id, exit) }
        terminal.onTitle = { [weak self] title in self?.list.update(id) { $0.title = title } }
        terminals[id] = terminal
        return terminal
    }

    private func ended(_ id: UUID, _ exit: SessionExit) {
        list.update(id) { $0.ended(exit) }
        maestroChats[id]?.sessionEnded()
        if pendingRestarts.remove(id) != nil {
            list.update(id) { $0.restart() }
            launch(id)
        }
    }

    private static func message(for problem: SessionLaunch.Problem) -> String {
        switch problem {
        case .executableNotFound(let name): "\(name) não foi encontrado no PATH do shell."
        case .folderNotFound(let path): "A pasta \((path as NSString).abbreviatingWithTildeInPath) não existe."
        }
    }

    private func remember() {
        guard let defaults else { return }
        defaults.set(draft.agentId, forKey: Keys.agent)
        defaults.set(draft.directory, forKey: Keys.directory)
    }

    #if DEBUG
    /// Demo and snapshots: adds a session in a given state without a process.
    func addDemo(_ session: TerminalSession, branch: String?) {
        list.add(session)
        branches[session.id] = branch
        _ = makeTerminal(session.id)
    }

    func updateDemo(_ id: UUID, _ change: (inout TerminalSession) -> Void) {
        list.update(id, change)
    }

    /// Demo: the plan panel or the task panel of a demo session.
    func attachDemo(_ id: UUID, chat: MaestroChatModel? = nil, takeOver: TakeOverSession? = nil) {
        maestroChats[id] = chat
        takeOvers[id] = takeOver
    }
    #endif
}
