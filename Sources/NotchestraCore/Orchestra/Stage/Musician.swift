import Foundation

/// One agent of the orchestra drawn on the stage: its fixed seat and instrument, its pose (from the
/// state of its tasks) and the tasks it is on now (one badge each, `T2` `T5`).
public struct Musician: Sendable, Equatable, Identifiable {
    public enum Pose: String, Sendable, CaseIterable {
        /// Executing: the instrument up, moving with the agent's lines per second.
        case playing
        /// Reviewing (or its task is under review): head tilted, instrument down.
        case listening
        /// A task of it failed and waits for a decision: hand up, amber outline.
        case handRaised
        /// Waiting on a dependency, or no task now: still.
        case idle
        /// A task of it was approved and merged a moment ago: a quick bow, then idle.
        case bowing

        /// When an agent is on several tasks, the pose of the most urgent wins.
        var priority: Int {
            switch self {
            case .handRaised: 0
            case .playing: 1
            case .listening: 2
            case .bowing: 3
            case .idle: 4
            }
        }

        /// "Tocando", for the hover and accessibility.
        public var title: String {
            switch self {
            case .playing: "Tocando"
            case .listening: "Ouvindo"
            case .handRaised: "Precisa de decisão"
            case .idle: "Parado"
            case .bowing: "Reverência"
            }
        }

        /// The LED is lit (playing, listening, asking or bowing).
        public var isLit: Bool { self != .idle }

        /// The instrument follows the agent's output only while playing.
        public var followsOutput: Bool { self == .playing }
    }

    /// A task the musician is on now, for its badge and the hover.
    public struct Part: Sendable, Equatable, Identifiable {
        public let taskId: String
        /// "T3 · TESTES".
        public let label: String
        public let title: String
        public let pose: Pose
        /// The last tool, command or error of this agent on the task (its last text while it has none).
        public let lastAction: String?
        /// The task has a run: its terminal window can open.
        public let hasRun: Bool

        public var id: String { taskId }

        public init(taskId: String, label: String, title: String, pose: Pose, lastAction: String?, hasRun: Bool) {
            self.taskId = taskId
            self.label = label
            self.title = title
            self.pose = pose
            self.lastAction = lastAction
            self.hasRun = hasRun
        }

        /// "T3".
        public var badge: String { taskId.uppercased() }
    }

    public let agentId: String
    public let seat: Int
    public let instrument: Instrument
    public let position: SeatChart.Point
    public let pose: Pose
    /// Tasks it is on now, the one that gives the pose first. Empty when idle without a task.
    public let parts: [Part]
    /// Lines per second of the agent over the tasks it works on now.
    public let rate: Double
    /// Output lines of the agent so far, for the beat of its instrument (`BatonMotion`).
    public let lineCount: Int

    public var id: String { agentId }

    public init(
        agentId: String, seat: Int, instrument: Instrument, position: SeatChart.Point, pose: Pose,
        parts: [Part], rate: Double, lineCount: Int
    ) {
        self.agentId = agentId
        self.seat = seat
        self.instrument = instrument
        self.position = position
        self.pose = pose
        self.parts = parts
        self.rate = rate
        self.lineCount = lineCount
    }

    /// The task a click opens (the terminal window of it).
    public var mainPart: Part? { parts.first }
}
