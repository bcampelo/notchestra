#if DEBUG
import NotchestraCore

/// Debug only: stands in for `GlobalHotKey` in snapshots, so rendering does not register anything.
@MainActor
final class FakeHotKeyRegistrar: HotKeyRegistering {
    var onPress: (() -> Void)?
    private let inUse: Bool

    init(inUse: Bool = false) {
        self.inUse = inUse
    }

    func register(_ hotKey: HotKey) throws(HotKeyRegistrationError) {
        if inUse { throw .inUse }
    }

    func unregister() {}
}
#endif
