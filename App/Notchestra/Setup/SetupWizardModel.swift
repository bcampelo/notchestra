import Foundation
import NotchestraCore
import Observation

/// The first use assistant (three screens): detect the CLIs, write agents.json, routing.json and
/// models.json, and offer an example orchestra. The rules live in the core (`CLIDetector`,
/// `AgentSetup`, `SetupFiles`, `DemoProject`, `FirstRunSetup`); this class runs them and keeps
/// what the screens show.
@MainActor
@Observable
final class SetupWizardModel {
    enum Step: Int, CaseIterable, Identifiable {
        case agents, files, demo
        var id: Int { rawValue }

        var title: String {
            switch self {
            case .agents: "Agentes"
            case .files: "Arquivos"
            case .demo: "Primeira orquestra"
            }
        }
    }

    enum DemoState: Equatable {
        case idle
        case creating
        case failed(String)
    }

    var step: Step = .agents
    private(set) var detections: [CLIDetection] = []
    private(set) var isDetecting = false
    /// CLI ids that go into agents.json. Starts with the suggested ones after each detection.
    var selected: Set<String> = [] {
        didSet { if selected != oldValue { refreshPlan() } }
    }
    private(set) var setup: AgentSetup
    /// What writing will do (refreshed when the selection changes and when the files screen opens).
    private(set) var plan: SetupFiles.Plan
    /// The plan that was written, for the banner of the last screen.
    private(set) var written: SetupFiles.Plan?
    private(set) var writeError: String?
    private(set) var demo: DemoState = .idle

    let claudeLimits: ClaudeLimitsModel

    @ObservationIgnored var detector: @Sendable () async -> [CLIDetection] = {
        await CLIDetector(searchPath: await LoginShell.shared.path()).detect()
    }
    @ObservationIgnored var templates: AgentCatalog
    @ObservationIgnored var files: SetupFiles
    /// Where the progress (`FirstRunSetup.Progress`) is saved. Nil for the snapshots.
    @ObservationIgnored var settingsURL: URL? = AppSettings.defaultURL
    @ObservationIgnored var demoURL = DemoProject.defaultURL
    @ObservationIgnored var createDemo: @Sendable (URL) async throws(DemoProject.CreateError) -> DemoProject.Outcome = { url in
        try await DemoProject.create(at: url)
    }
    /// After writing: the app reloads the agents.
    @ObservationIgnored var onWrote: (() -> Void)?
    /// The demo is ready: open the composer on it with the request.
    @ObservationIgnored var onStartDemo: ((URL, String) -> Void)?
    /// Closes the assistant's window.
    @ObservationIgnored var onClose: (() -> Void)?

    init(claudeLimits: ClaudeLimitsModel, templates: AgentCatalog? = nil, files: SetupFiles = SetupFiles()) {
        self.claudeLimits = claudeLimits
        self.templates = templates ?? Self.bundledTemplates()
        self.files = files
        let empty = AgentSetup.build(detections: [], selected: [], templates: self.templates)
        setup = empty
        plan = files.plan(empty)
    }

    /// The bundled examples/agents.json, the entries the assistant picks from.
    static func bundledTemplates() -> AgentCatalog {
        guard let url = Bundle.main.url(forResource: "agents", withExtension: "json"),
              let catalog = try? AgentCatalog.load(from: url)
        else { return AgentCatalog(agents: []) }
        return catalog
    }

    /// Opening the window: back to the first screen and a fresh detection.
    func start() {
        step = .agents
        written = nil
        writeError = nil
        demo = .idle
        claudeLimits.refresh()
        detect()
    }

    func detect() {
        guard !isDetecting else { return }
        isDetecting = true
        Task {
            let found = await detector()
            apply(found)
        }
    }

    /// Shows a detection (also used by the snapshots, without running anything).
    func apply(_ found: [CLIDetection]) {
        detections = found
        isDetecting = false
        selected = Set(found.filter(\.isSuggested).map(\.id))
        refreshPlan()
    }

    func toggle(_ id: String) {
        if selected.contains(id) { selected.remove(id) } else { selected.insert(id) }
    }

    private func refreshPlan() {
        setup = AgentSetup.build(detections: detections, selected: selected, templates: templates)
        plan = files.plan(setup)
    }

    // MARK: Navigation

    func goToFiles() {
        refreshPlan()
        writeError = nil
        step = .files
    }

    func back() {
        guard let previous = Step(rawValue: step.rawValue - 1) else { return }
        step = previous
    }

    /// Backs up what existed and writes the three files, then goes to the last screen.
    func write() {
        writeError = nil
        do throws(SetupFiles.WriteError) {
            written = try files.write(setup)
            recordProgress(.done)
            onWrote?()
            step = .demo
        } catch {
            switch error {
            case .nothingToWrite:
                writeError = "Nenhum agente escolhido. Volte e marque pelo menos um."
            case .unwritable(let path, let reason):
                writeError = "Não deu para gravar \((path as NSString).abbreviatingWithTildeInPath): \(reason)"
            }
        }
        refreshPlan()
    }

    /// Creates (or reuses) the demo repository and hands it to the composer.
    func startDemo() {
        guard demo != .creating else { return }
        demo = .creating
        let url = demoURL
        let create = createDemo
        Task {
            do throws(DemoProject.CreateError) {
                _ = try await create(url)
                demo = .idle
                recordProgress(.done)
                onStartDemo?(url, DemoProject.request)
                onClose?()
            } catch {
                switch error {
                case .folderInUse(let path):
                    demo = .failed("A pasta \((path as NSString).abbreviatingWithTildeInPath) já existe e não é o projeto de demonstração. Nada foi alterado.")
                case .failed(let reason):
                    demo = .failed("Não deu para criar o projeto: \(reason)")
                }
            }
        }
    }

    /// "Pular" on the last screen, or closing after writing.
    func finish() {
        recordProgress(.done)
        onClose?()
    }

    /// "Cancelar" before writing: nothing changes; on a first launch it opens again next time.
    func cancel() {
        onClose?()
    }

    private func recordProgress(_ progress: FirstRunSetup.Progress) {
        guard let settingsURL else { return }
        try? FirstRunSetup.record(progress, settingsURL: settingsURL)
    }

    // MARK: Summary

    /// Shown instead of `files.directory` (the snapshots write to a temporary folder).
    @ObservationIgnored var displayDirectory: String?

    /// A path under `files.directory` as the user knows it (`~/Library/Application Support/Notchestra/…`).
    func displayPath(_ url: URL) -> String {
        let base = files.directory.path
        if let shown = displayDirectory, url.path.hasPrefix(base) {
            return shown + url.path.dropFirst(base.count)
        }
        return (url.path as NSString).abbreviatingWithTildeInPath
    }

    /// Whether the Claude limits offer appears (Claude goes into agents.json and the status line is off).
    var offersClaudeLimits: Bool {
        setup.agentsByCLI["claude"]?.isEmpty == false
    }
}
