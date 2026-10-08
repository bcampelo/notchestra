import Foundation
import Testing
@testable import NotchestraCore

@Suite struct RecentProjectsTests {
    @Test func newestFirstWithoutDuplicatesAndCapped() {
        var recent = RecentProjects()
        for index in 0..<12 { recent.add("/p/\(index)", at: Date(timeIntervalSince1970: Double(index))) }
        recent.add("/p/5", at: Date(timeIntervalSince1970: 100))
        #expect(recent.entries.count == RecentProjects.limit)
        #expect(recent.entries.first?.path == "/p/5")
        #expect(recent.entries.filter { $0.path == "/p/5" }.count == 1)
        #expect(recent.entries.map(\.path).contains("/p/11"))
        #expect(!recent.entries.map(\.path).contains("/p/0"))
        #expect(recent.entries.first?.name == "5")
    }

    @Test func mergesFoldersOfPastRuns() {
        var recent = RecentProjects()
        recent.add("/p/a", at: Date(timeIntervalSince1970: 50))
        let run = RunRecord(
            runId: "r", workflow: "review-loop",
            config: ReviewLoopConfig(executor: "a", reviewer: "b", workingDirectory: "/p/b", task: "t"),
            startedAt: Date(timeIntervalSince1970: 60)
        )
        recent.merge(runs: [run, run])
        #expect(recent.entries.map(\.path) == ["/p/b", "/p/a"])
    }

    @Test func savesAndLoads() throws {
        let dir = try TempDir()
        let url = dir.file("sub/recent-projects.json")
        #expect(RecentProjects.load(from: url).entries.isEmpty)
        var recent = RecentProjects()
        recent.add(dir.url.path)
        recent.add("/does/not/exist")
        try recent.save(to: url)
        let loaded = RecentProjects.load(from: url)
        #expect(loaded.entries.map(\.path) == ["/does/not/exist", dir.url.path])
        #expect(loaded.existing().map(\.path) == [dir.url.path])
    }

    @Test func unreadableFileGivesAnEmptyList() throws {
        let dir = try TempDir()
        try "{broken".write(to: dir.file("r.json"), atomically: true, encoding: .utf8)
        #expect(RecentProjects.load(from: dir.file("r.json")).entries.isEmpty)
    }

    @Test func recordsAndSuggestsExistingFoldersWithPastRuns() throws {
        let dir = try TempDir()
        let a = dir.file("a"), b = dir.file("b")
        try FileManager.default.createDirectory(at: a, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: b, withIntermediateDirectories: true)
        let url = dir.file("recent-projects.json")
        try RecentProjects.record(a.path, at: Date(timeIntervalSince1970: 10), in: url)
        try RecentProjects.record("/does/not/exist", at: Date(timeIntervalSince1970: 20), in: url)
        let run = RunRecord(
            runId: "r", workflow: "review-loop",
            config: ReviewLoopConfig(executor: "a", reviewer: "b", workingDirectory: b.path, task: "t"),
            startedAt: Date(timeIntervalSince1970: 30)
        )
        #expect(RecentProjects.suggestions(runs: [run], from: url).map(\.path) == [b.path, a.path])
        #expect(RecentProjects.load(from: url).entries.map(\.path) == ["/does/not/exist", a.path])
    }
}
