import Foundation

/// What the stage (Palco) shows of each task besides `OrchestraState`: the last lines of the executor
/// and of the reviewer, the lines per second, the last action of the agent working, the files it
/// touched and when the task was merged. Fed with the live events of the orchestra; the full log of
/// each run stays in the `RunStore`.
public struct OrchestraStage: Sendable, Equatable {
    /// Lines kept per agent of a tile (the tile shows the last 10 to 14).
    public static let lineCapacity = 14

    /// One action of the agent working on a task: what the island shows in one line.
    public struct Action: Sendable, Equatable {
        public let agentId: String
        public let role: AgentRole
        public let line: AgentDisplayLine

        public init(agentId: String, role: AgentRole, line: AgentDisplayLine) {
            self.agentId = agentId
            self.role = role
            self.line = line
        }
    }

    /// Lines added and removed by the run of a task (from git), and the files.
    public struct Changes: Sendable, Equatable {
        public let additions: Int
        public let deletions: Int
        public let files: Int

        public init(additions: Int, deletions: Int, files: Int) {
            self.additions = additions
            self.deletions = deletions
            self.files = files
        }
    }

    public struct TaskLog: Sendable, Equatable {
        public private(set) var executor = LineRing<AgentDisplayLine>(capacity: OrchestraStage.lineCapacity)
        public private(set) var reviewer = LineRing<AgentDisplayLine>(capacity: OrchestraStage.lineCapacity)
        public private(set) var rate = LineRate()
        /// Agent working now, as the run events say.
        public private(set) var activeAgent: String?
        public private(set) var activeRole: AgentRole?
        /// The last tool, command or error of the agent working; its last text while it has none.
        public private(set) var lastAction: Action?
        /// Files the agents edited (`✎ Edit path`), in the order they were first touched.
        public private(set) var touchedFiles: [String] = []
        /// +/− of the run, when git was read.
        public internal(set) var changes: Changes?
        /// Verdict of each round: true when approved.
        public private(set) var verdicts: [Int: Bool] = [:]
        public private(set) var mergedAt: Date?
        /// When the current run of the task started (the tile's clock).
        public private(set) var startedAt: Date?

        public init(startedAt: Date? = nil) {
            self.startedAt = startedAt
        }

        public func lines(of role: AgentRole) -> LineRing<AgentDisplayLine> {
            role == .executor ? executor : reviewer
        }

        /// Files shown on the tile: from git when read, the edited ones otherwise.
        public var fileCount: Int { changes?.files ?? touchedFiles.count }

        mutating func agentStarted(_ agent: String, role: AgentRole) {
            activeAgent = agent
            activeRole = role
            lastAction = nil
            // Each review reads the new round: the previous review is not shown again.
            if role == .reviewer { reviewer.removeAll() }
        }

        mutating func agentFinished() {
            activeAgent = nil
            activeRole = nil
        }

        mutating func output(_ line: AgentDisplayLine, agent: String, at date: Date) {
            guard !line.text.trimmingCharacters(in: .whitespaces).isEmpty else { return }
            let role = activeRole ?? .executor
            if role == .executor { executor.append(line) } else { reviewer.append(line) }
            rate.record(at: date)
            if line.kind != .text || lastAction == nil || lastAction?.line.kind == .text {
                lastAction = Action(agentId: agent, role: role, line: line)
            }
            if let path = OrchestraStage.editedPath(line), !touchedFiles.contains(path) { touchedFiles.append(path) }
        }

        mutating func verdict(round: Int, approved: Bool) {
            verdicts[round] = approved
        }

        mutating func merged(at date: Date) {
            mergedAt = date
            agentFinished()
        }
    }

    public private(set) var tasks: [String: TaskLog] = [:]
    /// Output lines received so far (tasks and maestro), for the mascot's baton. Only grows within an
    /// orchestra.
    public private(set) var lineCount = 0
    /// Output lines of each agent on the tasks so far, for the instrument of its musician.
    public private(set) var agentLineCounts: [String: Int] = [:]

    public init() {}

    /// Output lines of an agent on the tasks of this orchestra so far.
    public func lineCount(of agentId: String) -> Int {
        agentLineCounts[agentId] ?? 0
    }

    public func log(of taskId: String) -> TaskLog {
        tasks[taskId] ?? TaskLog()
    }

    public mutating func apply(_ event: OrchestraEvent, at date: Date = Date()) {
        switch event {
        case .started:
            tasks = [:]
            lineCount = 0
            agentLineCounts = [:]
        case .maestroOutput:
            lineCount += 1
        case .taskStarted(let id, _, _, _, _, _):
            // A new run (a retry or a conflict resolution) starts with an empty tile.
            tasks[id] = TaskLog(startedAt: date)
        case .taskRun(let id, let runEvent):
            var log = tasks[id] ?? TaskLog()
            switch runEvent {
            case .agentStarted(let agent, let role): log.agentStarted(agent, role: role)
            case .agentFinished, .runFinished: log.agentFinished()
            case .agentOutput(let agent, let line, let stream, let kind):
                lineCount += 1
                agentLineCounts[agent, default: 0] += 1
                log.output(AgentDisplayLine(kind, line, stream: stream), agent: agent, at: date)
            case .verdict(let round, let verdict): log.verdict(round: round, approved: verdict.approved)
            case .runStarted, .roundStarted, .warning, .agentUsage: return
            }
            tasks[id] = log
        case .taskFinished(let id, _, _, _):
            tasks[id]?.agentFinished()
        case .taskMerged(let id, _):
            tasks[id, default: TaskLog()].merged(at: date)
        default:
            return
        }
    }

    /// Lines added and removed by the run of a task, read from git by the app.
    public mutating func setChanges(_ files: [ChangedFile], of taskId: String) {
        let totals = RunChanges.totals(files)
        tasks[taskId, default: TaskLog()].changes = Changes(additions: totals.additions, deletions: totals.deletions, files: files.count)
    }

    /// "Claude · Sonnet T5 · $ swift test": the agent working on a running task and its last action,
    /// for the island. Nil when no agent works on the task or it did nothing yet.
    public func actionLine(for taskId: String, state: OrchestraState, agentName: (String) -> String) -> String? {
        let progress = state.progress(of: taskId)
        guard let agent = progress.activeAgent, let action = log(of: taskId).lastAction, action.agentId == agent else { return nil }
        return "\(agentName(agent)) \(taskId.uppercased()) · \(action.line.text)"
    }

    /// The path of an edit line (`✎ Edit Sources/A.swift`), nil for any other line.
    static func editedPath(_ line: AgentDisplayLine) -> String? {
        guard line.kind == .tool, line.text.hasPrefix(AgentDisplayLine.editSymbol + " ") else { return nil }
        let words = line.text.dropFirst(AgentDisplayLine.editSymbol.count + 1).split(separator: " ", maxSplits: 1)
        guard words.count == 2 else { return nil }
        let path = words[1].trimmingCharacters(in: .whitespaces)
        return path.isEmpty ? nil : path
    }
}
