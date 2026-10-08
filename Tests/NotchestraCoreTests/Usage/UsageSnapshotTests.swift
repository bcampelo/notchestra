import Foundation
import Testing
@testable import NotchestraCore

@Suite struct UsageSnapshotTests {
    private let captured = Date(timeIntervalSince1970: 1_791_507_600)
    private let claude = AgentDefinition(id: "claude", name: "Claude", executable: "claude", arguments: ["{prompt}"], timeoutSeconds: 5)

    private func fixture(_ name: String) -> URL {
        URL(fileURLWithPath: TestSupport.fixture("usage/\(name)"))
    }

    @Test func readsClaudeWindowsFromTheSavedStatusLine() async throws {
        let reading = await ClaudeUsageSource(file: fixture("claude-statusline.json")).read(agent: claude, now: captured)
        let snapshot = try #require(reading.snapshot)
        #expect(snapshot.agentId == "claude")
        #expect(snapshot.source == .claudeStatusLine)
        #expect(snapshot.readAt == captured)
        #expect(snapshot.windows == [
            UsageWindow(id: "five_hour", span: .fiveHours, usedPercent: 85.4, resetsAt: Date(timeIntervalSince1970: 1_791_524_400)),
            UsageWindow(id: "seven_day", span: .week, usedPercent: 41.2, resetsAt: Date(timeIntervalSince1970: 1_791_856_800)),
        ])
    }

    @Test func claudeWithoutRateLimitsHasNoDataYet() async {
        let source = ClaudeUsageSource(file: fixture("claude-statusline-api-key.json"))
        #expect(await source.read(agent: claude, now: captured) == .unavailable(.noDataYet))
        let missing = ClaudeUsageSource(file: fixture("missing.json"))
        #expect(await missing.read(agent: claude, now: captured) == .unavailable(.noDataYet))
    }

    @Test func claudeNotEnabledWinsOverAnOldFile() async {
        let source = ClaudeUsageSource(file: fixture("claude-statusline.json"), isEnabled: { false })
        #expect(await source.read(agent: claude, now: captured) == .unavailable(.statusLineNotEnabled))
    }

    @Test func claudeBareStatusLineUsesTheFileDateAndSpendLimit() throws {
        let json = #"{"rate_limits":{"spend_limit":{"used_percentage":62.8,"resets_at":1740787200,"period":"monthly"}}}"#
        let snapshot = try #require(ClaudeUsageSource.parse(Data(json.utf8), agentId: "c", fileDate: captured))
        #expect(snapshot.readAt == captured)
        #expect(snapshot.windows.first?.span == .month)
        #expect(ClaudeUsageSource.parse(Data("not json".utf8), agentId: "c", fileDate: captured) == nil)
    }

    @Test func staleAfterThirtyMinutes() {
        let snapshot = UsageSnapshot(agentId: "a", windows: [], source: .claudeStatusLine, readAt: captured)
        #expect(!snapshot.isStale(now: captured.addingTimeInterval(30 * 60)))
        #expect(snapshot.isStale(now: captured.addingTimeInterval(30 * 60 + 1)))
    }

    @Test func windowThatResetCountsAsZero() {
        let window = UsageWindow(id: "w", span: .fiveHours, usedPercent: 120, resetsAt: captured)
        #expect(window.currentPercent(now: captured.addingTimeInterval(-1)) == 100)
        #expect(window.hasReset(now: captured))
        #expect(window.currentPercent(now: captured) == 0)
        #expect(UsageWindow(id: "w", span: .week, usedPercent: 10, resetsAt: nil).currentPercent(now: captured) == 10)
    }

    @Test func spanFromMinutes() {
        #expect(UsageWindow.Span.minutes(300) == .fiveHours)
        #expect(UsageWindow.Span.minutes(10_080) == .week)
        #expect(UsageWindow.Span.minutes(43_200) == .month)
        #expect(UsageWindow.Span.minutes(60) == .unknown)
    }

    @Test func mostUsedAndOverLimit() {
        let five = UsageWindow(id: "5", span: .fiveHours, usedPercent: 85, resetsAt: nil)
        let week = UsageWindow(id: "7", span: .week, usedPercent: 92, resetsAt: nil)
        let low = UsageWindow(id: "d", span: .day, usedPercent: 10, resetsAt: nil)
        let snapshot = UsageSnapshot(agentId: "a", windows: [five, low, week], source: .claudeStatusLine, readAt: captured)
        #expect(snapshot.mostUsed(now: captured) == week)
        #expect(snapshot.windowsOverLimit(now: captured) == [week, five])
    }

    @Test func alertsForExecutorAndReviewer() {
        let five = UsageWindow(id: "five_hour", span: .fiveHours, usedPercent: 85, resetsAt: captured.addingTimeInterval(3600))
        let snapshots = [
            "claude": UsageSnapshot(agentId: "claude", windows: [five], source: .claudeStatusLine, readAt: captured),
            "kiro": UsageSnapshot(agentId: "kiro", windows: [UsageWindow(id: "m", span: .month, usedPercent: 79.9, resetsAt: nil)], source: .kiroUsageCommand, readAt: captured),
            "gemini": UsageSnapshot(agentId: "gemini", windows: [UsageWindow(id: "w", span: .week, usedPercent: 99, resetsAt: nil)], source: .agyUsageCommand, readAt: captured.addingTimeInterval(-3600)),
        ]
        #expect(UsageAlert.alerts(executor: "kiro", reviewer: "claude", snapshots: snapshots, now: captured) == [
            UsageAlert(agentId: "claude", role: .reviewer, window: five, percent: 85, isStale: false),
        ])
        let both = UsageAlert.alerts(executor: "claude", reviewer: "claude", snapshots: snapshots, now: captured)
        #expect(both.map(\.role) == [.executor])
        #expect(UsageAlert.alerts(executor: "gemini", reviewer: nil, snapshots: snapshots, now: captured).first?.isStale == true)
        // After the reset the window no longer warns.
        #expect(UsageAlert.alerts(executor: "claude", reviewer: nil, snapshots: snapshots, now: captured.addingTimeInterval(3600)).isEmpty)
    }

    @Test func sourceKindByExecutable() {
        func agent(_ id: String, _ executable: String) -> AgentDefinition {
            AgentDefinition(id: id, name: id, executable: executable, arguments: ["{prompt}"], timeoutSeconds: 5)
        }
        #expect(UsageSources.kind(for: agent("x", "/opt/homebrew/bin/claude")) == .claudeStatusLine)
        #expect(UsageSources.kind(for: agent("gemini", "agy")) == .agyUsageCommand)
        #expect(UsageSources.kind(for: agent("kiro", "kiro-cli")) == .kiroUsageCommand)
        #expect(UsageSources.kind(for: agent("codex", "codex")) == .codexSessions)
        #expect(UsageSources.kind(for: agent("mine", "my-agent")) == nil)
    }
}
