import Foundation
import Testing
@testable import NotchestraCore

@Suite struct SetupFilesTests {
    static func setup() throws -> AgentSetup {
        let templates = try AgentCatalog.load(from: TestSupport.repoRoot.appendingPathComponent("examples/agents.json"))
        let detections = [
            AgentSetupTests.found("kiro", models: AgentSetupTests.kiroModels),
            AgentSetupTests.found("claude"),
        ]
        return AgentSetup.build(detections: detections, selected: ["kiro", "claude"], templates: templates)
    }

    static let now = Date(timeIntervalSince1970: 1_791_631_336) // 2026-10-10 11:22:16 UTC

    @Test func writesTheThreeFilesThatTheAppReadsBack() throws {
        let dir = try TempDir()
        let files = SetupFiles(directory: dir.url)
        let setup = try Self.setup()

        let plan = files.plan(setup, now: Self.now)
        #expect(plan.entries.map(\.name) == ["agents.json", "routing.json", "models.json"])
        #expect(plan.entries.allSatisfy { !$0.exists && $0.changes })
        #expect(plan.backupDirectory == nil)

        try files.write(setup, now: Self.now)
        #expect(try AgentCatalog.load(from: dir.file("agents.json")) == setup.catalog)
        #expect(try RoutingPolicy.load(from: dir.file("routing.json")) == setup.routing)
        let models = try ModelProfiles.load(from: dir.file("models.json"))
        for (id, profile) in setup.models.profiles { #expect(models.profiles[id] == profile) }
        #expect(!FileManager.default.fileExists(atPath: dir.file("backups").path))

        // Written again with nothing changed: the plan says so.
        #expect(files.plan(setup, now: Self.now).entries.allSatisfy { $0.exists && !$0.changes })
    }

    @Test func copiesWhatExistedBeforeReplacingIt() throws {
        let dir = try TempDir()
        let old = Data(#"{"agents": [{"id": "mine"}]}"#.utf8)
        try old.write(to: dir.file("agents.json"))
        let files = SetupFiles(directory: dir.url)
        let setup = try Self.setup()

        let plan = files.plan(setup, now: Self.now)
        let backup = try #require(plan.backupDirectory)
        #expect(backup.path.hasPrefix(dir.file("backups").path + "/setup-"))
        #expect(plan.entries.map(\.exists) == [true, false, false])

        let written = try files.write(setup, now: Self.now)
        #expect(written.backupDirectory == backup)
        #expect(try Data(contentsOf: backup.appendingPathComponent("agents.json")) == old)
        #expect(!FileManager.default.fileExists(atPath: backup.appendingPathComponent("routing.json").path))
        #expect(try AgentCatalog.load(from: dir.file("agents.json")) == setup.catalog)

        // A second write in the same second gets its own folder; the first copy stays.
        let again = try files.write(setup, now: Self.now)
        #expect(again.backupDirectory != backup)
        #expect(try Data(contentsOf: backup.appendingPathComponent("agents.json")) == old)
    }

    @Test func nothingToWriteLeavesTheFolderAlone() throws {
        let dir = try TempDir()
        let empty = AgentSetup.build(detections: [], selected: [], templates: AgentCatalog(agents: []))
        #expect(throws: SetupFiles.WriteError.nothingToWrite) { try SetupFiles(directory: dir.url).write(empty) }
        #expect(try FileManager.default.contentsOfDirectory(atPath: dir.url.path).isEmpty)
    }
}

@Suite struct DemoProjectTests {
    private func git(_ args: [String], in dir: URL) async throws -> String {
        try await Git(runner: TestSupport.runner(), directory: dir).run(args)
    }

    @Test func createsACommittedPythonProjectWithPassingTests() async throws {
        let dir = try TempDir()
        let demo = dir.url.appendingPathComponent("Notchestra-demo")
        #expect(try await DemoProject.create(at: demo, runner: TestSupport.runner()) == .created)
        for file in ["README.md", "tasks.py", "test_tasks.py", ".gitignore", DemoProject.markerFile] {
            #expect(FileManager.default.fileExists(atPath: demo.appendingPathComponent(file).path), "\(file)")
        }
        #expect(try await git(["status", "--porcelain"], in: demo).isEmpty)
        #expect(try await git(["rev-list", "--count", "HEAD"], in: demo) == "1")
        #expect(try await git(["branch", "--show-current"], in: demo) == "main")
        // Ready for an orchestra: a git repository with commits and a clean tree.
        let status = await GitInspector(directory: demo, runner: TestSupport.runner()).status()
        #expect(status.isRepository && status.hasCommits && status.dirtyFiles.isEmpty)

        // The tests of the demo pass with the standard library only.
        let python = AgentDefinition(
            id: "python", name: "python", executable: "python3", arguments: ["-B", "-m", "unittest", "-q"], timeoutSeconds: 60
        )
        let result = try await TestSupport.runner().run(python, prompt: "", workingDirectory: demo)
        #expect(result.exitCode == 0, "\(result.stderr)")
        #expect(result.stderr.contains("Ran 4 tests"))
    }

    @Test func reusesTheDemoAndRefusesAnyOtherFolder() async throws {
        let dir = try TempDir()
        let demo = dir.url.appendingPathComponent("Notchestra-demo")
        _ = try await DemoProject.create(at: demo, runner: TestSupport.runner())
        try "changed\n".write(to: demo.appendingPathComponent("tasks.py"), atomically: true, encoding: .utf8)
        #expect(try await DemoProject.create(at: demo, runner: TestSupport.runner()) == .alreadyThere)
        // Reusing does not touch what the user did there.
        #expect(try String(contentsOf: demo.appendingPathComponent("tasks.py"), encoding: .utf8) == "changed\n")

        let other = dir.url.appendingPathComponent("other")
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        try "mine\n".write(to: other.appendingPathComponent("notes.txt"), atomically: true, encoding: .utf8)
        await #expect(throws: DemoProject.CreateError.folderInUse(path: other.path)) {
            try await DemoProject.create(at: other, runner: TestSupport.runner())
        }
        #expect(try FileManager.default.contentsOfDirectory(atPath: other.path) == ["notes.txt"])

        // An empty folder is fine.
        let empty = dir.url.appendingPathComponent("empty")
        try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
        #expect(try await DemoProject.create(at: empty, runner: TestSupport.runner()) == .created)
    }

    @Test func theRequestIsReadyToPlan() {
        #expect(!DemoProject.request.isEmpty)
        #expect(!DemoProject.request.contains("\n"))
        #expect(DemoProject.defaultURL.lastPathComponent == "Notchestra-demo")
    }
}

@Suite struct FirstRunSetupTests {
    @Test func offersOnAFreshMacUntilFinished() throws {
        #expect(FirstRunSetup.shouldOffer(agentsFileExists: false, settings: AppSettings()))
        // Users from before the assistant are not bothered.
        #expect(!FirstRunSetup.shouldOffer(agentsFileExists: true, settings: AppSettings()))
        // Closed without finishing: the example agents.json exists now, but it opens again.
        #expect(FirstRunSetup.shouldOffer(agentsFileExists: true, settings: AppSettings(agentSetup: .pending)))
        #expect(!FirstRunSetup.shouldOffer(agentsFileExists: false, settings: AppSettings(agentSetup: .done)))
    }

    @Test func recordKeepsTheOtherSettings() throws {
        let dir = try TempDir()
        let url = dir.file("settings.json")
        try AppSettings(openWindowShortcutEnabled: false).save(to: url)
        try FirstRunSetup.record(.pending, settingsURL: url)
        #expect(AppSettings.load(from: url).agentSetup == .pending)
        try FirstRunSetup.record(.done, settingsURL: url)
        let saved = AppSettings.load(from: url)
        #expect(saved.agentSetup == .done)
        #expect(saved.openWindowShortcutEnabled == false)
        // Older files without the key read as nil.
        try Data(#"{"openWindowShortcutEnabled": true}"#.utf8).write(to: url)
        #expect(AppSettings.load(from: url).agentSetup == nil)
    }
}
