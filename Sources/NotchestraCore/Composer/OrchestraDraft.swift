/// The orchestra side of the composer ("Orquestra" in the mode picker). Folder and request come from
/// the `RunComposer` (shared with the simple run); the rest is here.
///
/// Unlike a review loop, an orchestra works in worktrees from HEAD, so uncommitted changes do not
/// block it: they are left out, and the composer says so (`Warning.uncommittedChangesLeftOut`).
public struct OrchestraDraft: Sendable, Equatable {
    public static let parallelRange = 1...6
    public static let roundsRange = 1...10

    public enum Blocker: Sendable, Equatable {
        case orchestraInProgress
        case missingDirectory
        case missingRequest
        case checkingProject
        case project(ProjectReadiness.State)
        /// No maestro in routing.json is in agents.json and installed.
        case noMaestro
        case invalidRouting(String)

        public var isEmptyField: Bool { self == .missingDirectory || self == .missingRequest }
    }

    public enum Warning: Sendable, Equatable {
        case notchestraRepository
        case uncommittedChangesLeftOut(count: Int)
    }

    public var maxParallel: Int
    public var maxRounds: Int
    public var autoApprove: Bool
    /// Runs the project's tests before the final review (the test gate).
    public var runTests: Bool
    /// The test command typed for the project; empty uses the detected one.
    public var testCommand: String

    public init(
        maxParallel: Int = 3, maxRounds: Int = OrchestraConfig.defaultMaxRounds, autoApprove: Bool = false,
        runTests: Bool = true, testCommand: String = ""
    ) {
        self.maxParallel = min(max(maxParallel, Self.parallelRange.lowerBound), Self.parallelRange.upperBound)
        self.maxRounds = min(max(maxRounds, Self.roundsRange.lowerBound), Self.roundsRange.upperBound)
        self.autoApprove = autoApprove
        self.runTests = runTests
        self.testCommand = testCommand
    }

    /// The typed test command, nil when empty.
    public var configuredTestCommand: String? {
        let line = testCommand.trimmingCharacters(in: .whitespacesAndNewlines)
        return line.isEmpty ? nil : line
    }

    /// Empty when the orchestra can start. `maestro` is the agent the router picks (nil: none).
    /// `conversation`: "Conversar com o maestro", where the request may be empty (it is made talking).
    public func blockers(
        composer: RunComposer, project: ProjectReadiness?, maestro: String?, routingError: String?,
        orchestraInProgress: Bool, conversation: Bool = false
    ) -> [Blocker] {
        var blockers: [Blocker] = orchestraInProgress ? [.orchestraInProgress] : []
        if composer.directory.trimmingCharacters(in: .whitespaces).isEmpty { blockers.append(.missingDirectory) }
        if !conversation, composer.task.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { blockers.append(.missingRequest) }
        if !composer.directory.isEmpty {
            if let project = composer.readiness(project) {
                switch project.state {
                case .clean, .dirty: break
                case .notFound, .notARepository, .noCommits: blockers.append(.project(project.state))
                }
            } else {
                blockers.append(.checkingProject)
            }
        }
        if let routingError {
            blockers.append(.invalidRouting(routingError))
        } else if maestro == nil {
            blockers.append(.noMaestro)
        }
        return blockers
    }

    public func warnings(composer: RunComposer, project: ProjectReadiness?) -> [Warning] {
        guard let project = composer.readiness(project) else { return [] }
        var warnings: [Warning] = []
        if project.isNotchestraRepository { warnings.append(.notchestraRepository) }
        if case .dirty(let files) = project.state { warnings.append(.uncommittedChangesLeftOut(count: files.count)) }
        return warnings
    }

    public func makeConfig(
        composer: RunComposer, project: ProjectReadiness?, maestro: String?, routingError: String?,
        orchestraInProgress: Bool, conversation: Bool = false
    ) -> OrchestraConfig? {
        guard blockers(composer: composer, project: project, maestro: maestro, routingError: routingError,
                       orchestraInProgress: orchestraInProgress, conversation: conversation).isEmpty
        else { return nil }
        return OrchestraConfig(
            request: composer.task.trimmingCharacters(in: .whitespacesAndNewlines),
            workingDirectory: composer.resolvedDirectory, maxParallel: maxParallel, maxRounds: maxRounds,
            autoApprove: autoApprove, maestro: maestro, runTests: runTests, testCommand: configuredTestCommand
        )
    }
}
