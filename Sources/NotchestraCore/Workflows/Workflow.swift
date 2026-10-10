import Foundation

/// A way for agents to collaborate. Errors thrown by the stream are precondition failures
/// (invalid config, dirty repository); normal endings are reported with `.runFinished`.
public protocol Workflow: Sendable {
    func run(context: RunContext) -> AsyncThrowingStream<RunEvent, Error>
}

/// What a workflow needs to run.
public struct RunContext: Sendable {
    public let runId: String
    public let agents: AgentCatalog
    public let runner: AgentRunner
    /// Where to persist the run. Nil keeps everything in memory.
    public let store: RunStore?
    /// Tool folders the reviewer guard skips and the checkpoints do not commit.
    public let ignoredPaths: IgnoredPaths
    /// Orchestra task this run belongs to, stored in `run.json`. Nil for a run of its own.
    public let origin: RunOrigin?
    /// Repeats an agent call that hit a service error of its CLI (`TransientAgentError`).
    public let transientRetry: TransientRetry
    /// Prices tokens that a CLI reports without dollars (agy), from `models.json`.
    public let profiles: ModelProfiles

    public init(
        runId: String = RunStore.makeRunId(),
        agents: AgentCatalog,
        runner: AgentRunner = AgentRunner(),
        store: RunStore? = RunStore(),
        ignoredPaths: IgnoredPaths = .standard,
        origin: RunOrigin? = nil,
        transientRetry: TransientRetry = .standard,
        profiles: ModelProfiles = .standard
    ) {
        self.profiles = profiles
        self.origin = origin
        self.transientRetry = transientRetry
        self.runId = runId
        self.agents = agents
        self.runner = runner
        self.store = store
        self.ignoredPaths = ignoredPaths
    }
}
