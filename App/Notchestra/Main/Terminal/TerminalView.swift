import AppKit
import NotchestraCore
import SwiftUI

/// Left side of the run detail: the output of each agent in tabs ("kiro · executor", "claude · revisor"),
/// plus "Prompt" with the exact prompts they received. Follows the selected round, searches with ⌘F,
/// follows the end until the user scrolls up, and copies the whole tab.
struct TerminalView: View {
    @Bindable var model: MainWindowModel
    let detail: RunDetail

    @State private var prompts: [Int: String] = [:]
    @FocusState private var searchFocused: Bool

    private var controller: TerminalController { model.terminal }
    private var transcript: RunTranscript { detail.transcript }
    private var round: Int? { model.selectedRound }
    private var tabs: [TerminalTabInfo] { TerminalContent.tabs(in: transcript, round: round) }
    private var tab: TerminalTab? { TerminalContent.resolve(controller.selectedTab, in: transcript, round: round) }

    var body: some View {
        VStack(spacing: 0) {
            if tabs.isEmpty {
                emptyState
            } else {
                tabBar
                if controller.isSearching { searchBar }
                if controller.hiddenLines > 0 { hiddenNotice }
                ZStack(alignment: .bottomTrailing) {
                    TerminalTextView(controller: controller)
                    if controller.followsOutput, !controller.follow.isFollowing { jumpButton }
                }
            }
        }
        .background(Color(nsColor: TerminalStyle.background))
        .environment(\.colorScheme, .dark)
        .onChange(of: feedInput, initial: true) { pushContent() }
        .task(id: PromptRequest(runId: detail.runId, segments: transcript.segments.count)) { await loadPrompts() }
    }

    // MARK: Content

    private struct FeedInput: Equatable {
        let key: String
        let total: Int
    }

    private struct PromptRequest: Equatable {
        let runId: String?
        let segments: Int
    }

    private var feedInput: FeedInput {
        let scope = "\(detail.runId ?? "-")|\(round.map(String.init) ?? "all")|\(tab?.key ?? "none")"
        guard let tab else { return FeedInput(key: scope, total: 0) }
        if tab == .prompt {
            // Prompts load after the tab opens and are replaced, not appended: a new key resets the view.
            let lines = promptLines
            return FeedInput(key: "\(scope)|\(prompts.count)|\(lines.count)", total: lines.count)
        }
        return FeedInput(key: scope, total: TerminalContent.lineCount(of: tab, in: transcript, round: round))
    }

    private var promptLines: [TerminalLine] {
        TerminalContent.promptLines(in: transcript, round: round, prompts: prompts)
    }

    private func pushContent() {
        let input = feedInput
        guard let tab else { return }
        let transcript = transcript
        let round = round
        if tab == .prompt {
            let lines = promptLines
            controller.show(key: input.key, total: input.total, followsOutput: false) { Array(lines.dropFirst($0)) }
        } else {
            var channel: NSColor?
            if case .agent(let agentId, _) = tab {
                let executable = model.run.catalog?.agents.first { $0.id == agentId }?.executable
                channel = NSColor(Color(channel: AgentChannel.of(agentId: agentId, executable: executable)))
            }
            controller.show(key: input.key, total: input.total, channel: channel) {
                TerminalContent.lines(of: tab, in: transcript, round: round, from: $0)
            }
        }
    }

    private func loadPrompts() async {
        guard let runId = detail.runId else { return }
        let store = model.store
        let segments = transcript.segments
        let loaded = await Task.detached(priority: .userInitiated) {
            store.prompts(runId: runId, segments: segments)
        }.value
        if loaded != prompts { prompts = loaded }
    }

    private var allText: String {
        guard let tab else { return "" }
        if tab == .prompt { return TerminalContent.plainText(promptLines) }
        return TerminalContent.plainText(TerminalContent.lines(of: tab, in: transcript, round: round))
    }

    // MARK: Bars

