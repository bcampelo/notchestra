import Foundation

/// What a UI can do to a running orchestra besides answering approvals: pause (no new tasks start;
/// running ones go on), resume, and hand over the edited plan before approving it.
public actor OrchestraControl {
    public private(set) var isPaused = false
    private var resumeWaiters: [UUID: CheckedContinuation<Void, Never>] = [:]
    private var editedScore: Score?
    private var onChange: (@Sendable (Bool) -> Void)?
    public private(set) var isCancelled = false
    private var cancelHandler: (@Sendable () -> Void)?

    public init() {}

    /// Stops the orchestra: kills the agents, removes the worktrees, keeps the branches and still
    /// ends the event stream with `.finished(.cancelled)` (cancelling the stream's consumer ends
    /// the stream right away instead). Safe to call more than once or before the run starts.
    public func cancel() {
        guard !isCancelled else { return }
        isCancelled = true
        if isPaused { resume() }
        cancelHandler?()
    }

    func setCancelHandler(_ handler: @escaping @Sendable () -> Void) {
        cancelHandler = handler
        if isCancelled { handler() }
    }

    public func pause() {
        guard !isPaused else { return }
        isPaused = true
        onChange?(true)
    }

    public func resume() {
        guard isPaused else { return }
        isPaused = false
        onChange?(false)
        let waiters = resumeWaiters.values
        resumeWaiters = [:]
        for waiter in waiters { waiter.resume() }
    }

    /// Returns when not paused (right away if it is not), or when the task is cancelled.
    public func waitUntilResumed() async {
        guard isPaused else { return }
        let id = UUID()
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                if Task.isCancelled || !isPaused {
                    continuation.resume()
                } else {
                    resumeWaiters[id] = continuation
                }
            }
        } onCancel: {
            Task { await self.release(id) }
        }
    }

    private func release(_ id: UUID) {
        resumeWaiters.removeValue(forKey: id)?.resume()
    }

    /// The plan as edited by the user. Call before answering the plan request with `approve`.
    public func submit(_ score: Score) {
        editedScore = score
    }

    func takeEditedScore() -> Score? {
        defer { editedScore = nil }
        return editedScore
    }

    func setOnChange(_ handler: (@Sendable (Bool) -> Void)?) {
        onChange = handler
    }
}
