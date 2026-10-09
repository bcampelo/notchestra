import Testing
@testable import NotchestraCore

@Suite struct IslandModeTests {
    private func state(_ events: [RunEvent], start: Bool = false) -> RunState {
        var state = RunState()
        if start { state.start() }
        for event in events { state.apply(event) }
        return state
    }

    private let running: [RunEvent] = [
        .runStarted(runId: "r", workflow: "review-loop"),
        .roundStarted(round: 1, maxRounds: 5),
        .agentStarted(agentId: "kiro", role: .executor),
    ]

    @Test func idleIsHiddenAndShowsLimitsAtTheNotch() {
        #expect(IslandMode.resolve(state: RunState(), isHovering: false, resultDismissed: false) == .hidden)
        #expect(IslandMode.resolve(state: RunState(), isHovering: false, resultDismissed: false, pointerAtNotch: true) == .limits)
        // Once open, the island's own hover keeps it open after the pointer leaves the notch.
        #expect(IslandMode.resolve(state: RunState(), isHovering: true, resultDismissed: false) == .limits)
    }

    @Test func limitsOnlyWhenNoRunIsOnScreen() {
        let s = state(running)
        #expect(IslandMode.resolve(state: s, isHovering: false, resultDismissed: false, pointerAtNotch: true) == .compact)
        let finished = state(running + [.runFinished(.approved)])
        #expect(IslandMode.resolve(state: finished, isHovering: false, resultDismissed: false, pointerAtNotch: true) == .result)
        #expect(IslandMode.resolve(state: finished, isHovering: false, resultDismissed: true, pointerAtNotch: true) == .limits)
        #expect(IslandMode.resolve(state: finished, isHovering: true, resultDismissed: true) == .limits)
    }

    @Test func runningIsCompactAndExpandsOnHover() {
        let s = state(running)
        #expect(IslandMode.resolve(state: s, isHovering: false, resultDismissed: false) == .compact)
        #expect(IslandMode.resolve(state: s, isHovering: true, resultDismissed: false) == .expanded)
    }

    @Test func startingBehavesLikeRunning() {
        let s = state([], start: true)
        #expect(IslandMode.resolve(state: s, isHovering: false, resultDismissed: false) == .compact)
        #expect(IslandMode.resolve(state: s, isHovering: true, resultDismissed: false) == .expanded)
    }

    @Test func finishedShowsResultUntilDismissed() {
        for outcome in RunOutcome.allCases {
            let s = state(running + [.runFinished(outcome)])
            #expect(IslandMode.resolve(state: s, isHovering: false, resultDismissed: false) == .result)
            #expect(IslandMode.resolve(state: s, isHovering: true, resultDismissed: false) == .result)
            #expect(IslandMode.resolve(state: s, isHovering: false, resultDismissed: true) == .hidden)
        }
    }

    @Test func startFailureStaysOutOfTheNotch() {
        var s = state([], start: true)
        s.fail("Working tree is not clean.")
        #expect(IslandMode.resolve(state: s, isHovering: false, resultDismissed: false) == .hidden)
    }

    @Test func midRunFailureShowsResult() {
        var s = state(running)
        s.fail("git commit failed")
        #expect(IslandMode.resolve(state: s, isHovering: false, resultDismissed: false) == .result)
        #expect(IslandMode.resolve(state: s, isHovering: false, resultDismissed: true) == .hidden)
    }

    @Test func aResultWithoutApprovalStaysUntilTheUserDecides() {
        #expect(!IslandMode.resultStays(run: state(running + [.runFinished(.approved)])))
        #expect(!IslandMode.resultStays(run: state(running + [.runFinished(.cancelled)])))
        #expect(!IslandMode.resultStays(run: state(running)))
        #expect(IslandMode.resultStays(run: state(running + [.runFinished(.maxRoundsReached)])))
        #expect(IslandMode.resultStays(run: state(running + [.runFinished(.reviewerFailed)])))
        var failed = state(running)
        failed.fail("git commit failed")
        #expect(IslandMode.resultStays(run: failed))
    }

    @Test func anOrchestraResultStaysWhenItFailedOrWasNotApproved() {
        func ended(_ outcome: OrchestraOutcome) -> OrchestraState {
            var state = OrchestraState()
            state.apply(.started(orchestraId: "o", request: "r", directory: "/p"))
            state.apply(.finished(outcome, detail: nil))
            return state
        }
        #expect(IslandMode.resultStays(orchestra: ended(.failed)))
        #expect(IslandMode.resultStays(orchestra: ended(.notApproved)))
        for outcome: OrchestraOutcome in [.approved, .completed, .partial, .cancelled, .planCancelled] {
            #expect(!IslandMode.resultStays(orchestra: ended(outcome)))
        }
    }
}
