import Foundation
import Testing
@testable import NotchestraCore

@Suite struct GitHubRemoteTests {
    @Test func readsTheUsualRemoteShapes() {
        let expected = GitHubRemote(owner: "acme", repository: "demo")
        for url in [
            "https://github.com/acme/demo.git", "https://github.com/acme/demo", "https://github.com/acme/demo/",
            "http://user:token@github.com/acme/demo.git", "git@github.com:acme/demo.git", "ssh://git@github.com/acme/demo.git",
            "ssh://git@github.com:22/acme/demo", "git://github.com/acme/demo.git", "  https://GitHub.com/acme/demo.git\n",
        ] {
            #expect(GitHubRemote.parse(url) == expected, "\(url)")
        }
        #expect(expected.slug == "acme/demo")
    }

    @Test func refusesOtherHostsAndPaths() {
        for url in [
            "https://gitlab.com/acme/demo.git", "git@bitbucket.org:acme/demo.git", "/Users/me/repo.git", "",
            "https://github.com/acme", "https://github.com/acme/demo/tree/main", "https://notgithub.com/acme/demo",
        ] {
            #expect(GitHubRemote.parse(url) == nil, "\(url)")
        }
    }

    @Test func pullRequestNumberFromTheURL() {
        #expect(PullRequestInfo(url: "https://github.com/acme/demo/pull/42", branch: "b", base: "main").number == 42)
        #expect(PullRequestInfo(url: "https://github.com/acme/demo", branch: "b", base: "main").number == nil)
    }
}

@Suite struct PullRequestBodyTests {
    @Test func hasTheRequestPlanTasksVerdictsTestsAndCost() {
        let state = OrchestraSummaryTests.finished()
        let summary = OrchestraSummary.make(state: state, catalog: OrchestraSummaryTests.catalog, profiles: .standard)
        let body = PullRequestBody.make(state: state, summary: summary, catalog: OrchestraSummaryTests.catalog)
        #expect(body.hasPrefix("## Pedido\n\nAdd a dark mode\nwith a toggle\n"))
        #expect(body.contains("## Plano\n\nTwo parts."))
        #expect(body.contains("| T1 · Theme | Claude · Sonnet | Claude · Haiku | 2 | ✅ Theme works. |"))
        // Pipes in a title do not break the table.
        #expect(body.contains("| T2 · Toggle \\| button | Kiro · Sonnet | Claude · Haiku | 1 | ✅ Toggle works. |"))
        #expect(body.contains("❌ Reprovada: No toggle label\n- [medium] Label (`b.swift`)"))
        #expect(body.contains("✅ Aprovada (depois da onda 1): Done."))
        #expect(body.contains("## Testes\n\n✅ `swift test` passou em 42 s. Test run with 12 tests passed"))
        #expect(body.contains("- Estimado: ≈ US$ "))
        #expect(body.contains("- Real: US$ 0,7") && body.contains(" + 1 não medida"))
        #expect(body.contains("- Só com Opus: ≈ US$ "))
        #expect(body.contains("- Tempo: 12 min · 2 de 2 tarefas mescladas · 3 problemas pegos pelos revisores"))
        #expect(body.hasSuffix("Feito com o Notchestra · orquestra `o9` · branch `notchestra/orq-o9`\n"))
    }

    @Test func titleIsTheFirstLineCut() {
        #expect(PullRequestBody.title(request: "Add a dark mode\nwith a toggle") == "Add a dark mode")
        let long = String(repeating: "a", count: 100)
        let title = PullRequestBody.title(request: long)
        #expect(title.count == 70 && title.hasSuffix("…"))
        #expect(PullRequestBody.title(request: "  \n") == "Notchestra")
    }

    @Test func testLines() {
        #expect(PullRequestBody.tests(nil) == "Não rodaram.")
        #expect(PullRequestBody.tests(TestGateResult(status: .noTests)) == "Sem testes detectados no projeto.")
        #expect(PullRequestBody.tests(TestGateResult(
            status: .failed, command: TestCommand(arguments: ["pytest"]), exitCode: 1, durationSeconds: 3, outputTail: ["1 failed"]
        )) == "❌ `pytest` falhou (código 1) em 3 s. 1 failed")
        #expect(PullRequestBody.duration(3_900) == "1 h 05 min")
    }
}

/// Opening the pull request with a fake gh and a local bare repository as the push URL: nothing
/// leaves the machine.
@Suite(.serialized) struct PullRequestPublisherTests {
    let f: OrchestraFixture
    let bare: TempDir
    let ghLog: URL
    let ghBody: URL

    init() throws {
        f = try OrchestraFixture()
        bare = try TempDir()
        ghLog = f.base.scratch.file("gh.log")
        ghBody = f.base.scratch.file("gh-body.md")
        _ = try f.shell("git init -q --bare '\(bare.url.path)'")
        // Reads as GitHub, pushes to the local bare repository.
        _ = try f.shell("git remote add origin https://github.com/acme/demo.git && git remote set-url --push origin '\(bare.url.path)'")
    }

    /// A gh wrapper with the fake's settings baked in (tests run in parallel; no global env).
    func gh(_ env: [String: String] = [:]) throws -> String {
        let all = ["FAKE_GH_LOG": ghLog.path, "FAKE_GH_BODY": ghBody.path].merging(env) { $1 }
        let exports = all.map { "export \($0.key)='\($0.value)'" }.sorted().joined(separator: "\n")
        let url = f.base.scratch.file("gh-\(UUID().uuidString.prefix(6))")
        try Data("#!/bin/bash\n\(exports)\nexec '\(TestSupport.fixture("fake-gh.sh"))' \"$@\"\n".utf8).write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        return url.path
    }

