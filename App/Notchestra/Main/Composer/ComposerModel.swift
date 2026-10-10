import Foundation
import NotchestraCore
import Observation

/// App-side state of the composer (new run). The fields and rules live in `RunComposer` (core);
/// this class reads the disk (git state, agents, recent projects, templates) and starts the run.
@MainActor
@Observable
final class ComposerModel {
    /// "Execução simples" (one review loop) or "Orquestra" (the maestro splits the request).
    enum Mode: String, CaseIterable, Identifiable {
        case single, orchestra
        var id: String { rawValue }
    }

    var mode: Mode = .single {
        didSet {
            guard mode != oldValue else { return }
            startError = nil
            defaults?.set(mode.rawValue, forKey: Keys.mode)
        }
    }

    /// Fields of the orchestra mode (folder and request come from `composer`).
    var orchestra = OrchestraDraft() {
        didSet {
            defaults?.set(orchestra.maxParallel, forKey: Keys.maxParallel)
            defaults?.set(orchestra.maxRounds, forKey: Keys.orchestraRounds)
        }
    }

    var composer = RunComposer() {
        didSet {
            guard composer != oldValue else { return }
            if composer.directory != oldValue.directory {
                startError = nil
                checkProject()
            }
            remember()
        }
    }

    private(set) var project: ProjectReadiness?
    /// The test command found in the chosen folder (nil: none, or still reading).
    private(set) var detectedTestCommand: TestCommand?
    private(set) var hasDetectedTests = false
    private(set) var availability: [String: AgentAvailability] = [:]
    /// Last "Testar" result of each agent, read with the availability.
    private(set) var checkLog = AgentCheckLog()
    private(set) var recentProjects: [RecentProjects.Entry] = []
    private(set) var templates: [RunTemplate] = []
    /// Name of the template loaded last, shown next to the "Modelos" menu.
    private(set) var loadedTemplate: String?
    private(set) var templateError: String?
    /// Precondition error of the last start (shown in the footer).
    private(set) var startError: String?
    private(set) var isStarting = false

    let run: RunViewModel

    // Replaced by the demo, whose projects and agents do not exist on this Mac.
    @ObservationIgnored var projectProvider: @Sendable (String) async -> ProjectReadiness = { path in
        await ProjectReadiness.check(path, ignoredPaths: AppSettings.load().ignoredPaths)
    }
    @ObservationIgnored var availabilityProvider: @Sendable (AgentCatalog) async -> [String: AgentAvailability] = { catalog in
        AgentAvailability.check(catalog, searchPath: await LoginShell.shared.path())
    }
    @ObservationIgnored var recentsProvider: @Sendable ([RunRecord]) -> [RecentProjects.Entry] = { runs in
        RecentProjects.suggestions(runs: runs)
    }
    @ObservationIgnored var recordRecent: @Sendable (String) -> Void = { path in
        try? RecentProjects.record(path)
    }
    /// Detects the test command of a folder (replaced by the demo).
    @ObservationIgnored var testCommandProvider: @Sendable (String) async -> TestCommand? = { path in
        let search = await LoginShell.shared.path()
        return TestCommand.detect(in: URL(fileURLWithPath: path)) { AgentRunner.locate($0, searchPath: search) != nil }
    }
    /// The test commands typed per project (settings.json). Nil for the demo, which saves nothing.
    @ObservationIgnored var settingsURL: URL? = AppSettings.defaultURL
    @ObservationIgnored var templateStore = TemplateStore()
    /// Replaces `run.start` in the debug interaction check, which must not call agents.
    @ObservationIgnored var launchOverride: ((ReviewLoopConfig) -> Void)?
    /// Off for the demo, whose catalog is given to the run view model directly.
    @ObservationIgnored var reloadsAgents = true
    /// Remembers folder, agents and rounds between launches. Nil for the demo.
    @ObservationIgnored var defaults: UserDefaults?
    /// Orchestra context from the window: whether one runs, routing.json and the agent limits.
    @ObservationIgnored var orchestraInProgress: () -> Bool = { false }
    @ObservationIgnored var orchestraPolicy: () -> Result<RoutingPolicy, OrchestraModel.PolicyError> = { .success(.standard) }
    @ObservationIgnored var usageSnapshots: () -> [String: UsageSnapshot] = { [:] }
    /// Replaced by the demo, so a test on this Mac does not change the snapshots.
    @ObservationIgnored var checkLogProvider: @Sendable () -> AgentCheckLog = { AgentCheckLog.load() }
    /// Starts the orchestra (the window model goes to its score).
    @ObservationIgnored var launchOrchestra: ((OrchestraConfig, [String: AgentStatus]) -> Void)?
    /// "Conversar com o maestro" (the window model opens the maestro's session).
    @ObservationIgnored var launchConversation: ((OrchestraConfig, [String: AgentStatus]) -> Void)?

