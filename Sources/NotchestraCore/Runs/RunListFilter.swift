/// Chips above the run list (`Janela.dc.html`): Todas, Rodando, Aprovadas, Falhas.
public enum RunListFilter: String, Sendable, CaseIterable, Identifiable {
    case all
    case running
    case approved
    case failed

    public var id: String { rawValue }

    /// Whether a run with this status is listed. Interrupted and cancelled runs only show under `all`:
    /// nobody is running them, and nothing failed.
    public func matches(_ status: RunHistory.Status) -> Bool {
        switch self {
        case .all: true
        case .running: status == .running
        case .approved: status == .finished(.approved)
        case .failed:
            switch status {
            case .failed: true
            case .finished(let outcome): outcome != .approved && outcome != .cancelled
            case .running, .interrupted: false
            }
        }
    }

    /// The records this filter keeps, in the same order.
    public func apply<T>(_ items: [T], status: (T) -> RunHistory.Status) -> [T] {
        self == .all ? items : items.filter { matches(status($0)) }
    }
}