    var ghCalls: [String] {
        ((try? String(contentsOf: ghLog, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
    }

    @Test func checkSaysWhatIsMissing() async throws {
        let runner = TestSupport.runner()
        let repo = f.repo.url
        #expect(await PullRequestPublisher(runner: runner, gh: "gh-not-installed-xyz").check(repository: repo) == .ghMissing)
        let loggedOut = await PullRequestPublisher(runner: runner, gh: try gh(["FAKE_GH_AUTH_EXIT": "1"])).check(repository: repo)
        #expect(loggedOut == .notLoggedIn("You are not logged into any GitHub hosts. To log in, run: gh auth login"))
        #expect(await PullRequestPublisher(runner: runner, gh: try gh()).check(repository: repo)
            == .ready(remoteName: "origin", remote: GitHubRemote(owner: "acme", repository: "demo")))

        _ = try f.shell("git remote set-url origin https://gitlab.com/acme/demo.git")
        let other = await PullRequestPublisher(runner: runner, gh: try gh()).check(repository: repo)
        #expect(other == .noGitHubRemote(remotes: ["origin https://gitlab.com/acme/demo.git"]))
        _ = try f.shell("git remote remove origin")
        #expect(await PullRequestPublisher(runner: runner, gh: try gh()).check(repository: repo) == .noGitHubRemote(remotes: []))
        let plain = try TempDir()
        #expect(await PullRequestPublisher(runner: runner, gh: try gh()).check(repository: plain.url) == .notARepository)
        // Checking never pushes.
        #expect(try f.shell("git --git-dir='\(bare.url.path)' branch --list").isEmpty)
    }

    @Test func opensThePullRequestOfAFinishedOrchestra() async throws {
        let events = try await f.run(f.orchestra(f.catalog()))
        #expect(events.last?.finishedOutcome == .completed)
        // Nothing was pushed by the orchestra itself.
        #expect(try f.shell("git --git-dir='\(bare.url.path)' branch --list").isEmpty)

        let publisher = PullRequestPublisher(runner: TestSupport.runner(), gh: try gh())
        let catalog = f.catalog()
        let info = try await publisher.open(orchestraId: "o1", store: f.orchestras, catalog: catalog, profiles: .none)
        #expect(info.url == "https://github.com/acme/demo/pull/7")
        #expect(info.number == 7)
        #expect(info.branch == "notchestra/orq-o1")
        #expect(info.base == "main")
        #expect(!info.existed)
        // The integration branch is in the "remote", with the merges.
        #expect(try f.shell("git --git-dir='\(bare.url.path)' rev-parse notchestra/orq-o1") == (try f.shell("git rev-parse notchestra/orq-o1")))
        let create = try #require(ghCalls.first { $0.hasPrefix("pr create") })
        #expect(create.hasPrefix("pr create --repo acme/demo --base main --head notchestra/orq-o1 --title Make three files --body-file "))
        let body = try String(contentsOf: ghBody, encoding: .utf8)
        #expect(body.hasPrefix("## Pedido\n\nMake three files\n"))
        #expect(body.contains("| T1 · "))
        #expect(body.contains("## Testes\n\nSem testes detectados no projeto."))
        #expect(try f.orchestras.record(id: "o1").pullRequest?.url == info.url)
        // The checkout did not move.
        #expect(try f.shell("git branch --show-current") == "main")
    }

    @Test func reusesAnOpenPullRequestAndReportsFailures() async throws {
        _ = try await f.run(f.orchestra(f.catalog()))
        let existing = PullRequestPublisher(runner: TestSupport.runner(), gh: try gh(["FAKE_GH_EXISTING": "https://github.com/acme/demo/pull/3"]))
        let info = try await existing.open(orchestraId: "o1", store: f.orchestras, catalog: f.catalog(), profiles: .none)
        #expect(info.existed && info.number == 3)
        #expect(!ghCalls.contains { $0.hasPrefix("pr create") })

        let failing = PullRequestPublisher(runner: TestSupport.runner(), gh: try gh(["FAKE_GH_CREATE_EXIT": "1"]))
        await #expect(throws: PullRequestPublisher.PublishError.failed(
            command: "gh pr create", message: "pull request create failed: GraphQL: No commits between main and the branch"
        )) {
            _ = try await failing.open(orchestraId: "o1", store: f.orchestras, catalog: f.catalog(), profiles: .none)
        }
        let missing = PullRequestPublisher(runner: TestSupport.runner(), gh: "gh-not-installed-xyz")
        await #expect(throws: PullRequestPublisher.PublishError.notReady(.ghMissing)) {
            _ = try await missing.open(orchestraId: "o1", store: f.orchestras, catalog: f.catalog(), profiles: .none)
        }
    }

    @Test func refusesAnOrchestraThatHasNotFinished() async throws {
        var record = OrchestraRecord(orchestraId: "open", config: OrchestraConfig(request: "x", workingDirectory: f.repo.url.path), startedAt: Date())
        record.integrationBranch = "notchestra/orq-open"
        try f.orchestras.save(record)
        try f.orchestras.append(.started(orchestraId: "open", request: "x", directory: f.repo.url.path), id: "open")
        let publisher = PullRequestPublisher(runner: TestSupport.runner(), gh: try gh())
        await #expect(throws: PullRequestPublisher.PublishError.notFinished) {
            _ = try await publisher.open(orchestraId: "open", store: f.orchestras, catalog: f.catalog(), profiles: .none)
        }
        #expect(ghCalls.isEmpty)
    }
}
