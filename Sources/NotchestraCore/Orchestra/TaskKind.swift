/// What a score task is about. The router picks agents by kind and complexity.
public enum TaskKind: String, Codable, Sendable, CaseIterable {
    case code, tests, ui, docs, research, refactor
}
