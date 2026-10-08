import Foundation
import NotchestraCore
import Observation

/// App-side state of the composer (new run). The fields and rules live in `RunComposer` (core);
/// this class reads the disk (git state, agents, recent projects, templates) and starts the run.
@MainActor
@Observable
final class ComposerModel {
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
    private(set) var availability: [String: AgentAvailability] = [:]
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
        await ProjectReadiness.check(path)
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
    @ObservationIgnored var templateStore = TemplateStore()
    /// Replaces `run.start` in the debug interaction check, which must not call agents.
    @ObservationIgnored var launchOverride: ((ReviewLoopConfig) -> Void)?
    /// Off for the demo, whose catalog is given to the run view model directly.
    @ObservationIgnored var reloadsAgents = true
    /// Remembers folder, agents and rounds between launches. Nil for the demo.
    @ObservationIgnored var defaults: UserDefaults?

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
        }
    }

    private enum Keys {
        static let directory = "newRun.directory"
        static let executor = "newRun.executor"
        static let reviewer = "newRun.reviewer"
        static let maxRounds = "newRun.maxRounds"
    }

    // MARK: Derived

    var catalog: AgentCatalog? { run.catalog }

    /// Readiness of the folder chosen now (nil while it is being read).
    var currentProject: ProjectReadiness? { composer.readiness(project) }

    var blockers: [RunComposer.Blocker] {
        composer.blockers(catalog: catalog, project: project, availability: availability, runInProgress: run.state.isActive)
    }

    var warnings: [RunComposer.Warning] { composer.warnings(project: project) }

    var canStart: Bool { blockers.isEmpty && !isStarting }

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
            return
        }
        let path = composer.resolvedDirectory
        let provider = projectProvider
        projectCheck = Task {
            let readiness = await provider(path)
            guard !Task.isCancelled else { return }
            self.project = readiness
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
        guard canStart,
              let config = composer.makeConfig(catalog: catalog, project: project, availability: availability, runInProgress: run.state.isActive)
        else { return }
        startError = nil
        isStarting = true
        recordRecent(config.workingDirectory)
        if let launchOverride { launchOverride(config) } else { run.start(config) }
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
