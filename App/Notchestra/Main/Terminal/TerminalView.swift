import AppKit
import NotchestraCore
import SwiftUI

/// Left side of the run detail: the output of each agent in tabs ("kiro · executor", "claude · revisor"),
/// plus "Prompt" with the exact prompts they received. Follows the selected round, searches with ⌘F,
/// follows the end until the user scrolls up, and copies the whole tab.
struct TerminalView: View {
    /// Tab, search and scrolling: the main window's, or the one of a task's own terminal window.
    let controller: TerminalController
    let detail: RunDetail
    /// Round picked in the timeline; nil shows the whole run.
    var round: Int?
    let catalog: AgentCatalog?
    let store: RunStore

    @State private var prompts: [Int: String] = [:]
    @FocusState private var searchFocused: Bool
    /// The window's scheme, read before the content is forced dark: the terminal is `#0C0C0E` in dark
    /// mode and the warm graphite `#1C1B19` in light mode.
    @Environment(\.colorScheme) private var windowScheme

    private var transcript: RunTranscript { detail.transcript }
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
                    TerminalTextView(controller: controller, background: TerminalStyle.background(for: windowScheme))
                    if controller.followsOutput, !controller.follow.isFollowing { jumpButton }
                }
            }
        }
        .background(Color(nsColor: TerminalStyle.background(for: windowScheme)))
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
                channel = NSColor(hex: AgentChannel.of(agentId: agentId, in: catalog).hex)
            }
            controller.show(key: input.key, total: input.total, channel: channel) {
                TerminalContent.lines(of: tab, in: transcript, round: round, from: $0)
            }
        }
    }

    private func loadPrompts() async {
        guard let runId = detail.runId else { return }
        let store = store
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

    private func channel(of tab: TerminalTab) -> Color? {
        guard case .agent(let agentId, _) = tab else { return nil }
        return Theme.channel(agentId: agentId, catalog: catalog)
    }

    /// The agent printing now, for "AO VIVO" in its channel color.
    private var liveTab: TerminalTabInfo? {
        detail.state.isActive ? tabs.first { $0.isRunning && $0.tab != .prompt } : nil
    }

    private var tabBar: some View {
        HStack(spacing: 10) {
// The tabs keep their width; "AO VIVO" shrinks to its dot first, then the tabs scroll.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 2) {
                    ForEach(tabs) { info in
                        TerminalTabButton(info: info, isSelected: info.tab == tab, channel: channel(of: info.tab), scheme: windowScheme) {
                            controller.selectedTab = info.tab
                        }
                    }
                }
                .fixedSize()
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 2) {
                    ForEach(tabs) { info in
                        TerminalTabButton(info: info, isSelected: info.tab == tab, channel: channel(of: info.tab), scheme: windowScheme) {
                            controller.selectedTab = info.tab
                        }
                    }
                }
                }
            }
            .padding(.leading, 8)
            .layoutPriority(1)

            Spacer(minLength: 4)

            if let live = liveTab, let color = channel(of: live.tab) {
                // Just the dot when the tabs need the room.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) {
                        Circle().fill(color).frame(width: 5, height: 5)
                        Text("AO VIVO").font(.system(size: 11, weight: .medium)).fixedSize()
                    }
                    Circle().fill(color).frame(width: 5, height: 5)
                }
                .foregroundStyle(color)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Ao vivo: \(live.tab.title)")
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
        .frame(height: 42)
        .background(Color(nsColor: TerminalStyle.bar(for: windowScheme)))
        .overlay(alignment: .bottom) { Rectangle().fill(Color(nsColor: TerminalStyle.separator)).frame(height: 1) }
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(Color(nsColor: TerminalStyle.secondary))
            TextField("Buscar", text: Binding(get: { controller.search.query }, set: { controller.setQuery($0) }))
                .textFieldStyle(.plain)
                .focused($searchFocused)
                .onSubmit { controller.nextMatch() }
                .onExitCommand { controller.closeSearch() }
                .onAppear { searchFocused = true }
            Text(controller.search.status)
                .font(.callout.monospacedDigit())
                .foregroundStyle(Color(nsColor: TerminalStyle.secondary))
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
        .background(Color(nsColor: TerminalStyle.bar(for: windowScheme)))
        .overlay(alignment: .bottom) { Rectangle().fill(Color(nsColor: TerminalStyle.separator)).frame(height: 1) }
    }

    private var hiddenNotice: some View {
        Text("Mostrando as últimas \(controller.totalLines - controller.hiddenLines) de \(controller.totalLines) linhas. Copiar tudo inclui todas.")
            .font(.caption)
            .foregroundStyle(Color(nsColor: TerminalStyle.secondary))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background(Color(nsColor: TerminalStyle.bar(for: windowScheme)))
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
            .background(Capsule().fill(Color(hex: Theme.Hex.controlDark)))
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

/// One tab (`Janela.dc.html`): a silk-screened "CLAUDE · REV" with the agent's LED, lit while it
/// runs, red after it failed and unlit otherwise. The picked tab sits on a darker plate.
private struct TerminalTabButton: View {
    let info: TerminalTabInfo
    let isSelected: Bool
    /// Channel color of the agent; nil for "Prompt".
    let channel: Color?
    let scheme: ColorScheme
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let channel {
                    if info.hasFailure && !info.isRunning {
                        LED(color: Theme.danger, size: 6)
                    } else if info.isRunning {
                        LED(color: channel, size: 6)
                    } else {
                        Circle().fill(Color(nsColor: TerminalStyle.ledOff(for: scheme))).frame(width: 6, height: 6)
                            .accessibilityHidden(true)
                    }
                }
                SilkLabel(
                    info.tab.channelTitle,
                    color: isSelected ? Color(hex: scheme == .dark ? 0xECECEF : 0xF4F1EA) : Color(nsColor: TerminalStyle.label(for: scheme)),
                    size: 10
                )
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isSelected ? Color(nsColor: TerminalStyle.tab(for: scheme)) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(info.tab.title)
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
        .foregroundStyle(Color(hex: Theme.Hex.logTimestamp))
        .help(help)
        .accessibilityLabel(label)
    }
}
