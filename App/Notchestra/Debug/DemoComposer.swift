#if DEBUG
import Foundation
import NotchestraCore

/// Debug only: composer state for the snapshots. Projects and agents are fake (they do not exist on
/// this Mac), templates are written to the demo's temporary folder.
@MainActor
enum DemoComposer {
    static let catalog = AgentCatalog(agents: [
        AgentDefinition(id: "kiro", name: "Kiro", executable: "kiro-cli", arguments: ["{prompt}"], timeoutSeconds: 1800, interactiveArguments: ["chat"]),
        AgentDefinition(id: "claude", name: "Claude Code", executable: "claude", arguments: ["-p", "{prompt}"], timeoutSeconds: 900),
        AgentDefinition(id: "codex", name: "ChatGPT (Codex)", executable: "codex", arguments: ["exec", "{prompt}"], timeoutSeconds: 900),
    ])

    static let availability: [String: AgentAvailability] = [
        "kiro": .installed(path: "/Users/breno/.local/bin/kiro-cli"),
        "claude": .installed(path: "/opt/homebrew/bin/claude"),
        "codex": .notFound,
    ]

    static let notchestra = "\(DemoFixtures.home)/Notchestra"

    nonisolated static func readiness(_ path: String) -> ProjectReadiness {
        let name = URL(fileURLWithPath: path).lastPathComponent
        switch name {
        case "site-pessoal":
            return ProjectReadiness(path: path, state: .dirty(files: [
                "src/components/Header.astro", "src/scripts/theme.ts", "src/styles/tokens.css", "notes.md",
            ]), branch: "feature/dark-mode")
        case "Notchestra":
            return ProjectReadiness(path: path, state: .clean, branch: "main", isNotchestraRepository: true)
        case "rascunhos":
            return ProjectReadiness(path: path, state: .notARepository)
        default:
            return ProjectReadiness(path: path, state: .clean, branch: "main")
        }
    }

    static let fizzTemplate = RunTemplate(
        name: "Validação de formulário",
        task: """
        Add input validation to the signup form and show inline errors under each field.

        Keep the rules in src/signup/validate.ts so they can be tested without the DOM. \
        Do not change the API client or the styles outside src/signup.
        """,
        criteria: ["Empty e-mail shows an error", "Password needs 8 characters", "Tests cover both cases"],
        executor: "kiro", reviewer: "claude", maxRounds: 3
    )

    /// Points the composer of `model` at the fake projects, agents and templates.
    static func configure(_ model: MainWindowModel, root: URL, now: Date = Date()) {
        model.run.setCatalog(catalog)
        let composer = model.composer
        composer.reloadsAgents = false
        composer.projectProvider = { readiness($0) }
        let availability = availability
        composer.availabilityProvider = { _ in availability }
        composer.checkLogProvider = { AgentCheckLog() }
        let home = DemoFixtures.home
        let recents: [RecentProjects.Entry] = [
            .init(path: "\(home)/notchestra-teste", lastUsed: now.addingTimeInterval(-2 * 3600)),
            .init(path: "\(home)/site-pessoal", lastUsed: now.addingTimeInterval(-3 * 86400)),
            .init(path: "\(home)/api-pagamentos", lastUsed: now.addingTimeInterval(-5 * 86400)),
            .init(path: notchestra, lastUsed: now.addingTimeInterval(-9 * 86400)),
        ]
        composer.recentsProvider = { _ in recents }
        composer.recordRecent = { _ in }
        let store = TemplateStore(url: root.appendingPathComponent("templates.json"))
        if (try? store.load())?.isEmpty ?? true {
            _ = try? store.save(fizzTemplate)
            _ = try? store.save(RunTemplate(
                name: "Corrigir bug com testes", task: "Fix the bug described below and add a regression test.",
                criteria: ["A test fails before the fix and passes after", "Existing tests pass"],
                executor: "kiro", reviewer: "claude", maxRounds: 5
            ))
        }
        composer.templateStore = store
    }
}
#endif
