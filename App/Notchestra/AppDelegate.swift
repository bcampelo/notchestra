import AppKit
import NotchestraCore
import os

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let viewModel: RunViewModel
    let mainModel: MainWindowModel
    let opener: MainWindowOpener
    /// Global shortcut that opens the main window (Ajustes).
    let shortcuts: ShortcutSettingsModel
    /// Claude status line setup (Ajustes > Limites de uso).
    let claudeLimits = ClaudeLimitsModel()
    /// First use assistant (window "Configurar agentes").
    let setup: SetupWizardModel
    let ignoredPaths = IgnoredPathsModel()
    let pullRequestSettings = PullRequestSettingsModel()
    /// Limits of each agent: sidebar, composer and the idle island.
    let usage: UsageModel
    /// Orchestras: sidebar "Orquestras", the composer and the island.
    let orchestras: OrchestraModel
    private var notchController: NotchController?
    private let notifier = RunNotifier()
    private let log = Logger(subsystem: "dev.notchestra.Notchestra", category: "app")

    override init() {
        viewModel = RunViewModel()
        let usage = UsageModel()
        self.usage = usage
        let orchestras = OrchestraModel()
        self.orchestras = orchestras
        mainModel = MainWindowModel(run: viewModel, usage: usage, orchestras: orchestras)
        opener = MainWindowOpener(model: mainModel)
        setup = SetupWizardModel(claudeLimits: claudeLimits)
        #if DEBUG
        // The debug check must not change (or fight over) the shortcut saved by the user.
        if CommandLine.arguments.contains("--check-integrations") {
            shortcuts = ShortcutSettingsModel(
                registrar: IntegrationCheck.registrar, url: nil,
                settings: AppSettings(openWindowShortcut: IntegrationCheck.hotKey)
            )
            super.init()
            return
        }
        #endif
        shortcuts = ShortcutSettingsModel(registrar: GlobalHotKey())
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEBUG
        if let index = CommandLine.arguments.firstIndex(of: "--snapshot"), index + 1 < CommandLine.arguments.count {
            IslandSnapshots.render(to: URL(fileURLWithPath: CommandLine.arguments[index + 1]))
            NSApp.terminate(nil)
            return
        }
        if let index = CommandLine.arguments.firstIndex(of: "--snapshot-screens"), index + 1 < CommandLine.arguments.count {
            let filter = CommandLine.arguments.firstIndex(of: "--snapshot-filter")
                .flatMap { CommandLine.arguments.indices.contains($0 + 1) ? CommandLine.arguments[$0 + 1] : nil }
            let set = CommandLine.arguments.firstIndex(of: "--snapshot-set")
                .flatMap { CommandLine.arguments.indices.contains($0 + 1) ? CommandLine.arguments[$0 + 1] : nil }
            WindowSnapshots.render(to: URL(fileURLWithPath: CommandLine.arguments[index + 1]), only: filter, set: set)
            NSApp.terminate(nil)
            return
        }
        // Background of the DMG window, committed in packaging/dmg/ (scripts/release.sh).
        if let index = CommandLine.arguments.firstIndex(of: "--render-dmg-background"), index + 1 < CommandLine.arguments.count {
            DMGBackgroundView.render(to: URL(fileURLWithPath: CommandLine.arguments[index + 1]))
            NSApp.terminate(nil)
            return
        }
        if CommandLine.arguments.contains("--check-composer") {
            exit(ComposerInteractionCheck.run())
        }
        if let index = CommandLine.arguments.firstIndex(of: "--check-sessions"), index + 1 < CommandLine.arguments.count {
            exit(SessionCheck.run(repo: URL(fileURLWithPath: CommandLine.arguments[index + 1])))
        }
        #endif
        // `--demo-orchestra` plays the scripted orchestra for the video (no agent is called), in
        // Debug and Release builds; the first use assistant stays out of the recording.
        let playsDemo = CommandLine.arguments.contains("--demo-orchestra")
        let offersSetup = !playsDemo && FirstRunSetup.shouldOffer(
            agentsFileExists: FileManager.default.fileExists(atPath: AgentCatalog.defaultURL.path), settings: AppSettings.load()
        )
        installDefaultAgents()
        viewModel.reloadAgents()
        configureSetup()
        if offersSetup {
            try? FirstRunSetup.record(.pending)
            opener.openSetup()
        }
        notifier.requestAuthorization()
        viewModel.onRunEnded = { [notifier, mainModel] state in
            notifier.notify(state)
            Task { await mainModel.refresh() }
        }
        viewModel.onRunStarted = { [mainModel] runId in mainModel.liveRunStarted(runId) }
        // Deferred out of the island's tap gesture: `openWindow` called while another hosting view
        // (the notch panel) is handling the click does nothing.
        viewModel.onOpenWindow = { [opener] route in Task { opener.open(route) } }
        shortcuts.onPress = { [opener] in opener.open() }
        orchestras.onEvent = { [viewModel, notifier, mainModel, orchestras] event, state in
            viewModel.setOrchestra(state)
            // The demo shows in the window and the island only: no system notification in the video.
            let notifies = !orchestras.isDemo
            if case .finished = event {
                if notifies { notifier.notify(orchestra: state) }
                Task { await mainModel.refresh() }
            }
            if notifies, case .approvalRequested(let request) = event { notifier.notify(approval: request, state: state) }
        }
        orchestras.onDemoEnded = { [viewModel] in viewModel.reloadAgents() }
        orchestras.onStage = { [viewModel] stage in viewModel.setOrchestraStage(stage) }
        viewModel.onApproveOrchestraPlan = { [orchestras] in orchestras.approvePlan(nil, channel: "island") }
        viewModel.onRespondOrchestra = { [orchestras] request, option in orchestras.respond(to: request, option: option, channel: "island") }
        shortcuts.activate()
        usage.catalogProvider = { [weak viewModel] in viewModel?.catalog }
        claudeLimits.onChange = { [usage] in usage.refreshAll() }
        usage.start()
        #if DEBUG
        // The check hosts the island views in its own window; the real notch would answer to the
        // same check anchors.
        if !CommandLine.arguments.contains("--check-integrations") {
            notchController = NotchController(viewModel: viewModel, usage: usage)
        }
        #else
        notchController = NotchController(viewModel: viewModel, usage: usage)
        #endif
        #if DEBUG
        // `open Notchestra.app --args --demo approve|reject` plays a fake run (no agents called).
        if let index = CommandLine.arguments.firstIndex(of: "--demo") {
            let mode = CommandLine.arguments.dropFirst(index + 1).first
            DemoRun.play(on: viewModel, approve: mode != "reject")
        }
        if CommandLine.arguments.contains("--check-integrations") {
            IntegrationCheck.start(app: self)
        }
        #endif
        if playsDemo { playOrchestraDemo() }
    }

    /// The scripted orchestra of the demo mode (`DemoOrchestraScript`), in the main window and the
    /// island: fake agents, about 40 s, nothing called nor written. Not while a real orchestra runs.
    func playOrchestraDemo() {
        guard !orchestras.isRunning || orchestras.isDemo else { return }
        // Names, colors and seats of the demo agents; `onDemoEnded` puts agents.json back.
        viewModel.setCatalog(DemoOrchestraScript.catalog)
        orchestras.showsPit = true
        orchestras.playDemo()
        opener.open(.orchestra(DemoOrchestraScript.orchestraId))
    }

    /// Quitting with sessions running asks first; confirming kills them. Closing the window does not
    /// get here (the app keeps running in the menu bar with the sessions alive).
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let sessions = mainModel.sessions
        guard case .ask(let title, let message) = SessionQuitPolicy.decide(sessions.list) else {
            sessions.killAll()
            return .terminateNow
        }
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Encerrar e sair")
        alert.addButton(withTitle: "Cancelar")
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return .terminateCancel }
        sessions.killAll()
        return .terminateNow
    }

    /// The assistant reloads the agents after writing and hands the demo to the composer.
    private func configureSetup() {
        opener.onSetupOpened = { [setup] in setup.start() }
        setup.onClose = { [opener] in opener.closeSetup() }
        setup.onWrote = { [viewModel, mainModel, usage] in
            viewModel.reloadAgents()
            mainModel.agents.reload()
            usage.refreshAll()
        }
        setup.onStartDemo = { [opener, mainModel] url, request in
            opener.open(.composer)
            mainModel.composer.mode = .orchestra
            mainModel.composer.composer = RunComposer(directory: url.path, task: request)
        }
    }

    /// First use: copies the bundled examples/agents.json to Application Support.
    private func installDefaultAgents() {
        guard let example = Bundle.main.url(forResource: "agents", withExtension: "json") else {
            log.error("agents.json is missing from the app bundle")
            return
        }
        do {
            if try AgentCatalog.installDefaultIfNeeded(from: example) {
                log.info("Created \(AgentCatalog.defaultURL.path, privacy: .public)")
            }
        } catch {
            log.error("Could not create agents.json: \(error.localizedDescription, privacy: .public)")
        }
    }
}
