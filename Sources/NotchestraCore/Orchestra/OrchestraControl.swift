import Foundation

/// What a UI can do to a running orchestra besides answering approvals: pause (no new tasks start;
/// running ones go on), resume, hand over the edited plan before approving it, and take a task over
/// ("Assumir") and hand it back.
public actor OrchestraControl {
    /// A request about one task, read by the scheduler.
    enum Command: Sendable, Equatable {
        case takeOver(taskId: String)
        case handBack(taskId: String, TaskHandBack)
    }

    private var commands: [Command] = []
    private var commandWaiter: (id: UUID, continuation: CheckedContinuation<Command?, Never>)?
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

    // MARK: Taking a task over

    /// "Assumir": stops the task's agent (or takes the decision it waits for) and keeps its worktree
    /// for an interactive session. The orchestra answers with `.taskTakenOver`. Ignored when the task
    /// cannot be taken over now (not running nor waiting for a decision, or a conflict resolution).
    public func takeOver(_ taskId: String) {
        push(.takeOver(taskId: taskId))
    }

    /// The session of a taken over task closed: what to do with its worktree. Answered with
    /// `.taskHandedBack`. Ignored when the task is not taken over.
    public func handBack(_ taskId: String, _ choice: TaskHandBack) {
        push(.handBack(taskId: taskId, choice))
    }

    private func push(_ command: Command) {
        if let waiter = commandWaiter {
            commandWaiter = nil
            waiter.continuation.resume(returning: command)
        } else {
            commands.append(command)
        }
    }

    /// The oldest command not read yet, waiting for one if there is none. Nil when the task is cancelled.
    func nextCommand() async -> Command? {
        if !commands.isEmpty { return commands.removeFirst() }
        let id = UUID()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Command?, Never>) in
                if Task.isCancelled {
                    continuation.resume(returning: nil)
                } else if !commands.isEmpty {
                    continuation.resume(returning: commands.removeFirst())
                } else {
                    commandWaiter?.continuation.resume(returning: nil)
                    commandWaiter = (id, continuation)
                }
            }
        } onCancel: {
            Task { await self.releaseCommandWaiter(id) }
        }
    }

    private func releaseCommandWaiter(_ id: UUID) {
        guard let waiter = commandWaiter, waiter.id == id else { return }
        commandWaiter = nil
        waiter.continuation.resume(returning: nil)
    }

    func setOnChange(_ handler: (@Sendable (Bool) -> Void)?) {
        onChange = handler
    }
}
