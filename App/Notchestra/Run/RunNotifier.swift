import NotchestraCore
import os
import UserNotifications

/// System notification at the end of a run.
@MainActor
final class RunNotifier: NSObject {
    private let center = UNUserNotificationCenter.current()
    private let log = Logger(subsystem: "dev.notchestra.Notchestra", category: "notifications")

    override init() {
        super.init()
        center.delegate = self
    }

    func requestAuthorization() {
        Task {
            do {
                _ = try await center.requestAuthorization(options: [.alert, .sound])
            } catch {
                log.error("Notification authorization failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    /// Runs that failed before starting are shown in the form, so they do not notify.
    func notify(_ state: RunState) {
        guard state.isFinished, let runId = state.runId else { return }
        let content = UNMutableNotificationContent()
        content.title = state.resultTitle
        if let subtitle = state.resultSubtitle { content.body = subtitle }
        content.sound = state.tone == .neutral ? nil : .default
        content.threadIdentifier = "runs"
        let request = UNNotificationRequest(identifier: runId, content: content, trigger: nil)
        Task {
            do {
                try await center.add(request)
            } catch {
                log.error("Could not post notification: \(error.localizedDescription, privacy: .public)")
            }
        }
    }
}

extension RunNotifier {
    /// End of an orchestra.
    func notify(orchestra state: OrchestraState) {
        guard let outcome = state.outcome, let id = state.orchestraId else { return }
        let content = UNMutableNotificationContent()
        content.title = "Orquestra · \(outcome.title)"
        content.body = "\(state.progress.done)/\(state.progress.total) tarefas · \(state.request)"
        content.sound = outcome == .cancelled || outcome == .planCancelled ? nil : .default
        content.threadIdentifier = "orchestras"
        post(UNNotificationRequest(identifier: id, content: content, trigger: nil))
    }

    /// A decision the orchestra waits for (the island shows it too).
    func notify(approval request: ApprovalRequest, state: OrchestraState) {
        let content = UNMutableNotificationContent()
        content.title = state.islandApprovalTitle ?? "A orquestra precisa de você"
        content.body = request.kind == .planApproval ? state.request : request.detail
        content.sound = .default
        content.threadIdentifier = "orchestras"
        post(UNNotificationRequest(identifier: request.id, content: content, trigger: nil))
    }

    private func post(_ request: UNNotificationRequest) {
        let center = UNUserNotificationCenter.current()
        Task {
            try? await center.add(request)
        }
    }
}

extension RunNotifier: UNUserNotificationCenterDelegate {
    /// Menu bar apps count as active, so ask for the banner explicitly.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}
