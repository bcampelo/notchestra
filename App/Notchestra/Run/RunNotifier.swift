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

extension RunNotifier: UNUserNotificationCenterDelegate {
    /// Menu bar apps count as active, so ask for the banner explicitly.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}
