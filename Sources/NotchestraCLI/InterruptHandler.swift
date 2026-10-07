import Foundation

/// Turns Ctrl-C into a callback. A second Ctrl-C exits immediately.
/// Install it as early as possible; an interrupt that arrives before `onInterrupt` is set is delivered when it is set.
final class InterruptHandler: @unchecked Sendable {
    private let source: DispatchSourceSignal
    private let lock = NSLock()
    private var count = 0
    private var action: (@Sendable () -> Void)?

    init() {
        signal(SIGINT, SIG_IGN)
        source = DispatchSource.makeSignalSource(signal: SIGINT, queue: .global())
        source.setEventHandler { [unowned self] in self.handle() }
        source.resume()
    }

    /// Sets what to do on the first Ctrl-C. Runs right away if Ctrl-C was already pressed.
    func onInterrupt(_ action: @escaping @Sendable () -> Void) {
        let alreadyInterrupted = lock.withLock {
            self.action = action
            return count > 0
        }
        if alreadyInterrupted { action() }
    }

    var interrupted: Bool { lock.withLock { count > 0 } }

    private func handle() {
        let (count, action) = lock.withLock { () -> (Int, (@Sendable () -> Void)?) in
            self.count += 1
            return (self.count, self.action)
        }
        guard count == 1 else { exit(130) }
        FileHandle.standardError.write(Data("\nCancelling… (Ctrl-C again to quit now)\n".utf8))
        action?()
    }

    deinit {
        source.cancel()
        signal(SIGINT, SIG_DFL)
    }
}
