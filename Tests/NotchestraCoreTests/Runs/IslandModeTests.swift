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

    @Test func idleIsHidden() {
        #expect(IslandMode.resolve(state: RunState(), isHovering: true, resultDismissed: false) == .hidden)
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
}