    @ObservationIgnored private var projectCheck: Task<Void, Never>?

    init(run: RunViewModel, defaults: UserDefaults? = .standard) {
        self.run = run
        self.defaults = defaults
        if let defaults {
            composer = RunComposer(
                directory: defaults.string(forKey: Keys.directory) ?? "",
                executor: defaults.string(forKey: Keys.executor) ?? "",
                reviewer: defaults.string(forKey: Keys.reviewer) ?? "",
                maxRounds: (defaults.object(forKey: Keys.maxRounds) as? Int) ?? ReviewLoopConfig.defaultMaxRounds
            )
            mode = defaults.string(forKey: Keys.mode).flatMap(Mode.init(rawValue:)) ?? .single
            orchestra = OrchestraDraft(
                maxParallel: (defaults.object(forKey: Keys.maxParallel) as? Int) ?? 3,
                maxRounds: (defaults.object(forKey: Keys.orchestraRounds) as? Int) ?? OrchestraConfig.defaultMaxRounds
            )
        }
    }

    private enum Keys {
        static let directory = "newRun.directory"
        static let executor = "newRun.executor"
        static let reviewer = "newRun.reviewer"
        static let maxRounds = "newRun.maxRounds"
        static let mode = "newRun.mode"
        static let maxParallel = "newOrchestra.maxParallel"
        static let orchestraRounds = "newOrchestra.maxRounds"
    }

    // MARK: Derived

    var catalog: AgentCatalog? { run.catalog }

    /// Readiness of the folder chosen now (nil while it is being read).
    var currentProject: ProjectReadiness? { composer.readiness(project) }

    var blockers: [RunComposer.Blocker] {
        composer.blockers(catalog: catalog, project: project, availability: availability, runInProgress: run.state.isActive)
    }

    var warnings: [RunComposer.Warning] { composer.warnings(project: project) }

    var canStart: Bool {
        switch mode {
        case .single: blockers.isEmpty && !isStarting
        case .orchestra: orchestraBlockers.isEmpty && !isStarting
        }
    }

    // MARK: Orchestra

    /// What the router knows of each agent: installed, whether its last test failed and the latest limits.
    var agentStatuses: [String: AgentStatus] {
        let snapshots = usageSnapshots()
        var statuses: [String: AgentStatus] = [:]
        for agent in catalog?.agents ?? [] {
            statuses[agent.id] = AgentStatus(
                isInstalled: availability[agent.id].map(\.isInstalled),
                failedLastCheck: checkLog.failedLastCheck(agent),
                usage: snapshots[agent.id]
            )
        }
        return statuses
    }

    /// The maestro the router picks now, or why there is none.
    var maestro: String? {
        guard let catalog, case .success(let policy) = orchestraPolicy() else { return nil }
        return Router(policy: policy, catalog: catalog, statuses: agentStatuses).maestro()
    }

    private var routingError: String? {
        if case .failure(let error) = orchestraPolicy() { return error.description }
        return nil
    }

    var orchestraBlockers: [OrchestraDraft.Blocker] {
        orchestra.blockers(composer: composer, project: project, maestro: maestro, routingError: routingError,
                           orchestraInProgress: orchestraInProgress())
    }

    /// "Conversar com o maestro": like the orchestra, but the request may be empty.
    var conversationBlockers: [OrchestraDraft.Blocker] {
        orchestra.blockers(composer: composer, project: project, maestro: maestro, routingError: routingError,
                           orchestraInProgress: orchestraInProgress(), conversation: true)
    }

    var canConverse: Bool { mode == .orchestra && conversationBlockers.isEmpty && !isStarting }

    /// Opens the maestro in a session to build the plan talking.
    func converse() {
        guard canConverse, let config = orchestra.makeConfig(
            composer: composer, project: project, maestro: maestro, routingError: routingError,
            orchestraInProgress: orchestraInProgress(), conversation: true
        ) else { return }
        startError = nil
        isStarting = true
        recordRecent(config.workingDirectory)
        launchConversation?(config, agentStatuses)
    }

    var orchestraWarnings: [OrchestraDraft.Warning] { orchestra.warnings(composer: composer, project: project) }

    func orchestraStarted() {
        isStarting = false
        startError = nil
        loadedTemplate = nil
        composer.task = ""
    }

    func orchestraFailed(_ message: String) {
        isStarting = false
        startError = message
    }

