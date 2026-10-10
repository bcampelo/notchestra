import CryptoKit
import Foundation

/// Watches the score file the maestro writes in a conversation (`MaestroConversation.scoreFile`)
/// and validates it with the `ScoreParser` every time its content changes.
public struct ScoreFileWatcher: Sendable {
    public enum State: Sendable, Equatable {
        /// No file yet (or it was removed).
        case waiting
        case ready(Score)
        /// The file is there but is not a plan that can run. The maestro may write it again.
        case invalid(String)
    }

    public let file: URL
    /// The user's request, kept in the score (empty: the plan's summary).
    public let request: String
    /// SHA-256 of the content read last (nil: no file).
    private var lastDigest: String?
    private var hasChecked = false

    public init(file: URL, request: String) {
        self.file = file
        self.request = request
    }

    /// The state when the file changed since the last check (always on the first one), else nil.
    public mutating func check() -> State? {
        let data = try? Data(contentsOf: file)
        let digest = data.map { SHA256.hash(data: $0).map { String(format: "%02x", $0) }.joined() }
        defer {
            hasChecked = true
            lastDigest = digest
        }
        guard !hasChecked || digest != lastDigest else { return nil }
        guard let data else { return .waiting }
        return Self.state(of: data, request: request)
    }

    static func state(of data: Data, request: String) -> State {
        guard let text = String(data: data, encoding: .utf8) else { return .invalid("The file is not UTF-8 text.") }
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return .waiting }
        do throws(ScoreParser.ParseError) {
            return .ready(try ScoreParser.parseFile(text, request: request))
        } catch {
            return .invalid(error.description)
        }
    }

    /// Checks every `interval` and yields each change, starting with the current state. Ends when the
    /// consumer stops.
    public func changes(every interval: Duration = .milliseconds(500)) -> AsyncStream<State> {
        AsyncStream { continuation in
            let task = Task {
                var watcher = self
                while !Task.isCancelled {
                    if let state = watcher.check() { continuation.yield(state) }
                    try? await Task.sleep(for: interval)
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
