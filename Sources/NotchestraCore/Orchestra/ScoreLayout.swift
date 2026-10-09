/// Where each card of the plan screen goes: one column per dependency depth, tasks in plan order
/// inside a column, and the lines between a task and the tasks that depend on it.
///
/// Rows are compact (each column starts at the top), so a line may cross columns. Tasks in a cycle
/// (an edited plan that is not valid yet) go to an extra last column.
public struct ScoreLayout: Sendable, Equatable {
    public struct Position: Sendable, Equatable, Hashable {
        public let column: Int
        public let row: Int
    }

    public struct Edge: Sendable, Equatable, Hashable {
        /// The dependency.
        public let from: String
        /// The task that waits for it.
        public let to: String
    }

    /// Task ids per column.
    public let columns: [[String]]
    public let positions: [String: Position]
    public let edges: [Edge]

    public init(score: Score) {
        let depths = score.depths
        let deepest = depths.values.max() ?? -1
        var columns = Array(repeating: [String](), count: deepest + 1)
        var unplaced: [String] = []
        for task in score.tasks {
            if let depth = depths[task.id] { columns[depth].append(task.id) } else { unplaced.append(task.id) }
        }
        if !unplaced.isEmpty { columns.append(unplaced) }
        var positions: [String: Position] = [:]
        for (column, ids) in columns.enumerated() {
            for (row, id) in ids.enumerated() where positions[id] == nil {
                positions[id] = Position(column: column, row: row)
            }
        }
        let ids = Set(score.tasks.map(\.id))
        var edges: [Edge] = []
        for task in score.tasks {
            for dependency in task.dependsOn where dependency != task.id && ids.contains(dependency) {
                let edge = Edge(from: dependency, to: task.id)
                if !edges.contains(edge) { edges.append(edge) }
            }
        }
        self.columns = columns
        self.positions = positions
        self.edges = edges
    }

    /// Largest number of cards in one column.
    public var rows: Int { columns.map(\.count).max() ?? 0 }
}
