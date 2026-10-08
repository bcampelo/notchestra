import Foundation
import NotchestraCore
import Observation

/// Limits of every agent for the sidebar, the island and the composer. One per app.
///
/// Files (Claude, Codex) are read every minute in the background. Commands (agy, kiro-cli) start a
/// process, so they are read only when something shows the limits (`refreshIfNeeded`), at most every
/// 10 minutes (`UsageReader.refreshInterval`). A failed read keeps the last data (`UsageBoard`).
@MainActor
@Observable
final class UsageModel {
    private(set) var board = UsageBoard()
    /// Agents with a known source, in catalog order.
    private(set) var agents: [AgentDefinition] = []
    /// Agents being read right now.
    private(set) var reading: Set<String> = []

    @ObservationIgnored var reader: UsageReader
    /// Where the agents come from (the app catalog).
    @ObservationIgnored var catalogProvider: () -> AgentCatalog? = { nil }
    @ObservationIgnored private var loop: Task<Void, Never>?
    /// Off for the demo, whose data is fixed.
    @ObservationIgnored private var readsEnabled = true

    init(reader: UsageReader = .standard()) {
        self.reader = reader
    }

    /// Never reads (snapshots and debug checks, where the agents are fake).
    static func inert() -> UsageModel {
        let model = UsageModel(reader: UsageReader(sources: []))
        model.readsEnabled = false
        return model
    }

    /// Starts the background loop (files only).
    func start() {
        guard loop == nil else { return }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                self?.refresh(includingCommands: false)
                try? await Task.sleep(for: .seconds(60))
            }
        }
    }

    func stop() {
        loop?.cancel()
        loop = nil
    }

    /// Reads what is due. Called when the limits appear on screen.
    func refreshIfNeeded() {
        refresh(includingCommands: true)
    }

    /// Reads every agent now, ignoring the intervals ("Atualizar").
    func refreshAll() {
        refresh(includingCommands: true, force: true)
    }

    private func refresh(includingCommands: Bool, force: Bool = false) {
        guard readsEnabled else { return }
        updateAgents()
        let now = Date()
        for agent in agents where !reading.contains(agent.id) {
            guard let kind = UsageSources.kind(for: agent) else { continue }
            let isCommand = kind == .agyUsageCommand || kind == .kiroUsageCommand
            guard includingCommands || !isCommand else { continue }
            guard force || board.needsRefresh(agent, now: now) else { continue }
            reading.insert(agent.id)
            let reader = reader
            Task { [weak self] in
                let result = await reader.read(agent, now: Date())
                self?.finish(agent.id, result)
            }
        }
    }

    private func finish(_ agentId: String, _ reading: UsageReading) {
        self.reading.remove(agentId)
        board.apply(reading, agentId: agentId, at: Date())
    }

    private func updateAgents() {
        let all = catalogProvider()?.agents ?? []
        agents = all.filter { UsageSources.kind(for: $0) != nil }
        board.keep(only: Set(agents.map(\.id)))
    }

    /// The composer warning for the chosen agents.
    func alerts(executor: String?, reviewer: String?, now: Date = Date()) -> [UsageAlert] {
        UsageAlert.alerts(executor: executor, reviewer: reviewer, snapshots: board.snapshots, now: now)
    }

    #if DEBUG
    // MARK: Demo

    /// Fixed data for snapshots and checks (no reading).
    func setDemo(agents: [AgentDefinition], board: UsageBoard) {
        stop()
        readsEnabled = false
        self.agents = agents.filter { UsageSources.kind(for: $0) != nil }
        self.board = board
    }

    /// Demo: an agent still being read.
    func setDemoReading(_ ids: Set<String>) {
        reading = ids
    }
    #endif
}
