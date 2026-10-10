import Foundation

/// Stores orchestras on disk:
/// ```
/// <root>/<orchestraId>/orchestra.json      OrchestraRecord
/// <root>/<orchestraId>/events.jsonl        OrchestraEvent per line, without live output
/// <root>/<orchestraId>/maestro/            prompts and answers of the maestro
/// ```
/// Task runs live in the `RunStore` as usual; `orchestra.json` lists their run ids per task.
public struct OrchestraStore: Sendable {
    public let root: URL

    public init(root: URL = OrchestraStore.defaultRoot) {
        self.root = root
    }

    public static var defaultRoot: URL {
        NotchestraPaths.applicationSupport.appendingPathComponent("orchestras", isDirectory: true)
    }

    public func directory(for id: String) -> URL {
        root.appendingPathComponent(id, isDirectory: true)
    }

    // MARK: Writing

    public func save(_ record: OrchestraRecord) throws {
        let dir = directory(for: record.orchestraId)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try RunStore.encoder(pretty: true).encode(record).write(to: dir.appendingPathComponent("orchestra.json"), options: .atomic)
    }

    /// Appends one event. Live output (agent lines inside task runs, maestro lines) is not stored
    /// here: task output is in the run's own log, maestro output in `maestro/`.
    public func append(_ event: OrchestraEvent, id: String, at date: Date = Date()) throws {
        if Self.isLiveOutput(event) { return }
        let dir = directory(for: id)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var line = try RunStore.encoder(pretty: false).encode(StoredOrchestraEvent(at: date, event: event))
        line.append(0x0A)
        let url = dir.appendingPathComponent("events.jsonl")
        if let handle = try? FileHandle(forWritingTo: url) {
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: line)
        } else {
            try line.write(to: url)
        }
    }

    /// Writes a maestro file (`plan-prompt.md`, `review-1-output.txt`).
    public func writeMaestro(_ text: String, id: String, file: String) throws {
        let dir = directory(for: id).appendingPathComponent("maestro", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data(text.utf8).write(to: dir.appendingPathComponent(file), options: .atomic)
    }

    /// Writes the whole output of a test gate run (`tests/tests-1.log`).
    public func writeTests(_ text: String, id: String, file: String) throws {
        let dir = directory(for: id).appendingPathComponent("tests", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data(text.utf8).write(to: dir.appendingPathComponent(file), options: .atomic)
    }

    /// Saves the pull request opened for a finished orchestra in its `orchestra.json`.
    public func setPullRequest(_ pullRequest: PullRequestInfo, id: String) throws {
        var record = try record(id: id)
        record.pullRequest = pullRequest
        try save(record)
    }

    static func isLiveOutput(_ event: OrchestraEvent) -> Bool {
        switch event {
        case .maestroOutput, .testOutput: true
        case .taskRun(_, .agentOutput): true
        default: false
        }
    }

    // MARK: Reading

    public func record(id: String) throws -> OrchestraRecord {
        let data = try Data(contentsOf: directory(for: id).appendingPathComponent("orchestra.json"))
        return try RunStore.decoder().decode(OrchestraRecord.self, from: data)
    }

    /// Events in order. A truncated last line (written while the process died) is skipped.
    public func events(id: String) throws -> [StoredOrchestraEvent] {
        let data = try Data(contentsOf: directory(for: id).appendingPathComponent("events.jsonl"))
        let decoder = RunStore.decoder()
        return data.split(separator: 0x0A).compactMap { try? decoder.decode(StoredOrchestraEvent.self, from: Data($0)) }
    }

    public func state(id: String) throws -> OrchestraState {
        OrchestraState.replay(try events(id: id))
    }

    public func readMaestro(id: String, file: String) -> String? {
        try? String(contentsOf: directory(for: id).appendingPathComponent("maestro/\(file)"), encoding: .utf8)
    }

    /// Every orchestra, newest first. Unreadable folders are skipped.
    public func list() -> [OrchestraRecord] {
        let ids = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
        return ids.compactMap { try? record(id: $0) }.sorted { $0.startedAt > $1.startedAt }
    }
}

/// Keeps `orchestra.json` and `events.jsonl` up to date while an orchestra runs.
final class OrchestraRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private let store: OrchestraStore
    private var record: OrchestraRecord
    private var state = OrchestraState()

    init(store: OrchestraStore, record: OrchestraRecord) {
        self.store = store
        self.record = record
    }

    func record(_ event: OrchestraEvent, at date: Date = Date()) {
        lock.withLock {
            state.apply(event, at: date)
            try? store.append(event, id: record.orchestraId, at: date)
            guard !OrchestraStore.isLiveOutput(event), !Self.isRunDetail(event) else { return }
            record.update(from: state)
            try? store.save(record)
        }
    }

    func writeMaestro(_ attempts: [Maestro.Attempt], prefix: String) {
        for (index, attempt) in attempts.enumerated() {
            let name = index == 0 ? prefix : "\(prefix)-retry"
            try? store.writeMaestro(attempt.prompt, id: record.orchestraId, file: "\(name)-prompt.md")
            try? store.writeMaestro(attempt.text, id: record.orchestraId, file: "\(name)-output.txt")
        }
    }

    func writeTests(_ output: String, file: String) {
        try? store.writeTests(output, id: record.orchestraId, file: file)
    }

    /// Round and agent events of a task run change nothing in `orchestra.json`, except what a
    /// call used, which goes into the costs.
    private static func isRunDetail(_ event: OrchestraEvent) -> Bool {
        switch event {
        case .taskRun(_, .agentUsage): false
        case .taskRun: true
        default: false
        }
    }
}
