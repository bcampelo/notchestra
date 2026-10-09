import Foundation

/// What the terminal view shows for a tab, built from the run transcript.
///
/// The content of an agent tab only grows while the run goes on (lines are appended at the end, and a
/// segment of a tab finishes before the next one of the same tab starts). That lets the view append only
/// the new lines: `lineCount` tells how many there are, `lines(from:)` gives the ones after an offset.
public enum TerminalContent {
    /// Agent tabs in the order the agents first ran, then "Prompt". Empty before the first agent starts.
    /// - Parameter round: only the agents of this round; nil for the whole run.
    public static func tabs(in transcript: RunTranscript, round: Int?) -> [TerminalTabInfo] {
        let segments = transcript.segments(round: round)
        guard !segments.isEmpty else { return [] }
        var order: [TerminalTab] = []
        var running: Set<TerminalTab> = []
        var failed: Set<TerminalTab> = []
        for segment in segments {
            let tab = TerminalTab.agent(agentId: segment.agentId, role: segment.role)
            if !order.contains(tab) { order.append(tab) }
            if segment.isRunning { running.insert(tab) }
            if let code = segment.exitCode, code != 0 { failed.insert(tab) }
        }
        return order.map { TerminalTabInfo(tab: $0, isRunning: running.contains($0), hasFailure: failed.contains($0)) }
            + [TerminalTabInfo(tab: .prompt)]
    }

    /// Tab to show when the user did not pick one: the agent running now, or the last one that ran.
    public static func defaultTab(in transcript: RunTranscript, round: Int?) -> TerminalTab? {
        let segments = transcript.segments(round: round)
        guard let segment = segments.last(where: \.isRunning) ?? segments.last else { return nil }
        return .agent(agentId: segment.agentId, role: segment.role)
    }

    /// `tab` when it exists in the scope, otherwise the default one.
    public static func resolve(_ tab: TerminalTab?, in transcript: RunTranscript, round: Int?) -> TerminalTab? {
        if let tab, tabs(in: transcript, round: round).contains(where: { $0.tab == tab }) { return tab }
        return defaultTab(in: transcript, round: round)
    }

    // MARK: Agent output

    /// Number of lines of an agent tab (headers and failure lines included). 0 for the prompt tab.
    public static func lineCount(of tab: TerminalTab, in transcript: RunTranscript, round: Int?) -> Int {
        segments(of: tab, in: transcript, round: round).reduce(0) { $0 + count(of: $1) }
    }

    /// Lines of an agent tab, starting at `offset`. Each execution starts with a header with its round,
    /// and one that failed ends with its exit code.
    public static func lines(
        of tab: TerminalTab, in transcript: RunTranscript, round: Int?, from offset: Int = 0
    ) -> [TerminalLine] {
        var skip = max(0, offset)
        var result: [TerminalLine] = []
        for segment in segments(of: tab, in: transcript, round: round) {
            let count = count(of: segment)
            if skip >= count {
                skip -= count
                continue
            }
            var lines = [TerminalLine(.header, header(of: segment))]
            lines += segment.lines.map { TerminalLine(kind(of: $0), $0.text) }
            if let code = segment.exitCode, code != 0 { lines.append(TerminalLine(.failure, "Saiu com código \(code)")) }
            result += lines.dropFirst(skip)
            skip = 0
        }
        return result
    }

    // MARK: Prompts

    /// Prompt tab: the exact prompt of each agent execution in the scope, in order.
    /// - Parameter prompts: prompt text by segment id (`RunStore.prompt(runId:segment:)`); a missing one
    ///   is shown as not found.
    public static func promptLines(in transcript: RunTranscript, round: Int?, prompts: [Int: String]) -> [TerminalLine] {
        var result: [TerminalLine] = []
        for segment in transcript.segments(round: round) {
            if !result.isEmpty { result.append(TerminalLine(.prompt, "")) }
            let tab = TerminalTab.agent(agentId: segment.agentId, role: segment.role)
            result.append(TerminalLine(.header, "\(tab.title) · \(header(of: segment))"))
            if let prompt = prompts[segment.id] {
                result += prompt.split(separator: "\n", omittingEmptySubsequences: false).map { TerminalLine(.prompt, String($0)) }
            } else {
                result.append(TerminalLine(.failure, "Prompt não encontrado na pasta da execução."))
            }
        }
        return result
    }

    // MARK: Copy

    /// Text copied by "Copiar tudo": every line, without styling.
    public static func plainText(_ lines: [TerminalLine]) -> String {
        lines.map(\.text).joined(separator: "\n")
    }

    // MARK: Helpers

    static func segments(of tab: TerminalTab, in transcript: RunTranscript, round: Int?) -> [RunTranscript.Segment] {
        guard case .agent(let agentId, let role) = tab else { return [] }
        return transcript.segments(round: round).filter { $0.agentId == agentId && $0.role == role }
    }

    /// stderr stays stderr; stdout follows the display kind of the line.
    static func kind(of line: RunTranscript.Line) -> TerminalLine.Kind {
        if line.stream == .stderr { return .stderr }
        switch line.kind {
        case .text: return .stdout
        case .tool: return .tool
        case .command: return .command
        case .error: return .error
        }
    }

    private static func count(of segment: RunTranscript.Segment) -> Int {
        let failed = segment.exitCode.map { $0 != 0 } ?? false
        return 1 + segment.lines.count + (failed ? 1 : 0)
    }

    /// "Rodada 2", "Rodada 1 · nova tentativa".
    static func header(of segment: RunTranscript.Segment) -> String {
        "Rodada \(segment.round)" + (segment.attempt > 1 ? " · nova tentativa" : "")
    }
}
