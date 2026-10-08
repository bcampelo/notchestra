import AppKit
import NotchestraCore
import os

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let viewModel: RunViewModel
    let mainModel: MainWindowModel
    private var notchController: NotchController?
    private let notifier = RunNotifier()
    private let log = Logger(subsystem: "dev.notchestra.Notchestra", category: "app")

    override init() {
        viewModel = RunViewModel()
        mainModel = MainWindowModel(run: viewModel)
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
            WindowSnapshots.render(to: URL(fileURLWithPath: CommandLine.arguments[index + 1]), only: filter)
            NSApp.terminate(nil)
            return
        }
        if CommandLine.arguments.contains("--check-composer") {
            exit(ComposerInteractionCheck.run())
        }
        #endif
        installDefaultAgents()
        viewModel.reloadAgents()
        notifier.requestAuthorization()
        viewModel.onRunEnded = { [notifier, mainModel] state in
            notifier.notify(state)
            Task { await mainModel.refresh() }
        }
        viewModel.onRunStarted = { [mainModel] runId in mainModel.liveRunStarted(runId) }
        notchController = NotchController(viewModel: viewModel)
        #if DEBUG
        // `open Notchestra.app --args --demo approve|reject` plays a fake run (no agents called).
        if let index = CommandLine.arguments.firstIndex(of: "--demo") {
            let mode = CommandLine.arguments.dropFirst(index + 1).first
            DemoRun.play(on: viewModel, approve: mode != "reject")
        }
        #endif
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