    // MARK: Loading

    /// Called when the composer opens: agents, availability, recent projects, templates and git state.
    func prepare(runs: [RunRecord]) {
        if reloadsAgents { run.reloadAgents() }
        if let catalog { composer.applyDefaults(from: catalog) }
        recentProjects = recentsProvider(runs)
        loadTemplates()
        refreshAvailability()
        checkProject()
    }

    func refreshAvailability() {
        guard let catalog else { return }
        checkLog = checkLogProvider()
        let provider = availabilityProvider
        Task {
            let result = await provider(catalog)
            self.availability = result
        }
    }

    /// Reads the git state again (also when the window comes back to the front, after a commit elsewhere).
    func checkProject() {
        projectCheck?.cancel()
        guard !composer.directory.isEmpty else {
            project = nil
            detectedTestCommand = nil
            hasDetectedTests = false
            return
        }
        let path = composer.resolvedDirectory
        let provider = projectProvider
        let tests = testCommandProvider
        if let settingsURL {
            orchestra.testCommand = AppSettings.load(from: settingsURL).testCommand(for: path) ?? ""
        }
        projectCheck = Task {
            let readiness = await provider(path)
            guard !Task.isCancelled else { return }
            self.project = readiness
            let detected = await tests(path)
            guard !Task.isCancelled else { return }
            self.detectedTestCommand = detected
            self.hasDetectedTests = true
        }
    }

    // MARK: Editing

    func chooseProject(_ path: String) {
        composer.directory = path
    }

    func loadTemplate(_ template: RunTemplate) {
        composer.apply(template)
        if let catalog { composer.applyDefaults(from: catalog) }
        loadedTemplate = template.name
    }

    func saveTemplate(named name: String, includingProject: Bool) {
        do {
            let saved = try templateStore.save(composer.template(named: name, includingProject: includingProject))
            loadedTemplate = saved.name
            loadTemplates()
        } catch {
            templateError = "Não foi possível salvar o modelo: \(error.localizedDescription)"
        }
    }

    func deleteTemplate(_ template: RunTemplate) {
        do {
            try templateStore.delete(id: template.id)
            if loadedTemplate == template.name { loadedTemplate = nil }
            loadTemplates()
        } catch {
            templateError = "Não foi possível apagar o modelo: \(error.localizedDescription)"
        }
    }

    private func loadTemplates() {
        do {
            templates = try templateStore.load()
            templateError = nil
        } catch {
            templates = []
            templateError = "Não foi possível ler templates.json: \(error.description)"
        }
    }

    // MARK: Start

    func start() {
        if mode == .orchestra {
            guard canStart, let config = orchestra.makeConfig(
                composer: composer, project: project, maestro: maestro, routingError: routingError,
                orchestraInProgress: orchestraInProgress()
            ) else { return }
            startError = nil
            isStarting = true
            recordRecent(config.workingDirectory)
            saveTestCommand(config.testCommand, for: config.workingDirectory)
            launchOrchestra?(config, agentStatuses)
            return
        }
        guard canStart,
              let config = composer.makeConfig(catalog: catalog, project: project, availability: availability, runInProgress: run.state.isActive)
        else { return }
        startError = nil
        isStarting = true
        recordRecent(config.workingDirectory)
        if let launchOverride { launchOverride(config) } else { run.start(config) }
    }

    /// The typed test command is kept for the folder (next orchestras, the CLI).
    private func saveTestCommand(_ line: String?, for path: String) {
        guard let settingsURL else { return }
        var settings = AppSettings.load(from: settingsURL)
        guard settings.testCommand(for: path) != line else { return }
        settings.setTestCommand(line, for: path)
        try? settings.save(to: settingsURL)
    }

    /// The live run state changed. A precondition failure keeps the composer open with the error.
    func runPhaseChanged(_ phase: RunState.Phase) {
        guard isStarting else { return }
        switch phase {
        case .failed(let message):
            isStarting = false
            startError = message
        case .running, .finished:
            isStarting = false
        case .idle, .starting:
            break
        }
    }

    /// The run was accepted: clear the text for the next one, keep folder, agents and rounds.
    func runStarted() {
        isStarting = false
        startError = nil
        loadedTemplate = nil
        composer.task = ""
        composer.setCriteria([])
    }

    private func remember() {
        guard let defaults else { return }
        defaults.set(composer.directory, forKey: Keys.directory)
        defaults.set(composer.executor, forKey: Keys.executor)
        defaults.set(composer.reviewer, forKey: Keys.reviewer)
        defaults.set(composer.maxRounds, forKey: Keys.maxRounds)
    }
}
