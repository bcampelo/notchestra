import CryptoKit
import Foundation

/// The last "Testar" result of each agent (agents page or `notchestra agents check`), kept in
/// `agent-checks.json` so the orchestra router can skip an agent whose last test failed.
///
/// Each entry remembers a fingerprint of the definition it tested. When the agent changes in
/// agents.json (edited on the agents page or by hand), the old result no longer counts.
public struct AgentCheckLog: Sendable, Equatable, Codable {
    public struct Entry: Sendable, Equatable, Codable {
        public let date: Date
        public let succeeded: Bool
        /// Short reason, for display ("exited with code 1").
        public let summary: String?
        public let fingerprint: String

        public init(date: Date, succeeded: Bool, summary: String?, fingerprint: String) {
            self.date = date
            self.succeeded = succeeded
            self.summary = summary
            self.fingerprint = fingerprint
        }
    }

    public private(set) var entries: [String: Entry]

    public init(entries: [String: Entry] = [:]) {
        self.entries = entries
    }

    public static var defaultURL: URL {
        NotchestraPaths.applicationSupport.appendingPathComponent("agent-checks.json")
    }

    /// The entry of `agent`, when it tested the definition as it is now.
    public func entry(for agent: AgentDefinition) -> Entry? {
        guard let entry = entries[agent.id], entry.fingerprint == Self.fingerprint(agent) else { return nil }
        return entry
    }

    public func failedLastCheck(_ agent: AgentDefinition) -> Bool {
        entry(for: agent).map { !$0.succeeded } ?? false
    }

    public mutating func record(_ result: AgentCheck.Result, for agent: AgentDefinition, at date: Date = Date()) {
        entries[agent.id] = Entry(
            date: date, succeeded: result.succeeded, summary: result.succeeded ? nil : Self.summary(result),
            fingerprint: Self.fingerprint(agent)
        )
    }

    /// Ids whose last test of the current definition failed.
    public func failedIds(in catalog: AgentCatalog) -> Set<String> {
        Set(catalog.agents.filter(failedLastCheck).map(\.id))
    }

    // MARK: Disk

    /// Empty when the file does not exist or cannot be read.
    public static func load(from url: URL = defaultURL) -> AgentCheckLog {
        guard let data = try? Data(contentsOf: url) else { return AgentCheckLog() }
        return (try? JSONFiles.decoder().decode(AgentCheckLog.self, from: data)) ?? AgentCheckLog()
    }

    public func save(to url: URL = defaultURL) throws {
        try JSONFiles.write(self, to: url)
    }

    /// Reads the file, records the result and writes it back (the app and the CLI share it).
    public static func record(_ result: AgentCheck.Result, for agent: AgentDefinition, at date: Date = Date(), url: URL = defaultURL) throws {
        var log = load(from: url)
        log.record(result, for: agent, at: date)
        try log.save(to: url)
    }

    // MARK: Helpers

    static func fingerprint(_ agent: AgentDefinition) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = (try? encoder.encode(agent)) ?? Data(agent.id.utf8)
        return SHA256.hash(data: data).prefix(12).map { String(format: "%02x", $0) }.joined()
    }

    private static func summary(_ result: AgentCheck.Result) -> String {
        switch result {
        case .responded: "answered"
        case .failed(let code, _): "exited with code \(code)"
        case .emptyAnswer: "answered with nothing"
        case .timedOut(let seconds): "no answer after \(seconds) s"
        case .notFound(let executable): "'\(executable)' not found"
        case .couldNotStart(let reason): "could not start: \(reason)"
        }
    }
}
