import Foundation

/// One interactive agent session: an agent running in a terminal, in a project folder. The terminal
/// itself lives in the app; this is what the sidebar, the header and the quit prompt need to know.
///
/// A session can be restarted: the same entry runs the agent again (`launchCount` grows, the clock
/// starts over).
public struct TerminalSession: Sendable, Equatable, Identifiable {
    public enum Status: Sendable, Equatable {
        /// The executable is being resolved (login shell PATH) and started.
        case starting
        case running
        /// "Encerrar" was pressed: waiting for the process to end.
        case stopping
        case exited(SessionExit)
        /// Ended by "Encerrar" (the exit status does not matter then).
        case stopped
        /// Could not start (agent not found, folder missing).
        case failed(String)
    }

    public let id: UUID
    public let agentId: String
    public let agentName: String
    public let workingDirectory: String
    public private(set) var status: Status
    /// Start of the current launch.
    public private(set) var startedAt: Date
    public private(set) var endedAt: Date?
    public private(set) var launchCount: Int
    /// Command shown in the header, known after the launch was built.
    public private(set) var commandLine: String?
    /// Title set by the program (OSC 0/2), if any.
    public var title: String?

    public init(id: UUID = UUID(), agentId: String, agentName: String, workingDirectory: String, at date: Date = Date()) {
        self.id = id
        self.agentId = agentId
        self.agentName = agentName
        self.workingDirectory = workingDirectory
        status = .starting
        startedAt = date
        launchCount = 1
    }

    // MARK: Derived

    public var projectName: String { URL(fileURLWithPath: workingDirectory).lastPathComponent }

    /// The process exists (or is about to): the LED is lit and quitting asks first.
    public var isAlive: Bool {
        switch status {
        case .starting, .running, .stopping: true
        case .exited, .stopped, .failed: false
        }
    }

    /// Running and accepting input (paste, review).
    public var isRunning: Bool { status == .running }

    public var canStop: Bool { status == .running || status == .starting }

    /// Reiniciar is offered once the process is gone, and also while it runs (kills and starts again).
    public var canRestart: Bool { status != .starting && status != .stopping }

    /// Time of the current launch; frozen when it ends.
    public func elapsed(at now: Date) -> TimeInterval {
        max(0, (endedAt ?? now).timeIntervalSince(startedAt))
    }

    /// Short state for the sidebar and lists.
    public var statusText: String {
        switch status {
        case .starting: "Abrindo"
        case .running: "Rodando"
        case .stopping: "Encerrando"
        case .exited(let exit): exit.isSuccess ? "Terminou" : exit.message
        case .stopped: "Encerrada"
        case .failed: "Não abriu"
        }
    }

    // MARK: Transitions

    /// The process was started with `launch`.
    public mutating func started(_ launch: SessionLaunch) {
        guard status == .starting else { return }
        commandLine = launch.commandLine
        status = .running
    }

    public mutating func failedToStart(_ reason: String, at date: Date = Date()) {
        guard status == .starting else { return }
        status = .failed(reason)
        endedAt = date
    }

    /// "Encerrar" was pressed.
    public mutating func stopRequested() {
        guard canStop else { return }
        status = .stopping
    }

    /// The process ended. After "Encerrar" the session counts as stopped, whatever the status.
    public mutating func ended(_ exit: SessionExit, at date: Date = Date()) {
        switch status {
        case .running: status = .exited(exit)
        case .stopping, .starting: status = .stopped
        case .exited, .stopped, .failed: return
        }
        endedAt = date
    }

    /// Starts over: the app kills the old process (if any) and launches again.
    public mutating func restart(at date: Date = Date()) {
        guard canRestart else { return }
        status = .starting
        startedAt = date
        endedAt = nil
        title = nil
        launchCount += 1
    }
}
