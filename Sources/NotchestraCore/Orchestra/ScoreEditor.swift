/// Edits the plan before it is approved: change agents, edit text and criteria, remove and add
/// tasks. The UI only calls these methods and shows `blockers`.
///
/// With a router, tasks the user did not assign are routed again after edits that change what
/// they need (kind, complexity, new task, removed task freeing an agent).
public struct ScoreEditor: Sendable, Equatable {
    public enum Blocker: Sendable, Equatable {
        case score(ScoreProblem)
        case missingExecutor(taskId: String)
        case missingReviewer(taskId: String)
        case sameAgent(taskId: String)
        case unknownAgent(taskId: String, agentId: String)
    }

    public private(set) var score: Score
    public let original: Score
    private let router: Router?

    public init(score: Score, router: Router? = nil) {
        self.score = score
        self.original = score
        self.router = router
    }

    public static func == (lhs: ScoreEditor, rhs: ScoreEditor) -> Bool {
        lhs.score == rhs.score && lhs.original == rhs.original
    }

    public var isModified: Bool { score != original }

    // MARK: Agents

    public mutating func setExecutor(_ agentId: String, for taskId: String) {
        edit(taskId, reroute: false) { task in
            task.executor = agentId
            var routing = task.routing ?? RoutingReason()
            routing.executorSource = .user
            routing.overLimit = false
            // The level and cost were about the router's pick, not this one.
            routing.choice = nil
            routing.skipped.removeAll { $0.agentId == agentId }
            task.routing = routing
        }
        refreshFamily(taskId)
    }

    public mutating func setReviewer(_ agentId: String, for taskId: String) {
        edit(taskId, reroute: false) { task in
            task.reviewer = agentId
            var routing = task.routing ?? RoutingReason()
            routing.reviewerSource = .user
            routing.reviewerChoice = nil
            routing.skipped.removeAll { $0.agentId == agentId }
            task.routing = routing
        }
        refreshFamily(taskId)
    }

    // MARK: Text

    public mutating func setTitle(_ title: String, for taskId: String) {
        edit(taskId, reroute: false) { $0.title = title }
    }

    public mutating func setDescription(_ description: String, for taskId: String) {
        edit(taskId, reroute: false) { $0.description = description }
    }

    /// Criteria as typed, one per line; blank lines are dropped.
    public mutating func setCriteria(_ text: String, for taskId: String) {
        let criteria = text.split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .map { $0.hasPrefix("- ") ? String($0.dropFirst(2)) : $0 }
            .filter { !$0.isEmpty }
        edit(taskId, reroute: false) { $0.criteria = criteria }
    }

    public mutating func setKind(_ kind: TaskKind, for taskId: String) {
        edit(taskId, reroute: true) { $0.kind = kind }
    }

    public mutating func setComplexity(_ complexity: Int, for taskId: String) {
        edit(taskId, reroute: true) { $0.complexity = min(max(complexity, 1), 3) }
    }

    public mutating func setDependencies(_ ids: [String], for taskId: String) {
        edit(taskId, reroute: true) { task in
            var seen = Set<String>()
            task.dependsOn = ids.filter { $0 != taskId && seen.insert($0).inserted }
        }
    }

    // MARK: Tasks

    /// Removes the task and drops it from the others' dependencies.
    public mutating func removeTask(_ taskId: String) {
        score.tasks.removeAll { $0.id == taskId }
        for index in score.tasks.indices {
            score.tasks[index].dependsOn.removeAll { $0 == taskId }
        }
        reroute()
    }

    /// Adds a task with the next free id (`t4`) after `afterId` (or at the end) and returns the id.
    /// The title starts empty, which blocks approval until the user writes one.
    @discardableResult
    public mutating func addTask(after afterId: String? = nil, kind: TaskKind = .code, complexity: Int = 2) -> String {
        let id = nextId()
        let task = ScoreTask(id: id, title: "", kind: kind, complexity: complexity)
        if let afterId, let index = score.tasks.firstIndex(where: { $0.id == afterId }) {
            score.tasks.insert(task, at: index + 1)
        } else {
            score.tasks.append(task)
        }
        reroute()
        return id
    }

