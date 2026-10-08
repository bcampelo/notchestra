/// The orchestra plan: the request and its tasks, with their dependencies.
public struct Score: Codable, Sendable, Equatable {
    /// What the user asked for.
    public var request: String
    /// One or two sentences from the maestro about the plan.
    public var summary: String
    public var tasks: [ScoreTask]

    public init(request: String, summary: String = "", tasks: [ScoreTask]) {
        self.request = request
        self.summary = summary
        self.tasks = tasks
    }

    public func task(id: String) -> ScoreTask? {
        tasks.first { $0.id == id }
    }

    public var isValid: Bool { problems.isEmpty }

    /// Empty when the score can run: unique non-empty ids, titles, complexity 1...3, dependencies
    /// that exist and no cycle.
    public var problems: [ScoreProblem] {
        var problems: [ScoreProblem] = []
        if tasks.isEmpty { return [.noTasks] }
        var seen = Set<String>()
        for (index, task) in tasks.enumerated() {
            if task.id.trimmed.isEmpty {
                problems.append(.emptyId(position: index + 1))
                continue
            }
            if !seen.insert(task.id).inserted, !problems.contains(.duplicatedId(task.id)) {
                problems.append(.duplicatedId(task.id))
            }
            if task.title.trimmed.isEmpty { problems.append(.emptyTitle(id: task.id)) }
            if !(1...3).contains(task.complexity) {
                problems.append(.invalidComplexity(id: task.id, value: task.complexity))
            }
        }
        let ids = Set(tasks.map(\.id))
        for task in tasks where !task.id.trimmed.isEmpty {
            for dependency in task.dependsOn {
                if dependency == task.id {
                    problems.append(.dependsOnItself(id: task.id))
                } else if !ids.contains(dependency) {
                    problems.append(.unknownDependency(id: task.id, dependency: dependency))
                }
            }
        }
        if let cycle = findCycle() { problems.append(.cycle(cycle)) }
        return problems
    }

    /// Column of each task on the plan screen: 0 without dependencies, otherwise one more than its
    /// deepest dependency. Unknown dependencies are ignored; tasks in a cycle get no depth.
    public var depths: [String: Int] {
        var result: [String: Int] = [:]
        var visiting = Set<String>()
        let byId = Dictionary(tasks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        func depth(_ id: String) -> Int? {
            if let known = result[id] { return known }
            guard let task = byId[id], visiting.insert(id).inserted else { return nil }
            defer { visiting.remove(id) }
            var value = 0
            for dependency in task.dependsOn where dependency != id && byId[dependency] != nil {
                guard let d = depth(dependency) else { return nil }
                value = max(value, d + 1)
            }
            result[id] = value
            return value
        }
        for task in tasks { _ = depth(task.id) }
        return result
    }

    /// Ids in an order where every task comes after its dependencies, keeping the plan order when
    /// there is a choice. Nil when there is a cycle.
    public var topologicalOrder: [String]? {
        guard findCycle() == nil else { return nil }
        let depths = depths
        return tasks.enumerated()
            .sorted { (depths[$0.element.id] ?? 0, $0.offset) < (depths[$1.element.id] ?? 0, $1.offset) }
            .map(\.element.id)
    }

    /// The first cycle found, as a path that starts and ends with the same id.
    func findCycle() -> [String]? {
        let byId = Dictionary(tasks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var state: [String: Bool] = [:] // false = on the stack, true = done
        var stack: [String] = []
        func visit(_ id: String) -> [String]? {
            if state[id] == true { return nil }
            if state[id] == false {
                let start = stack.firstIndex(of: id)!
                return Array(stack[start...]) + [id]
            }
            state[id] = false
            stack.append(id)
            for dependency in byId[id]?.dependsOn ?? [] where dependency != id && byId[dependency] != nil {
                if let cycle = visit(dependency) { return cycle }
            }
            stack.removeLast()
            state[id] = true
            return nil
        }
        for task in tasks {
            if let cycle = visit(task.id) { return cycle }
        }
        return nil
    }
}

private extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
