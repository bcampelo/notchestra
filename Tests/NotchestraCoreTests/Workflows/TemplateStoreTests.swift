import Foundation
import Testing
@testable import NotchestraCore

@Suite struct TemplateStoreTests {
    private func template(_ name: String, task: String = "Do it") -> RunTemplate {
        RunTemplate(name: name, task: task, criteria: ["Tests pass"], executor: "kiro", reviewer: "claude", maxRounds: 3)
    }

    @Test func missingFileHasNoTemplates() throws {
        let dir = try TempDir()
        #expect(try TemplateStore(url: dir.file("templates.json")).load().isEmpty)
    }

    @Test func savesSortedByNameAndReplacesBySameName() throws {
        let dir = try TempDir()
        let store = TemplateStore(url: dir.file("templates.json"))
        let first = try store.save(template("Zeta"))
        try store.save(template("alpha"))
        let replaced = try store.save(template(" zeta ", task: "Updated"))

        let loaded = try store.load()
        #expect(loaded.map(\.name) == ["alpha", "zeta"])
        #expect(replaced.id == first.id)
        #expect(loaded[1].task == "Updated")
        #expect(loaded[1].criteria == ["Tests pass"])
    }

    @Test func deletes() throws {
        let dir = try TempDir()
        let store = TemplateStore(url: dir.file("templates.json"))
        let saved = try store.save(template("A"))
        try store.save(template("B"))
        try store.delete(id: saved.id)
        #expect(try store.load().map(\.name) == ["B"])
    }

    @Test func emptyNameIsRejected() throws {
        let dir = try TempDir()
        #expect(throws: ConfigError.self) { try TemplateStore(url: dir.file("t.json")).save(template("  ")) }
    }

    @Test func brokenFileIsAClearError() throws {
        let dir = try TempDir()
        try "[1,".write(to: dir.file("t.json"), atomically: true, encoding: .utf8)
        #expect(throws: ConfigError.self) { try TemplateStore(url: dir.file("t.json")).load() }
    }
}