    /// Lowest `tN` above every numbered id.
    public func nextId() -> String {
        let numbers = score.tasks.compactMap { task -> Int? in
            guard task.id.first == "t" else { return nil }
            return Int(task.id.dropFirst())
        }
        var candidate = (numbers.max() ?? 0) + 1
        while score.tasks.contains(where: { $0.id == "t\(candidate)" }) { candidate += 1 }
        return "t\(candidate)"
    }

    /// Goes back to the plan as it arrived.
    public mutating func revert() {
        score = original
    }

    // MARK: Validation

    /// Empty when the plan can be approved.
    public var blockers: [Blocker] {
        var blockers = score.problems.map(Blocker.score)
        let known = router.map { Set($0.catalog.agents.map(\.id)) }
        for task in score.tasks {
            if let executor = task.executor {
                if let known, !known.contains(executor) { blockers.append(.unknownAgent(taskId: task.id, agentId: executor)) }
            } else {
                blockers.append(.missingExecutor(taskId: task.id))
            }
            if let reviewer = task.reviewer {
                if let known, !known.contains(reviewer) { blockers.append(.unknownAgent(taskId: task.id, agentId: reviewer)) }
                if reviewer == task.executor { blockers.append(.sameAgent(taskId: task.id)) }
            } else {
                blockers.append(.missingReviewer(taskId: task.id))
            }
        }
        return blockers
    }

    public func blockers(for taskId: String) -> [Blocker] {
        blockers.filter { blocker in
            switch blocker {
            case .missingExecutor(let id), .missingReviewer(let id), .sameAgent(let id), .unknownAgent(let id, _):
                id == taskId
            case .score(let problem):
                switch problem {
                case .duplicatedId(let id), .emptyTitle(let id), .invalidComplexity(let id, _),
                     .unknownDependency(let id, _), .dependsOnItself(let id):
                    id == taskId
                case .cycle(let ids): ids.contains(taskId)
                case .noTasks, .emptyId: false
                }
            }
        }
    }

    public var canApprove: Bool { blockers.isEmpty }

    /// The plan to run, or nil while there are blockers.
    public func approvedScore() -> Score? {
        canApprove ? score : nil
    }

    // MARK: Helpers

    private mutating func edit(_ taskId: String, reroute shouldReroute: Bool, _ change: (inout ScoreTask) -> Void) {
        guard let index = score.tasks.firstIndex(where: { $0.id == taskId }) else { return }
        change(&score.tasks[index])
        if shouldReroute { reroute() }
        refreshEstimates()
    }

    /// The estimate follows the agents, kind and complexity of each task.
    private mutating func refreshEstimates() {
        guard let router else { return }
        score = router.estimator.estimated(score)
    }

    private mutating func reroute() {
        guard let router else { return }
        // Keep the user's picks; route the rest again (the router skips tasks whose executor the
        // user chose, so a user-picked reviewer is put back afterwards).
        let userReviewers = Dictionary(uniqueKeysWithValues: score.tasks.compactMap { task -> (String, String)? in
            guard task.routing?.reviewerSource == .user, let reviewer = task.reviewer else { return nil }
            return (task.id, reviewer)
        })
        score = router.route(score)
        for index in score.tasks.indices {
            if let reviewer = userReviewers[score.tasks[index].id] {
                score.tasks[index].reviewer = reviewer
                score.tasks[index].routing?.reviewerSource = .user
                refreshFamily(score.tasks[index].id)
            }
        }
        refreshEstimates()
    }

    private mutating func refreshFamily(_ taskId: String) {
        guard let router, let index = score.tasks.firstIndex(where: { $0.id == taskId }) else { return }
        let task = score.tasks[index]
        guard let executor = task.executor, let reviewer = task.reviewer else { return }
        let family: (String) -> String = { id in router.catalog.agents.first { $0.id == id }.map(AgentFamily.of) ?? id }
        score.tasks[index].routing?.reviewerOtherFamily = family(executor) != family(reviewer)
    }
}
