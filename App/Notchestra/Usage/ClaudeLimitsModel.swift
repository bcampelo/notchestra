import Foundation
import NotchestraCore
import Observation

/// "Ativar limites do Claude" in Ajustes: the status line setup state, the plan shown before
/// writing and the result. The rules live in `ClaudeStatusLineSetup`.
@MainActor
@Observable
final class ClaudeLimitsModel {
    private(set) var status: ClaudeStatusLineSetup.Status = .disabled
    /// The changes waiting for confirmation (the review sheet is open while this is set).
    var pendingPlan: ClaudeStatusLineSetup.Plan?
    /// Why the last action failed, in Portuguese.
    private(set) var error: String?
    /// Backup of the last write, to show where the copy went.
    private(set) var lastBackup: URL?

    @ObservationIgnored let setup: ClaudeStatusLineSetup
    /// Called after enabling or disabling, so the limits are read again.
    @ObservationIgnored var onChange: (() -> Void)?

    init(setup: ClaudeStatusLineSetup = ClaudeStatusLineSetup()) {
        self.setup = setup
        refresh()
    }

    var isEnabled: Bool {
        if case .enabled = status { true } else { false }
    }

    func refresh() {
        status = setup.status()
    }

    /// Opens the review of what will change.
    func review() {
        error = nil
        do {
            pendingPlan = try setup.plan()
        } catch {
            self.error = Self.message(error)
        }
    }

    func confirm() {
        guard let plan = pendingPlan else { return }
        do {
            try setup.enable(plan)
            lastBackup = plan.backupFile
            pendingPlan = nil
            error = nil
        } catch .changedSinceReview {
            // Show the new state instead of writing over what changed.
            pendingPlan = try? setup.plan()
            error = Self.message(.changedSinceReview)
        } catch {
            pendingPlan = nil
            self.error = Self.message(error)
        }
        refresh()
        onChange?()
    }

    func cancel() {
        pendingPlan = nil
    }

    func disable() {
        error = nil
        do {
            lastBackup = try setup.disable()
        } catch {
            self.error = Self.message(error)
        }
        refresh()
        onChange?()
    }

    static func message(_ error: ClaudeStatusLineError) -> String {
        switch error {
        case .invalidSettings(let path, let reason):
            "Não deu para ler \((path as NSString).abbreviatingWithTildeInPath) (\(reason)). Corrija o arquivo e tente de novo."
        case .unsupportedStatusLine(let type):
            "Sua status line atual não é um comando (tipo \(type)), então não dá para encadear. Nada foi alterado."
        case .changedSinceReview:
            "O settings.json mudou depois que você abriu a revisão. Confira as mudanças de novo."
        case .unwritable(let path, let reason):
            "Não deu para gravar \((path as NSString).abbreviatingWithTildeInPath): \(reason)"
        }
    }
}
