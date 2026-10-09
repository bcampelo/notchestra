import AppKit
import Foundation
import NotchestraCore
import Observation

/// App-side state of the agents page: the agents from agents.json, whether each executable is found,
/// its version, the last test and the edits not saved yet. Validation and saving live in the core
/// (`AgentDraft`, `AgentCatalogFile`, `AgentCheck`, `AgentVersion`).
@MainActor
@Observable
final class AgentsModel {
    /// Result of the `--version` lookup.
    enum Version: Equatable {
        case checking
        case none
        case version(String)
    }

    struct TestRecord: Equatable {
        let result: AgentCheck.Result
        let date: Date
    }

    /// agents.json. Replaced by the demo.
    var url: URL

    private(set) var catalog: AgentCatalog?
    private(set) var loadError: String?
    private(set) var hasLoaded = false
    private(set) var availability: [String: AgentAvailability] = [:]
    private(set) var versions: [String: Version] = [:]
    private(set) var tests: [String: TestRecord] = [:]
    private(set) var testing: Set<String> = []
    /// Edits by agent id. Kept when switching agents, dropped on save or revert.
    private(set) var drafts: [String: AgentDraft] = [:]
    /// Error of the last save, by agent id.
    private(set) var saveErrors: [String: String] = [:]
    /// Agent saved last, for a short confirmation.
    private(set) var justSaved: String?

    var selectedId: String?

    // Replaced by the demo, whose agents do not exist on this Mac.
    @ObservationIgnored var availabilityProvider: @Sendable (AgentCatalog) async -> [String: AgentAvailability] = { catalog in
        AgentAvailability.check(catalog, searchPath: await LoginShell.shared.path())
    }
    @ObservationIgnored var versionProvider: @Sendable (AgentDefinition) async -> String? = { agent in
        await AgentVersion.read(agent)
    }
    @ObservationIgnored var checkProvider: @Sendable (AgentDefinition) async throws -> AgentCheck.Result = { agent in
        try await AgentCheck.run(agent)
    }
    /// Called with the saved catalog, so the composer and the island see the change.
    @ObservationIgnored var onSaved: ((AgentCatalog) -> Void)?
    /// Where test results are kept for the orchestra router. Nil (the demo) keeps them in memory.
    @ObservationIgnored var checkLogURL: URL? = AgentCheckLog.defaultURL

    @ObservationIgnored private var testTasks: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var statusTask: Task<Void, Never>?
    @ObservationIgnored private var savedTimer: Task<Void, Never>?

    init(url: URL = AgentCatalog.defaultURL) {
        self.url = url
    }

    // MARK: Derived

    var agents: [AgentDefinition] { catalog?.agents ?? [] }

    var selectedAgent: AgentDefinition? {
        agents.first { $0.id == selectedId }
    }

    func health(of id: String) -> AgentHealth {
        AgentHealth.resolve(availability: availability[id], check: tests[id]?.result, isTesting: testing.contains(id))
    }

    func draft(for agent: AgentDefinition) -> AgentDraft {
        drafts[agent.id] ?? AgentDraft(agent)
    }

    func isModified(_ agent: AgentDefinition) -> Bool {
        drafts[agent.id]?.isModified(from: agent) ?? false
    }

    func canSave(_ agent: AgentDefinition) -> Bool {
        guard let draft = drafts[agent.id] else { return false }
        return draft.isValid && draft.isModified(from: agent)
    }

    // MARK: Loading

    /// Reads agents.json again (also when the window comes back to the front, after an edit elsewhere).
    /// Lookups and versions are refreshed only when the agents changed.
    func reload() {
        let previous = catalog
        do {
            let catalog = try AgentCatalog.load(from: url)
            self.catalog = catalog
            loadError = nil
            // Drafts of removed agents, or that now match the file, are dropped.
            drafts = drafts.filter { id, draft in
                catalog.agents.first { $0.id == id }.map { draft.isModified(from: $0) } ?? false
            }
            if selectedId == nil || !catalog.agents.contains(where: { $0.id == selectedId }) {
                selectedId = catalog.agents.first?.id
            }
            if catalog != previous { refreshStatus() }
        } catch {
            catalog = nil
            loadError = error.description
        }
        hasLoaded = true
    }

    /// Looks up every executable again and reads the versions of the ones found.
    func refreshStatus() {
        guard let catalog else { return }
        statusTask?.cancel()
        availability = [:]
        versions = Dictionary(uniqueKeysWithValues: catalog.agents.map { ($0.id, Version.checking) })
        let availabilityProvider = availabilityProvider
        let versionProvider = versionProvider
        statusTask = Task {
            let found = await availabilityProvider(catalog)
            guard !Task.isCancelled else { return }
            self.availability = found
            await withTaskGroup(of: (String, Version).self) { group in
                for agent in catalog.agents {
                    guard found[agent.id]?.isInstalled == true else {
                        group.addTask { (agent.id, .none) }
                        continue
                    }
                    group.addTask { (agent.id, await versionProvider(agent).map(Version.version) ?? .none) }
                }
                for await (id, version) in group where !Task.isCancelled {
                    self.versions[id] = version
                }
            }
        }
    }

    // MARK: Test

    /// Runs the saved definition (not the draft): the test checks what a run would use.
    func test(_ id: String) {
        guard let agent = agents.first(where: { $0.id == id }), !testing.contains(id) else { return }
        testing.insert(id)
        let provider = checkProvider
        let logURL = checkLogURL
        testTasks[id] = Task {
            let result = try? await provider(agent)
            self.testing.remove(id)
            self.testTasks[id] = nil
            if let result {
                let date = Date()
                self.tests[id] = TestRecord(result: result, date: date)
                if let logURL { try? AgentCheckLog.record(result, for: agent, at: date, url: logURL) }
            }
        }
    }

    func cancelTest(_ id: String) {
        testTasks[id]?.cancel()
    }

    // MARK: Editing

    func update(_ draft: AgentDraft) {
        drafts[draft.id] = draft
        saveErrors[draft.id] = nil
    }

    func revert(_ id: String) {
        drafts[id] = nil
        saveErrors[id] = nil
    }

    func save(_ id: String) {
        guard let original = agents.first(where: { $0.id == id }), canSave(original),
              let agent = drafts[id]?.makeDefinition()
        else { return }
        do {
            let saved = try AgentCatalogFile.save(agent, to: url)
            drafts[id] = nil
            saveErrors[id] = nil
            let executableChanged = original.executable != agent.executable || original.environment != agent.environment
            catalog = saved
            // A new definition makes the old test meaningless.
            tests[id] = nil
            if executableChanged { refreshStatus() }
            onSaved?(saved)
            showSaved(id)
        } catch {
            saveErrors[id] = error.description
        }
    }

    private func showSaved(_ id: String) {
        justSaved = id
        savedTimer?.cancel()
        savedTimer = Task {
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            self.justSaved = nil
        }
    }

    // MARK: File

    /// Opens agents.json in the default app for JSON, or TextEdit when there is none.
    func openInEditor() {
        if NSWorkspace.shared.urlForApplication(toOpen: url) != nil {
            NSWorkspace.shared.open(url)
        } else if let textEdit = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.TextEdit") {
            NSWorkspace.shared.open([url], withApplicationAt: textEdit, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    func showInFinder() {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }
}
