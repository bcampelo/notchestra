/// Estimated and real cost of an orchestra, per agent and per task, for the summary at the end
/// (and while it runs). Estimates come from the plan (`ScoreTask.estimate`); real numbers from the
/// calls the CLIs measured (`AgentCall`), including the maestro's. Stored in `orchestra.json`.
public struct CostSummary: Codable, Sendable, Equatable {
    public struct AgentLine: Codable, Sendable, Equatable {
        public var agentId: String
        /// Sum of the agent's parts in the plan's estimates. Nil when it has none with a price.
        public var estimatedUSD: Double?
        public var real: CallTotals

        public init(agentId: String, estimatedUSD: Double? = nil, real: CallTotals = CallTotals()) {
            self.agentId = agentId
            self.estimatedUSD = estimatedUSD
            self.real = real
        }
    }

    public struct TaskLine: Codable, Sendable, Equatable {
        public var taskId: String
        public var estimatedUSD: Double?
        public var real: CallTotals

        public init(taskId: String, estimatedUSD: Double? = nil, real: CallTotals = CallTotals()) {
            self.taskId = taskId
            self.estimatedUSD = estimatedUSD
            self.real = real
        }
    }

    /// In plan order of first appearance (executor, then reviewer), the maestro last when it has
    /// no task.
    public var agents: [AgentLine]
    public var tasks: [TaskLine]
    /// Planning and final reviews.
    public var maestro: CallTotals

    public init(agents: [AgentLine] = [], tasks: [TaskLine] = [], maestro: CallTotals = CallTotals()) {
        self.agents = agents
        self.tasks = tasks
        self.maestro = maestro
    }

    /// Sum of the priced estimates. Nil when no task has one.
    public var estimatedUSD: Double? {
        let prices = tasks.compactMap(\.estimatedUSD)
        return prices.isEmpty ? nil : prices.reduce(0, +)
    }

    /// Every call, the maestro's included.
    public var real: CallTotals {
        agents.map(\.real).reduce(CallTotals(), +)
    }

    public func agent(_ id: String) -> AgentLine? {
        agents.first { $0.agentId == id }
    }

    public func task(_ id: String) -> TaskLine? {
        tasks.first { $0.taskId == id }
    }

    /// Only the estimates of a plan (before it runs), per agent and per task.
    public static func estimate(of score: Score) -> CostSummary {
        make(score: score, taskCalls: [:], maestroCalls: [])
    }

    /// Tasks whose estimate misses a price (an agent without a profile), so the total is a floor.
    public static func unpricedTasks(in score: Score) -> [String] {
        score.tasks.filter { !($0.estimate?.isComplete ?? false) }.map(\.id)
    }

    /// From the plan, the calls of each task's runs and the maestro's calls.
    public static func make(score: Score?, taskCalls: [String: [AgentCall]], maestroCalls: [AgentCall]) -> CostSummary {
        var summary = CostSummary()
        var order: [String] = []
        var estimated: [String: Double] = [:]
        var real: [String: CallTotals] = [:]
        func note(_ id: String) { if !order.contains(id) { order.append(id) } }

        for task in score?.tasks ?? [] {
            for part in task.estimate?.parts ?? [] {
                note(part.agentId)
                if let cost = part.costUSD { estimated[part.agentId, default: 0] += cost }
            }
            for id in [task.executor, task.reviewer].compactMap({ $0 }) { note(id) }
            let calls = taskCalls[task.id] ?? []
            for call in calls {
                note(call.agentId)
                real[call.agentId, default: CallTotals()].add(call)
            }
            summary.tasks.append(TaskLine(taskId: task.id, estimatedUSD: task.estimate?.costUSD, real: CallTotals(calls)))
        }
        for call in maestroCalls {
            note(call.agentId)
            real[call.agentId, default: CallTotals()].add(call)
        }
        summary.maestro = CallTotals(maestroCalls)
        summary.agents = order.map { AgentLine(agentId: $0, estimatedUSD: estimated[$0], real: real[$0] ?? CallTotals()) }
        return summary
    }
}
