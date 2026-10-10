/// One task of a score (the orchestra plan). Mutable so the plan can be edited before approval.
///
/// The maestro fills the plan fields and may suggest an agent (`suggestedAgent`), with a short label
/// for the musician (`role`) and why it picked that agent (`why`). The router fills `executor`,
/// `reviewer` and `routing`.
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
    /// Short label of the musician ("Testes", "UI", "API"), written by the maestro. Optional.
    public var role: String?
    /// One sentence from the maestro on why it suggested that agent. Optional.
    public var why: String?
    public var executor: String?
    public var reviewer: String?
    /// Why these agents were picked, shown on screen.
    public var routing: RoutingReason?
    /// Expected cost with the current agents, filled by the router (`CostEstimator`). Nil without
    /// agents or in plans recorded before the estimate existed.
    public var estimate: TaskEstimate?

    public init(
        id: String, title: String, description: String = "", criteria: [String] = [],
        dependsOn: [String] = [], kind: TaskKind = .code, complexity: Int = 2, files: [String] = [],
        suggestedAgent: String? = nil, executor: String? = nil, reviewer: String? = nil, routing: RoutingReason? = nil,
        role: String? = nil, why: String? = nil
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
        self.role = Self.clean(role)
        self.why = Self.clean(why)
    }

    private enum CodingKeys: String, CodingKey {
        case id, title, description, criteria, dependsOn, kind, complexity, files
        case suggestedAgent = "agent"
        case executor, reviewer, routing, role, why, estimate
    }

    /// Lenient on optional fields, because the maestro writes this JSON: missing lists are empty,
    /// a missing kind is `code` and a missing complexity is 2. `id` and `title` are required. A blank
    /// `role` or `why` counts as missing.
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
        role = Self.clean(try c.decodeIfPresent(String.self, forKey: .role))
        why = Self.clean(try c.decodeIfPresent(String.self, forKey: .why))
        // Written by the router, never by the maestro; a broken one is just dropped.
        estimate = try? c.decodeIfPresent(TaskEstimate.self, forKey: .estimate)
    }

    /// Label of the task on cards and tiles: "T3 · TESTES", or "T3" without a role.
    public var label: String {
        let id = self.id.uppercased()
        guard let role else { return id }
        return "\(id) · \(role.uppercased())"
    }

    /// Trimmed, on one line; nil when blank.
    private static func clean(_ text: String?) -> String? {
        guard let text else { return nil }
        let line = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return line.isEmpty ? nil : line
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
