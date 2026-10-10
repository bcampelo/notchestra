import Foundation

/// When the app opens the first use assistant by itself.
///
/// A Mac without agents.json gets it at launch and the setting turns `pending`; it stays pending
/// (and opens again at the next launch) until the assistant writes the files or the user skips
/// it. Users from before the assistant (agents.json exists, no setting) are not bothered: they
/// open it from Ajustes > "Configurar agentes de novo".
public enum FirstRunSetup {
    public enum Progress: String, Codable, Sendable, Equatable {
        case pending
        case done
    }

    /// Whether to open the assistant at launch. `agentsFileExists` is checked before the bundled
    /// example is copied.
    public static func shouldOffer(agentsFileExists: Bool, settings: AppSettings) -> Bool {
        switch settings.agentSetup {
        case .done: false
        case .pending: true
        case nil: !agentsFileExists
        }
    }

    /// Saves the progress, keeping the other settings of the file.
    public static func record(_ progress: Progress, settingsURL: URL = AppSettings.defaultURL) throws {
        var settings = AppSettings.load(from: settingsURL)
        guard settings.agentSetup != progress else { return }
        settings.agentSetup = progress
        try settings.save(to: settingsURL)
    }
}
