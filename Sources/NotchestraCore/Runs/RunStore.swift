import Foundation

/// Stores runs on disk:
/// ```
/// <root>/<runId>/run.json
/// <root>/<runId>/events.jsonl
/// <root>/<runId>/round-01/...
/// ```
public struct RunStore: Sendable {
    public let root: URL
    /// Orchestras, read to recover `RunRecord.orchestra` of task runs recorded before the field existed.
    public let orchestras: OrchestraStore

    /// - Parameter orchestras: by default the `orchestras` folder next to `root` (both live in
    ///   Application Support).
    public init(root: URL = NotchestraPaths.runs, orchestras: URL? = nil) {
        self.root = root
        self.orchestras = OrchestraStore(
            root: orchestras ?? root.deletingLastPathComponent().appendingPathComponent("orchestras", isDirectory: true)
        )
    }

    // MARK: Run ids

    /// `20261007-194500-ab12`: sortable by date, with a random suffix to avoid collisions.
    public static func makeRunId(date: Date = Date(), suffix: String? = nil) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let random = suffix ?? String(format: "%04x", UInt16.random(in: .min ... .max))
        return "\(formatter.string(from: date))-\(random)"
    }

    // MARK: Paths

    public func directory(for runId: String) -> URL {
        root.appendingPathComponent(runId, isDirectory: true)
    }

    public func roundDirectory(for runId: String, round: Int) -> URL {
        directory(for: runId).appendingPathComponent(String(format: "round-%02d", round), isDirectory: true)
    }

    // MARK: Writing

    /// Creates the run directory if needed and writes `run.json`.
    public func save(_ record: RunRecord) throws {
        let dir = directory(for: record.runId)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Self.encoder(pretty: true).encode(record).write(to: dir.appendingPathComponent("run.json"), options: .atomic)
    }

    /// Appends one line to `events.jsonl`, and the event's text to `output.log` (`RunLog`).
    public func append(_ event: RunEvent, runId: String, at date: Date = Date()) throws {
        var line = try Self.encoder(pretty: false).encode(StoredEvent(at: date, event: event))
        line.append(0x0A)
        let url = directory(for: runId).appendingPathComponent("events.jsonl")
        if !FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.createDirectory(at: directory(for: runId), withIntermediateDirectories: true)
            FileManager.default.createFile(atPath: url.path, contents: nil)
        }
        try Self.appendData(line, to: url)
        // The plain-text log for `tail -f` ("Abrir no Terminal"). A failure here never loses the event.
        let text = RunLog.lines(for: event).map { $0 + "\n" }.joined()
        if !text.isEmpty { try? Self.appendData(Data(text.utf8), to: logURL(for: runId)) }
    }

    private static func appendData(_ data: Data, to url: URL) throws {
        if !FileManager.default.fileExists(atPath: url.path) {
            FileManager.default.createFile(atPath: url.path, contents: nil)
        }
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: data)
    }

    // MARK: Plain-text log

    /// `output.log` of the run (`RunLog`).
    public func logURL(for runId: String) -> URL {
        directory(for: runId).appendingPathComponent(RunLog.fileName)
    }

    /// The log, built from `events.jsonl` when the run was recorded before it existed. Nil when the run
    /// has no folder.
    @discardableResult
    public func ensureLog(runId: String) -> URL? {
        let url = logURL(for: runId)
        if FileManager.default.fileExists(atPath: url.path) { return url }
        guard FileManager.default.fileExists(atPath: directory(for: runId).path) else { return nil }
        let text = RunLog.text(of: tolerantEvents(runId: runId).map(\.event))
        guard (try? Data(text.utf8).write(to: url, options: .atomic)) != nil else { return nil }
        return url
    }

    /// Writes a file inside `round-NN/`.
    public func write(_ contents: String, runId: String, round: Int, file: String) throws {
        let dir = roundDirectory(for: runId, round: round)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data(contents.utf8).write(to: dir.appendingPathComponent(file), options: .atomic)
    }

    public func write(_ verdict: Verdict, runId: String, round: Int) throws {
        let data = try Self.encoder(pretty: true).encode(verdict)
        try write(String(decoding: data, as: UTF8.self), runId: runId, round: round, file: "verdict.json")
    }

    // MARK: Reading

    public func record(runId: String) throws -> RunRecord {
        let data = try Data(contentsOf: directory(for: runId).appendingPathComponent("run.json"))
        var record = try Self.decoder().decode(RunRecord.self, from: data)
        // Migration on read: the file on disk is left as it is.
        if record.orchestra == nil {
            record.orchestra = RunOrigin.recovered(for: record, orchestras: orchestras)
        }
        return record
    }

    public func events(runId: String) throws -> [StoredEvent] {
        let text = try String(contentsOf: directory(for: runId).appendingPathComponent("events.jsonl"), encoding: .utf8)
        let decoder = Self.decoder()
        return try text.split(separator: "\n").map { try decoder.decode(StoredEvent.self, from: Data($0.utf8)) }
    }

    public func verdict(runId: String, round: Int) -> Verdict? {
        let url = roundDirectory(for: runId, round: round).appendingPathComponent("verdict.json")
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? Self.decoder().decode(Verdict.self, from: data)
    }

    /// A file inside `round-NN/` (prompts, outputs), or nil when it does not exist.
    public func read(runId: String, round: Int, file: String) -> String? {
        try? String(contentsOf: roundDirectory(for: runId, round: round).appendingPathComponent(file), encoding: .utf8)
    }

    /// The raw output of the executor's latest call among `runIds` (newest run and round first), for
    /// the conversation id a taken over task resumes. Only structured agents save one.
    public func lastExecutorOutput(runIds: [String]) -> String? {
        for runId in runIds.reversed() {
            let rounds = (try? record(runId: runId))?.rounds ?? 0
            for round in stride(from: rounds, through: 1, by: -1) {
                if let raw = read(runId: runId, round: round, file: "executor-raw-output.txt"), !raw.isEmpty { return raw }
            }
        }
        return nil
    }

    /// Name of the prompt file of one agent execution, as written by `ReviewLoop`.
    public static func promptFile(role: AgentRole, attempt: Int) -> String {
        switch role {
        case .executor: "executor-prompt.md"
        case .reviewer: attempt > 1 ? "reviewer-retry-prompt.md" : "reviewer-prompt.md"
        }
    }

    /// Exact prompt an agent received in a transcript segment.
    public func prompt(runId: String, segment: RunTranscript.Segment) -> String? {
        read(runId: runId, round: segment.round, file: Self.promptFile(role: segment.role, attempt: segment.attempt))
    }

    /// Prompts of several segments by segment id, for the terminal "Prompt" tab. Missing files are left out.
    public func prompts(runId: String, segments: [RunTranscript.Segment]) -> [Int: String] {
        var result: [Int: String] = [:]
        for segment in segments {
            if let prompt = prompt(runId: runId, segment: segment) { result[segment.id] = prompt }
        }
        return result
    }

    /// Rebuilds a past (or running) run for the detail screen. A missing `events.jsonl` gives an empty
    /// timeline; unreadable lines at the end (a run killed mid-write) are skipped.
    public func detail(runId: String) throws -> RunDetail {
        let record = try record(runId: runId)
        return RunDetail.replay(record: record, events: tolerantEvents(runId: runId))
    }

    /// Like `events(runId:)` but skips lines that do not decode instead of throwing.
    public func tolerantEvents(runId: String) -> [StoredEvent] {
        let url = directory(for: runId).appendingPathComponent("events.jsonl")
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        let decoder = Self.decoder()
        return text.split(separator: "\n").compactMap { try? decoder.decode(StoredEvent.self, from: Data($0.utf8)) }
    }

    /// Last time anything was written for the run (`events.jsonl` or `run.json`).
    public func lastActivity(runId: String) -> Date? {
        let dir = directory(for: runId)
        return ["events.jsonl", "run.json"].compactMap { name in
            (try? FileManager.default.attributesOfItem(atPath: dir.appendingPathComponent(name).path))?[.modificationDate] as? Date
        }.max()
    }

    /// All readable runs, newest first. Folders without a valid `run.json` are skipped.
    public func list() -> [RunRecord] {
        let ids = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
        return recoverOrphanTasks(ids.sorted(by: >).compactMap { try? record(runId: $0) })
    }

    /// Migration of orchestra task runs recorded before `RunRecord.orchestra` whose `orchestra.json` is
    /// gone: the project is the one, among the projects of the other runs (newest first), that has the
    /// run's base commit. The origin found is written to `run.json` of closed runs (only the new key;
    /// nothing else changes), so it is not searched again.
    private func recoverOrphanTasks(_ records: [RunRecord]) -> [RunRecord] {
        guard records.contains(where: { $0.orchestra == nil && RunOrigin.taskOf($0) != nil }) else { return records }
        var candidates: [String] = []
        for record in records where record.orchestra != nil || RunOrigin.taskOf(record) == nil {
            if !candidates.contains(record.projectPath) { candidates.append(record.projectPath) }
        }
        var projectOfCommit: [String: String?] = [:]
        return records.map { record in
            guard record.orchestra == nil, RunOrigin.taskOf(record) != nil, let commit = record.baseCommit else { return record }
            var recovered = record
            recovered.orchestra = RunOrigin.recovered(for: record, candidates: candidates) { project, commit in
                if let known = projectOfCommit[commit] { return known == project }
                guard RunOrigin.gitHasCommit(project: project, commit: commit) else { return false }
                projectOfCommit[commit] = project
                return true
            }
            if recovered.orchestra == nil { projectOfCommit[commit] = .some(nil) }
            if recovered.orchestra != nil, !recovered.isOpen { try? save(recovered) }
            return recovered
        }
    }

    /// Waits until `run.json` is closed (`finishedAt` set), for example after cancelling a run while the
    /// workflow stops the agent. Returns nil if the run never started (no `run.json` after `startGrace`).
    public func waitForEnd(
        runId: String, timeout: Duration = .seconds(15), startGrace: Duration = .seconds(1)
    ) async -> RunRecord? {
        let clock = ContinuousClock()
        let start = clock.now
        // Agent kill grace is 5 s by default, so 15 s is plenty.
        while clock.now - start < timeout {
            let record = try? record(runId: runId)
            if let record, record.finishedAt != nil { return record }
            if record == nil && clock.now - start > startGrace { return nil }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return try? record(runId: runId)
    }

    // MARK: Coding

    static func encoder(pretty: Bool) -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = pretty ? [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes] : [.sortedKeys, .withoutEscapingSlashes]
        return encoder
    }

    static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
