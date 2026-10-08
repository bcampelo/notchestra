/// One task of a score (the orchestra plan). Mutable so the plan can be edited before approval.
///
/// The maestro fills the plan fields and may suggest an agent (`suggestedAgent`). The router fills
/// `executor`, `reviewer` and `routing`.
public struct ScoreTask: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var title: String
    public var description: String
    public var criteria: [String]
    public var dependsOn: [String]
    public var kind: TaskKind
    /// 1 (small) to 3 (hard).
    public var complexity: Int
    /// Files the task will probably touch. A hint for the plan screen and for parallel tasks.
    public var files: [String]
    /// Agent id the maestro suggested, if any. The router may follow it.
    public var suggestedAgent: String?
    public var executor: String?
    public var reviewer: String?
    /// Why these agents were picked, shown on screen.
    public var routing: RoutingReason?

    public init(
        id: String, title: String, description: String = "", criteria: [String] = [],
        dependsOn: [String] = [], kind: TaskKind = .code, complexity: Int = 2, files: [String] = [],
        suggestedAgent: String? = nil, executor: String? = nil, reviewer: String? = nil, routing: RoutingReason? = nil
    ) {
        self.id = id
        self.title = title
        self.description = description
        self.criteria = criteria
        self.dependsOn = dependsOn
        self.kind = kind
        self.complexity = complexity
        self.files = files
        self.suggestedAgent = suggestedAgent
        self.executor = executor
        self.reviewer = reviewer
        self.routing = routing
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, description, criteria, dependsOn, kind, complexity, files
        case suggestedAgent = "agent"
        case executor, reviewer, routing
    }

    /// Lenient on optional fields, because the maestro writes this JSON: missing lists are empty,
    /// a missing kind is `code` and a missing complexity is 2. `id` and `title` are required.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        description = try c.decodeIfPresent(String.self, forKey: .description) ?? ""
        criteria = try c.decodeIfPresent([String].self, forKey: .criteria) ?? []
        dependsOn = try c.decodeIfPresent([String].self, forKey: .dependsOn) ?? []
        kind = try c.decodeIfPresent(TaskKind.self, forKey: .kind) ?? .code
        complexity = try c.decodeIfPresent(Int.self, forKey: .complexity) ?? 2
        files = try c.decodeIfPresent([String].self, forKey: .files) ?? []
        suggestedAgent = try c.decodeIfPresent(String.self, forKey: .suggestedAgent)
        executor = try c.decodeIfPresent(String.self, forKey: .executor)
        reviewer = try c.decodeIfPresent(String.self, forKey: .reviewer)
        routing = try c.decodeIfPresent(RoutingReason.self, forKey: .routing)
    }

    /// The task as the executor's review-loop sees it: title, description and likely files.
    public var prompt: String {
        var parts = [title]
        let body = description.trimmingCharacters(in: .whitespacesAndNewlines)
        if !body.isEmpty { parts.append(body) }
        if !files.isEmpty { parts.append("Files you will probably touch: " + files.joined(separator: ", ")) }
        return parts.joined(separator: "\n\n")
    }
}