    private var tabBar: some View {
        HStack(spacing: 10) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) {
                    ForEach(tabs) { info in
                        TerminalTabButton(info: info, isSelected: info.tab == tab) {
                            controller.selectedTab = info.tab
                        }
                    }
                }
                .padding(.horizontal, 8)
            }

            HStack(spacing: 0) {
                TerminalIconButton(
                    systemImage: "magnifyingglass", label: "Buscar", help: "Buscar na saída (⌘F)"
                ) {
                    controller.openSearch()
                    searchFocused = true
                }
                .keyboardShortcut("f", modifiers: .command)

                TerminalIconButton(
                    systemImage: controller.didCopy ? "checkmark" : "doc.on.doc",
                    label: controller.didCopy ? "Copiado" : "Copiar tudo",
                    help: "Copiar todo o conteúdo da aba"
                ) {
                    controller.copy(allText)
                }
            }
            .padding(.trailing, 8)
        }
        .frame(height: 38)
        .background(Color(nsColor: TerminalStyle.bar))
        .overlay(alignment: .bottom) { Rectangle().fill(Color(nsColor: TerminalStyle.separator)).frame(height: 1) }
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("Buscar", text: Binding(get: { controller.search.query }, set: { controller.setQuery($0) }))
                .textFieldStyle(.plain)
                .focused($searchFocused)
                .onSubmit { controller.nextMatch() }
                .onExitCommand { controller.closeSearch() }
                .onAppear { searchFocused = true }
            Text(controller.search.status)
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
                .accessibilityLabel(controller.search.status)
            TerminalIconButton(systemImage: "chevron.up", label: "Resultado anterior", help: "Anterior (⇧⌘G)") {
                controller.previousMatch()
            }
            .keyboardShortcut("g", modifiers: [.command, .shift])
            .disabled(controller.search.matches.isEmpty)
            TerminalIconButton(systemImage: "chevron.down", label: "Próximo resultado", help: "Próximo (⌘G)") {
                controller.nextMatch()
            }
            .keyboardShortcut("g", modifiers: .command)
            .disabled(controller.search.matches.isEmpty)
            Button("OK") { controller.closeSearch() }
                .buttonStyle(.borderless)
                .controlSize(.small)
                .help("Fechar a busca (Esc)")
        }
        .padding(.horizontal, 14)
        .frame(height: 36)
        .background(Color(nsColor: TerminalStyle.bar))
        .overlay(alignment: .bottom) { Rectangle().fill(Color(nsColor: TerminalStyle.separator)).frame(height: 1) }
    }

    private var hiddenNotice: some View {
        Text("Mostrando as últimas \(controller.totalLines - controller.hiddenLines) de \(controller.totalLines) linhas. Copiar tudo inclui todas.")
            .font(.caption)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background(Color(nsColor: TerminalStyle.bar))
    }

    private var jumpButton: some View {
        Button(action: controller.jumpToEnd) {
            HStack(spacing: 6) {
                Image(systemName: "arrow.down.to.line")
                Text(jumpTitle)
            }
            .font(.callout.weight(.medium))
            .foregroundStyle(Color.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Capsule().fill(Color(white: 0.26)))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.12), lineWidth: 0.5))
            .shadow(color: .black.opacity(0.35), radius: 8, y: 2)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .padding(16)
        .help("Voltar a acompanhar a saída")
    }

    private var jumpTitle: String {
        switch controller.follow.unseen {
        case 0: "Ir para o fim"
        case 1: "Ir para o fim · 1 linha nova"
        case let n: "Ir para o fim · \(n) linhas novas"
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "terminal")
                .font(.system(size: 28, weight: .light))
            Text(detail.state.isActive ? "Aguardando o primeiro agente" : "Nenhuma saída registrada")
                .font(.callout)
        }
        .foregroundStyle(Color.white.opacity(0.45))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// One tab: agent and role, with a dot while it runs (blue) or after it failed (red).
private struct TerminalTabButton: View {
    let info: TerminalTabInfo
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if info.tab == .prompt {
                    Image(systemName: "text.quote")
                        .font(.caption)
                } else if info.isRunning {
                    Circle().fill(Color.blue).frame(width: 6, height: 6)
                } else if info.hasFailure {
                    Circle().fill(Color.red).frame(width: 6, height: 6)
                }
                Text(info.tab.title)
                    .font(.callout.weight(isSelected ? .semibold : .regular))
                    .lineLimit(1)
            }
            .foregroundStyle(isSelected ? Color.white : Color.white.opacity(0.58))
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isSelected ? Color.white.opacity(0.12) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var accessibilityLabel: String {
        var label = info.tab.title
        if info.isRunning { label += ", rodando" } else if info.hasFailure { label += ", falhou" }
        return label
    }
}

/// Small icon button of the terminal bars.
private struct TerminalIconButton: View {
    let systemImage: String
    let label: String
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 13, weight: .medium))
                .frame(width: 28, height: 26)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(Color.white.opacity(0.7))
        .help(help)
        .accessibilityLabel(label)
    }
}
