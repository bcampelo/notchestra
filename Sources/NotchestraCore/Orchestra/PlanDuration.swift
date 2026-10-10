/// How long a plan is expected to take, shown before it is approved. Each task gets typical minutes
/// by complexity and kind (executor and review together, usually more than one round), scaled by the
/// speed of its executor; the plan's time is a simulation of the scheduler: a task starts when its
/// dependencies end and fewer than `maxParallel` tasks are running.
public struct PlanDuration: Sendable, Equatable {
    /// Wall-clock minutes from the first task to the last.
    public var minutes: Double
    /// Minutes of each task alone, by task id.
    public var taskMinutes: [String: Double]

    public init(minutes: Double, taskMinutes: [String: Double]) {
        self.minutes = minutes
        self.taskMinutes = taskMinutes
    }

    /// Typical minutes of a code task by complexity (1, 2, 3), review included.
    public static let baseMinutes: [Double] = [6, 14, 25]

    /// The speed the base minutes assume (Sonnet and Gemini Pro in the standard profiles).
    public static let referenceSpeed = 2.0

    /// Minutes of one task with an executor of relative `speed` (nil counts as the reference).
    /// The speed factor is kept between 0.5 and 2, so one profile never makes a task look free or endless.
    public static func minutes(for task: ScoreTask, speed: Double?) -> Double {
        let base = baseMinutes[min(max(task.complexity, 1), 3) - 1] * (TokenEstimate.kindFactor[task.kind] ?? 1)
        let factor = speed.map { $0 > 0 ? referenceSpeed / $0 : 1 } ?? 1
        return base * min(max(factor, 0.5), 2)
    }

    /// - Parameter speed: relative speed of an agent (`ModelProfile.speed`), nil without a profile.
    public init(score: Score, maxParallel: Int, speed: (String) -> Double? = { _ in nil }) {
        var durations: [String: Double] = [:]
        for task in score.tasks {
            durations[task.id] = Self.minutes(for: task, speed: task.executor.flatMap(speed))
        }
        let known = Set(score.tasks.map(\.id))
        let slots = max(1, maxParallel)
        var pending = score.tasks
        var running: [(id: String, end: Double)] = []
        var finished: [String: Double] = [:]
        var now = 0.0
        while !pending.isEmpty || !running.isEmpty {
            var index = 0
            while running.count < slots, index < pending.count {
                let task = pending[index]
                let deps = task.dependsOn.filter { known.contains($0) && $0 != task.id }
                if deps.allSatisfy({ finished[$0] != nil }) {
                    running.append((task.id, now + (durations[task.id] ?? 0)))
                    pending.remove(at: index)
                } else {
                    index += 1
                }
            }
            if running.isEmpty, let task = pending.first {
                // A cycle: nothing can start, so the next task runs as if it had no dependencies.
                running.append((task.id, now + (durations[task.id] ?? 0)))
                pending.removeFirst()
            }
            guard let next = running.map(\.end).min() else { break }
            now = next
            for item in running where item.end <= next { finished[item.id] = item.end }
            running.removeAll { $0.end <= next }
        }
        self.init(minutes: now, taskMinutes: durations)
    }

    /// "≈ 25 min", "≈ 1 h 10 min". Rounded up to 5 minutes from 10 minutes on.
    public var text: String { Self.text(minutes: minutes) }

    public static func text(minutes: Double) -> String {
        guard minutes > 0 else { return "≈ 0 min" }
        var whole = Int(minutes.rounded(.up))
        if whole >= 10 { whole = (whole + 4) / 5 * 5 }
        if whole < 60 { return "≈ \(whole) min" }
        let hours = whole / 60, rest = whole % 60
        return rest == 0 ? "≈ \(hours) h" : "≈ \(hours) h \(rest) min"
    }
}
