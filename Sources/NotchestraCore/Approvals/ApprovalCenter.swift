import Foundation

/// Holds the open requests and gives each one to the first answer from any channel.
///
/// The workflow calls `ask` and waits. Channels watch `changes()` (or `pending`) and call
/// `respond`. Later answers to the same request are refused, so two channels never both decide.
public actor ApprovalCenter {
    public enum Change: Sendable, Equatable {
        case requested(ApprovalRequest)
        case resolved(ApprovalRequest, ApprovalResponse)
        /// The asker stopped waiting (cancelled).
        case withdrawn(ApprovalRequest)
    }

    public enum RespondError: Error, Equatable, CustomStringConvertible {
        case unknownRequest(String)
        case unknownOption(String)

        public var description: String {
            switch self {
            case .unknownRequest(let id): "No open request '\(id)'. It was already answered or withdrawn."
            case .unknownOption(let id): "The request has no option '\(id)'."
            }
        }
    }

    private struct Open {
        let request: ApprovalRequest
        var waiters: [CheckedContinuation<ApprovalResponse, Error>]
        var response: ApprovalResponse?
    }

    private var open: [String: Open] = [:]
    private var order: [String] = []
    private var history: [(ApprovalRequest, ApprovalResponse)] = []
    private var watchers: [UUID: AsyncStream<Change>.Continuation] = [:]

    public init() {}

    /// Requests waiting for an answer, oldest first.
    public var pending: [ApprovalRequest] {
        order.compactMap { open[$0]?.request }
    }

    /// Answered requests, oldest first.
    public var resolved: [(request: ApprovalRequest, response: ApprovalResponse)] {
        history.map { (request: $0.0, response: $0.1) }
    }

    /// Opens the request and waits for the first answer. Cancelling the task withdraws it and
    /// throws `CancellationError`.
    public func ask(_ request: ApprovalRequest) async throws -> ApprovalResponse {
        try Task.checkCancellation()
        if open[request.id] == nil {
            open[request.id] = Open(request: request, waiters: [], response: nil)
            order.append(request.id)
            broadcast(.requested(request))
        }
        let id = request.id
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                if let response = open[id]?.response {
                    continuation.resume(returning: response)
                } else if open[id] != nil {
                    open[id]?.waiters.append(continuation)
                } else {
                    continuation.resume(throwing: CancellationError())
                }
            }
        } onCancel: {
            Task { await self.withdraw(id) }
        }
    }

    /// Answers a request. The first answer wins; the others get `unknownRequest`.
    @discardableResult
    public func respond(
        to requestId: String, option optionId: String, channel: String,
        respondedBy: String? = nil, note: String? = nil, at date: Date = Date()
    ) throws(RespondError) -> ApprovalResponse {
        guard let entry = open[requestId] else { throw .unknownRequest(requestId) }
        guard entry.request.option(id: optionId) != nil else { throw .unknownOption(optionId) }
        let response = ApprovalResponse(
            requestId: requestId, optionId: optionId, channel: channel, respondedBy: respondedBy,
            respondedAt: date, note: note
        )
        open[requestId] = nil
        order.removeAll { $0 == requestId }
        history.append((entry.request, response))
        for waiter in entry.waiters { waiter.resume(returning: response) }
        broadcast(.resolved(entry.request, response))
        return response
    }

    /// Removes a request nobody answered (the asker gave up). Waiters get `CancellationError`.
    public func withdraw(_ requestId: String) {
        guard let entry = open.removeValue(forKey: requestId) else { return }
        order.removeAll { $0 == requestId }
        for waiter in entry.waiters { waiter.resume(throwing: CancellationError()) }
        broadcast(.withdrawn(entry.request))
    }

    /// Every change from now on. Starts with `.requested` for each open request, so a channel that
    /// connects late still sees them.
    public func changes() -> AsyncStream<Change> {
        let (stream, continuation) = AsyncStream<Change>.makeStream()
        let id = UUID()
        watchers[id] = continuation
        for request in pending { continuation.yield(.requested(request)) }
        continuation.onTermination = { _ in Task { await self.stopWatching(id) } }
        return stream
    }

    private func stopWatching(_ id: UUID) {
        watchers[id] = nil
    }

    private func broadcast(_ change: Change) {
        for watcher in watchers.values { watcher.yield(change) }
    }
}
