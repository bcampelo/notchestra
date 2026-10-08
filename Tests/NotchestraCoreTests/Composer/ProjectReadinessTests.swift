import Foundation
import Testing
@testable import NotchestraCore

@Suite struct ProjectReadinessTests {
    private func status(repo: Bool = true, commits: Bool = true, dirty: [String] = [], branch: String? = "main") -> GitInspector.Status {
        GitInspector.Status(isRepository: repo, root: "/p", branch: branch, hasCommits: commits, dirtyFiles: dirty)
    }

    @Test func stateFollowsTheReviewLoopPreconditions() {
        func state(_ exists: Bool, _ status: GitInspector.Status) -> ProjectReadiness.State {
            ProjectReadiness(path: "/p", exists: exists, status: status, isNotchestraRepository: false).state
        }
        #expect(state(false, status()) == .notFound)
        #expect(state(true, .notARepository) == .notARepository)
        #expect(state(true, status(commits: false)) == .noCommits)
        #expect(state(true, status(dirty: ["a"])) == .dirty(files: ["a"]))
        #expect(state(true, status()) == .clean)
        #expect(!ProjectReadiness(path: "/p", state: .clean).blocksStart)
        #expect(ProjectReadiness(path: "/p", state: .noCommits).blocksStart)
    }

    @Test func checksACleanRepository() async throws {
        let f = try ReviewLoopFixture()
        let readiness = await ProjectReadiness.check(f.repo.url.path, runner: TestSupport.runner())
        #expect(readiness.state == .clean)
        #expect(readiness.branch == "main")
        #expect(readiness.name == f.repo.url.lastPathComponent)
        #expect(!readiness.isNotchestraRepository)
    }

    @Test func checksADirtyRepository() async throws {
        let f = try ReviewLoopFixture()
        try f.shell("echo x > new.txt")
        let readiness = await ProjectReadiness.check(f.repo.url.path, runner: TestSupport.runner())
        #expect(readiness.state == .dirty(files: ["new.txt"]))
    }

    @Test func missingFolder() async throws {
        let dir = try TempDir()
        let readiness = await ProjectReadiness.check(dir.file("gone").path, runner: TestSupport.runner())
        #expect(readiness.state == .notFound)
    }

    @Test func subfolderOfTheNotchestraRepositoryIsDetected() async throws {
        let f = try ReviewLoopFixture()
        try f.shell(#"mkdir -p Sources/NotchestraCore sub && printf 'let package = Package(name: "Notchestra")' > Package.swift"#
            + " && git add -A && git commit -q -m pkg")
        let readiness = await ProjectReadiness.check(f.repo.file("sub").path, runner: TestSupport.runner())
        #expect(readiness.isNotchestraRepository)
    }
}

@Suite struct AgentAvailabilityTests {
    @Test func findsInstalledAgentsInTheSearchPath() {
        let catalog = AgentCatalog(agents: [
            AgentDefinition(id: "sh", name: "sh", executable: "sh", arguments: ["{prompt}"], timeoutSeconds: 1),
            AgentDefinition(id: "gone", name: "gone", executable: "notchestra-missing-cli", arguments: ["{prompt}"], timeoutSeconds: 1),
        ])
        let result = AgentAvailability.check(catalog, searchPath: "/usr/bin:/bin")
        #expect(result["sh"]?.isInstalled == true)
        #expect(result["gone"] == .notFound)
    }
}
