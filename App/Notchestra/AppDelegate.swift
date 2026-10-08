import AppKit
import NotchestraCore
import os

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let log = Logger(subsystem: "dev.notchestra.Notchestra", category: "app")

    func applicationDidFinishLaunching(_ notification: Notification) {
        installDefaultAgents()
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
