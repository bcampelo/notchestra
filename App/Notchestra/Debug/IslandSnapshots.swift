#if DEBUG
import AppKit
import NotchestraCore
import SwiftUI

/// Debug only: `--snapshot <dir>` renders the island views to PNG files and quits.
/// Lets an agent check the layout without screen recording permission.
@MainActor
enum IslandSnapshots {
    static func render(to directory: URL) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let names = ["kiro": "Kiro", "claude": "Claude Code"]

        func model(_ events: [RunEvent], detail: String? = nil) -> RunViewModel {
            let vm = RunViewModel()
            vm.setAgentNames(names)
            vm.begin()
            for event in events { vm.apply(event) }
            vm.setDetail(detail)
            return vm
        }

        let rejected = Verdict(approved: false, summary: "Faltou tratar o caso de lista vazia e escrever os testes de borda pedidos.", issues: [])
        let running: [RunEvent] = [
            .runStarted(runId: "demo", workflow: "review-loop"),
            .roundStarted(round: 1, maxRounds: 5),
            .agentStarted(agentId: "kiro", role: .executor),
            .agentFinished(agentId: "kiro", exitCode: 0, duration: .seconds(1)),
            .agentStarted(agentId: "claude", role: .reviewer),
            .verdict(round: 1, rejected),
            .agentFinished(agentId: "claude", exitCode: 0, duration: .seconds(1)),
            .roundStarted(round: 2, maxRounds: 5),
            .agentStarted(agentId: "kiro", role: .executor),
            .agentOutput(agentId: "kiro", line: "Editing Sources/NotchestraCore/Workflows/ReviewLoop.swift to handle the empty list case and adding tests"),
        ]

        let cases: [(String, RunViewModel, IslandMode)] = [
            ("expanded", model(running), .expanded),
            ("compact", model(running), .compact),
            ("result-approved", model(running + [
                .verdict(round: 2, Verdict(approved: true, summary: "Todos os critérios atendidos.", issues: [])),
                .runFinished(.approved),
            ]), .result),
            ("result-rejected", model(running + [.runFinished(.maxRoundsReached)]), .result),
            ("result-failed", model(running + [.runFinished(.reviewerFailed)],
                detail: "Reviewer 'claude' exited with code 1 in round 2: Failed to authenticate. API Error: 401"), .result),
            ("result-cancelled", model(running + [.runFinished(.cancelled)]), .result),
        ]

        for (name, vm, mode) in cases {
            for (suffix, hasNotch, scheme) in [("notch", true, ColorScheme.light), ("floating-light", false, .light), ("floating-dark", false, .dark)] {
                let presentation = IslandPresentation()
                presentation.mode = mode
                presentation.hasNotch = hasNotch
                let view = IslandExpandedView(viewModel: vm, presentation: presentation)
                    .padding(15)
                    .background(hasNotch ? AnyShapeStyle(Color.black) : AnyShapeStyle(scheme == .dark ? Color(white: 0.17) : Color(white: 0.93)))
                    .foregroundStyle(hasNotch ? AnyShapeStyle(Color.white) : AnyShapeStyle(.primary))
                    .environment(\.colorScheme, scheme)
                let renderer = ImageRenderer(content: view)
                renderer.scale = 2
                guard let image = renderer.nsImage, let tiff = image.tiffRepresentation,
                      let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
                else { continue }
                try? png.write(to: directory.appendingPathComponent("\(name)-\(suffix).png"))
            }
        }
    }
}
#endif
