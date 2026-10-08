import Foundation

/// Runs a workflow for a UI: forwards its events, adds the reason of the ending from `run.json`
/// and makes cancellation end with a proper `runFinished(.cancelled)` once the agent really stopped.
///
/// The workflow stream ends as soon as it is cancelled, before the agent is killed and the outcome
/// saved; `RunSession` waits for `run.json` to be closed and then reports what was saved.
public final class RunSession: @unchecked Sendable {
    public enum Update: Sendable, Equatable {
        case event(RunEvent)
        /// Reason of the ending (`RunRecord.detail`). Sent after `runFinished`.
        case detail(String?)
        /// The workflow threw: precondition (before `runStarted`) or infrastructure error.
        case failed(String)
    }

    public let workflow: any Workflow
    public let context: RunContext
    public var runId: String { context.runId }

    private let lock = NSLock()
    private var cancelRequested = false
    private var cancelAction: (@Sendable () -> Void)?

    public init(workflow: any Workflow, context: RunContext) {
        self.workflow = workflow
        self.context = context
    }

    /// Starts the run. Call once; the stream finishes after the last update.
    public func start() -> AsyncStream<Update> {
        let (stream, continuation) = AsyncStream.makeStream(of: Update.self)
        let workflow = workflow
        let context = context

        // Consumes the workflow. This is the task that `cancel()` cancels.
        let consumer = Task { () -> (finished: Bool, failure: String?) in
            do {
                var finished = false
                for try await event in workflow.run(context: context) {
                    continuation.yield(.event(event))
                    if case .runFinished = event { finished = true }
                }
                return (finished, nil)
            } catch is CancellationError {
                return (false, nil)
            } catch {
                return (false, String(describing: error))
            }
        }
        let cancelNow = lock.withLock {
            cancelAction = { consumer.cancel() }
            return cancelRequested
        }
        if cancelNow { consumer.cancel() }

        // Not cancelled itself, so it can keep waiting for run.json after a cancel.
        Task {
            let result = await consumer.value
            if let failure = result.failure {
                continuation.yield(.failed(failure))
            } else if result.finished {
                continuation.yield(.detail((try? context.store?.record(runId: context.runId))?.detail))
            } else {
                await self.finishStopped(continuation)
            }
            continuation.finish()
        }
        return stream
    }

    /// Stops the agent and ends the run as cancelled. Safe to call more than once, or before `start()`.
    public func cancel() {
        let action = lock.withLock {
            cancelRequested = true
            return cancelAction
        }
        action?()
    }

    /// The stream ended without `runFinished` (cancelled): report what the workflow saved.
    private func finishStopped(_ continuation: AsyncStream<Update>.Continuation) async {
        guard let store = context.store else {
            continuation.yield(.event(.runFinished(.cancelled)))
            return
        }
        guard let record = await store.waitForEnd(runId: context.runId) else {
            // Cancelled before the run started: nothing was written.
            continuation.yield(.event(.runFinished(.cancelled)))
            return
        }
        if let outcome = record.outcome {
            continuation.yield(.event(.runFinished(outcome)))
            continuation.yield(.detail(record.detail))
        } else {
            continuation.yield(.failed(record.detail ?? "The run stopped without an outcome."))
        }
    }
}
