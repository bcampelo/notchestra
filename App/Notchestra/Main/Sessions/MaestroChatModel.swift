import Foundation
import NotchestraCore
import Observation

/// "Conversar com o maestro": one conversation, next to its terminal. Watches the score file the
/// maestro writes (`ScoreFileWatcher`), routes a valid plan and keeps it in a `ScoreEditor` for the
/// approval, guards the project (`ReadOnlyGuard`: on every plan, when the session ends and when the
/// plan is approved) and starts the orchestra with the approved plan.
@MainActor
@Observable
final class MaestroChatModel {
    let conversation: MaestroConversation
    let maestroId: String
    private(set) var state: ScoreFileWatcher.State = .waiting
    /// The routed plan, editable (agents of each task) before approving.
    private(set) var editor: ScoreEditor?
    /// The maestro changed the project and it was undone.
    private(set) var guardNotice: String?
    /// The orchestra did not start.
    private(set) var startError: String?
    /// The orchestra started with the plan.
    private(set) var orchestraId: String?
    private(set) var isApproving = false
    /// Rows open in the plan.
    var expanded: Set<String> = []

    @ObservationIgnored let router: Router?
    @ObservationIgnored private let guardian: ReadOnlyGuard?
    @ObservationIgnored private var watcher: Task<Void, Never>?
    /// Starts the orchestra; returns why it could not.
    @ObservationIgnored var onApprove: ((OrchestraConfig) -> String?)?
    /// Ends the maestro's session (approving closes the conversation).
    @ObservationIgnored var stopSession: (() -> Void)?

    init(conversation: MaestroConversation, maestroId: String, router: Router?, guardian: ReadOnlyGuard?) {
        self.conversation = conversation
        self.maestroId = maestroId
        self.router = router
        self.guardian = guardian
    }

    var maxParallel: Int {
        conversation.config.maxParallel ?? router?.policy.maxParallel ?? RoutingPolicy.standard.maxParallel
    }

    func speed(of agentId: String) -> Double? {
        guard let router, let agent = router.catalog.agents.first(where: { $0.id == agentId }) else { return nil }
        return router.profiles.profile(for: agent)?.speed
    }

    var scoreFileDisplay: String {
        (conversation.scoreFile.path as NSString).abbreviatingWithTildeInPath
    }

    // MARK: Lifecycle

    /// Records the project and starts watching the score file.
    func begin() {
        let guardian = guardian
        Task { try? await guardian?.start() }
        let changes = ScoreFileWatcher(file: conversation.scoreFile, request: conversation.config.request).changes()
        watcher = Task { [weak self] in
            for await state in changes {
                guard let self, !Task.isCancelled else { return }
                self.received(state)
            }
        }
    }

    private func received(_ state: ScoreFileWatcher.State) {
        guard orchestraId == nil else { return }
        self.state = state
        startError = nil
        if case .ready(let score) = state {
            let routed = router?.route(score) ?? score
            editor = ScoreEditor(score: routed, router: router)
            expanded = []
        } else {
            editor = nil
        }
        // A new plan is a good moment to check the maestro only read the project.
        checkProject { try await $0.check() }
    }

    func sessionEnded() {
        checkProject { try await $0.finish() }
    }

    func close() {
        watcher?.cancel()
        watcher = nil
        let guardian = guardian
        Task { _ = try? await guardian?.finish() }
    }

    private func checkProject(_ step: @escaping @Sendable (ReadOnlyGuard) async throws -> ReadOnlyGuard.Report) {
        guard let guardian else { return }
        Task {
            guard let report = try? await step(guardian), !report.isClean else { return }
            self.guardNotice = Self.notice(report)
        }
    }

    static func notice(_ report: ReadOnlyGuard.Report) -> String {
        var parts = report.changes.prefix(4).map(\.path)
        if report.changes.count > 4 { parts.append("+\(report.changes.count - 4)") }
        if report.movedHead { parts.append("um commit ou troca de branch") }
        if report.changedIndex, report.changes.isEmpty { parts.append("o índice do git") }
        return "O maestro mexeu no projeto (\(parts.joined(separator: ", "))) e as mudanças foram desfeitas. Ele só pode ler."
    }

    // MARK: Plan

    func setExecutor(_ agent: String, for id: String) { editor?.setExecutor(agent, for: id) }
    func setReviewer(_ agent: String, for id: String) { editor?.setReviewer(agent, for: id) }

    /// Ends the conversation, puts the project back if needed and starts the orchestra.
    func approve() {
        guard let plan = editor?.approvedScore(), orchestraId == nil, !isApproving else { return }
        isApproving = true
        stopSession?()
        watcher?.cancel()
        let guardian = guardian
        Task {
            if let report = try? await guardian?.finish(), !report.isClean { self.guardNotice = Self.notice(report) }
            if let error = self.onApprove?(self.conversation.orchestraConfig(plan: plan)) {
                self.startError = error
            } else {
                self.orchestraId = self.conversation.orchestraId
            }
            self.isApproving = false
        }
    }

    #if DEBUG
    /// Snapshots: a fixed state, no watcher nor guard.
    func setDemo(_ state: ScoreFileWatcher.State, notice: String? = nil, expanded: Set<String> = []) {
        self.state = state
        if case .ready(let score) = state {
            editor = ScoreEditor(score: router?.route(score) ?? score, router: router)
        }
        guardNotice = notice
        self.expanded = expanded
    }
    #endif
}
