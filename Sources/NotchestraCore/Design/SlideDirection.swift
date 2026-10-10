/// Direction of a `troca` (MASTER, "Movimento"): the next run slides in the way the user navigated.
/// Going down the list (or into a task run from the stage) is `forward`, the next one comes from
/// below; going up (or back to the stage) is `backward`, it comes from above.
public enum SlideDirection: Sendable, Equatable {
    case forward
    case backward
    /// Not a navigation between two items (first pick, cleared selection): only a fade.
    case none

    /// From `old` to `new` in a list of ids in screen order.
    public static func between(_ old: String?, _ new: String?, in ids: [String]) -> SlideDirection {
        guard let old, let new, old != new,
              let from = ids.firstIndex(of: old), let to = ids.firstIndex(of: new) else { return .none }
        return to > from ? .forward : .backward
    }

    /// Signed offset (points) the incoming view starts from: below for `forward`, above for `backward`.
    public func entryOffset(distance: Double = Motion.swapDistance, reduceMotion: Bool) -> Double {
        guard !reduceMotion else { return 0 }
        switch self {
        case .forward: return distance
        case .backward: return -distance
        case .none: return 0
        }
    }
}
