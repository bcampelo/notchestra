import Foundation
import Testing
@testable import NotchestraCore

@Suite struct AgentEnvironmentSuggestionTests {
    private func agent(environment: [String: String]?) -> AgentDefinition {
        AgentDefinition(id: "a", name: "A", executable: "a", arguments: ["{prompt}"], timeoutSeconds: 10, environment: environment)
    }

    @Test func suggestsBytecodeWhenMissing() {
        #expect(AgentEnvironmentSuggestion.missing(in: nil).map(\.key) == ["PYTHONDONTWRITEBYTECODE"])
        #expect(AgentEnvironmentSuggestion.missing(in: ["OTHER": "x"]).map(\.key) == ["PYTHONDONTWRITEBYTECODE"])
    }

    @Test func anyValueSetByTheUserCounts() {
        #expect(AgentEnvironmentSuggestion.missing(in: ["PYTHONDONTWRITEBYTECODE": "0"]).isEmpty)
    }

    @Test func applyingAppendsToTheDraftOnly() {
        let original = agent(environment: ["OTHER": "x"])
        let draft = AgentEnvironmentSuggestion.applying(to: AgentDraft(original))
        #expect(draft.environmentText == "OTHER=x\nPYTHONDONTWRITEBYTECODE=1")
        #expect(draft.isModified(from: original))
        #expect(draft.makeDefinition()?.environment == ["OTHER": "x", "PYTHONDONTWRITEBYTECODE": "1"])
        // Already there: unchanged.
        #expect(AgentEnvironmentSuggestion.applying(to: draft) == draft)
    }

    @Test func applyingToAnEmptyEnvironment() {
        let draft = AgentEnvironmentSuggestion.applying(to: AgentDraft(agent(environment: nil)))
        #expect(draft.environmentText == "PYTHONDONTWRITEBYTECODE=1")
    }
}
