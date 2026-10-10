import Foundation

/// Runs only the reviewer, once, over the changes of a folder (no executor, no branch, no commits).
/// Used by "Mandar para revisão" in an interactive session, where the developer did the work by hand.
///
/// Events: `runStarted("review-once")`, `roundStarted(1, 1)`, the reviewer's agent events, `verdict`
/// and `runFinished`. A rejection ends with `.maxRoundsReached` (the only round was rejected), so the
/// UI shows it as "Reprovada". Logs go to `review.json`, `events.jsonl` and `round-01/` in the store
/// (`NotchestraPaths.reviews` by default, apart from the run history).
public struct ReviewOnce: Workflow {
    public static let name = "review-once"

    public let config: ReviewOnceConfig

    public init(config: ReviewOnceConfig) {
        self.config = config
    }

    public func run(context: RunContext) -> AsyncThrowingStream<RunEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    try await execute(context: context, continuation: continuation)
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private func execute(context: RunContext, continuation: AsyncThrowingStream<RunEvent, Error>.Continuation) async throws {
        // Preconditions: nothing is written to disk if these fail.
        let problems = config.validate()
        guard problems.isEmpty else { throw ReviewOnceError.invalidConfig(problems) }
        let reviewer = try context.agents.agent(id: config.reviewer)
        let directory = NotchestraPaths.resolve(config.workingDirectory)
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: directory.path, isDirectory: &isDir), isDir.boolValue else {
            throw ReviewOnceError.workingDirectoryNotFound(directory.path)
        }
        let git = Git(runner: context.runner, directory: directory)
        guard try await git.isRepository() else { throw ReviewOnceError.notAGitRepository(directory.path) }
        guard let head = try await git.headCommit() else { throw ReviewOnceError.noCommits(directory.path) }

        let scope: ReviewScope
        switch config.scope {
        case .uncommitted:
            guard try await !git.dirtyFiles(ignoring: context.ignoredPaths).isEmpty else { throw ReviewOnceError.nothingToReview(.uncommitted) }
            scope = .uncommitted
        case .commits(let base):
            let name = base.trimmingCharacters(in: .whitespaces)
            guard let hash = try? await git.run(["rev-parse", "--verify", "--quiet", "\(name)^{commit}"]), !hash.isEmpty else {
                throw ReviewOnceError.unknownCommit(name)
            }
            let count = Int((try? await git.run(["rev-list", "--count", "\(hash)..HEAD"])) ?? "") ?? 0
            guard count > 0 else { throw ReviewOnceError.nothingToReview(.commits(since: name)) }
            scope = .commits(since: hash)
        }
        try Task.checkCancellation()

        let resolved = config.with(workingDirectory: directory.path, scope: scope)
        let runId = context.runId
        let store = context.store
        var record = ReviewOnceRecord(reviewId: runId, config: resolved, startedAt: Date(), headCommit: head)
        try save(record, store)
        let sink = EventSink(runId: runId, store: store, continuation: continuation)
        let steps = WorkflowSteps(
            runId: runId, runner: context.runner, store: store, sink: sink,
            ignoredPaths: context.ignoredPaths, transientRetry: context.transientRetry, profiles: context.profiles
        )
        try sink.emit(.runStarted(runId: runId, workflow: Self.name))
        try sink.emit(.roundStarted(round: 1, maxRounds: 1))

        let outcome: RunOutcome
        do {
            switch try await steps.review(reviewer, prompt: ReviewOncePrompts.reviewer(config: resolved), round: 1, directory: directory) {
            case .verdict(let verdict):
                try store?.write(verdict, runId: runId, round: 1)
                try sink.emit(.verdict(round: 1, verdict))
                record.verdict = verdict
                outcome = verdict.approved ? .approved : .maxRoundsReached
                record.detail = "\(verdict.approved ? "Approved" : "Rejected"): \(verdict.summary)"
            case .failed(let detail):
                outcome = .reviewerFailed
                record.detail = detail
            case .invalid(let detail):
                outcome = .invalidVerdict
                record.detail = detail
            }
        } catch is CancellationError {
            outcome = .cancelled
            record.detail = "Review was cancelled."
        } catch {
            record.finishedAt = Date()
            record.detail = String(describing: error)
            record.calls = sink.calls
            try? save(record, store)
            throw error
        }
        record.finishedAt = Date()
        record.outcome = outcome
        record.calls = sink.calls
        try save(record, store)
        try sink.emit(.runFinished(outcome))
    }

    private func save(_ record: ReviewOnceRecord, _ store: RunStore?) throws {
        guard let store else { return }
        try JSONFiles.write(record, to: store.directory(for: record.reviewId).appendingPathComponent("review.json"))
    }

    /// Reads `review.json`.
    public static func record(reviewId: String, in store: RunStore) throws -> ReviewOnceRecord {
        let data = try Data(contentsOf: store.directory(for: reviewId).appendingPathComponent("review.json"))
        return try JSONFiles.decoder().decode(ReviewOnceRecord.self, from: data)
    }
}

extension NotchestraPaths {
    /// `~/Library/Application Support/Notchestra/reviews/`: review-once runs, apart from the run history.
    public static var reviews: URL {
        applicationSupport.appendingPathComponent("reviews", isDirectory: true)
    }
}
