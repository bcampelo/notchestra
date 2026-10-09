import AppKit
import NotchestraCore
import SwiftUI

/// "Nova sessão": which agent and which folder. Opens the agent's interactive mode in a terminal.
struct NewSessionView: View {
    @Bindable var model: SessionsModel
    let onOpen: (UUID) -> Void

    @State private var choosingFolder = false

    private static let recentLimit = 6

    var body: some View {
        FilledScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Nova sessão")
                        .font(.system(size: 26, weight: .bold))
                        .tracking(-0.02 * 26)
                        .foregroundStyle(Theme.textPrimary)
                    Text("Abre o agente no modo interativo, num terminal de verdade, na pasta escolhida.")
                        .font(.callout)
                        .foregroundStyle(Theme.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                agentSection
                folderSection
            }
            .padding(.horizontal, 32)
            .padding(.top, 28)
            .padding(.bottom, 24)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { footer }
        .navigationTitle("Nova sessão")
        .onAppear { model.prepare() }
        .fileImporter(isPresented: $choosingFolder, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result { model.draft.directory = url.path }
        }
    }

    // MARK: Agent

    private var agentSection: some View {
        DetailPanel(title: "Agente", systemImage: "person.2") {
            Button {
                model.refreshAvailability()
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(.borderless)
            .help("Procurar os agentes de novo")
            .accessibilityLabel("Procurar os agentes de novo")
        } content: {
            if let catalog = model.catalog {
                Picker("Agente", selection: $model.draft.agentId) {
                    ForEach(catalog.agents) { agent in
                        Text(model.availability[agent.id] == .notFound ? "\(agent.name) · não encontrado" : agent.name)
                            .tag(agent.id)
                    }
                }
                .labelsHidden()
                .fixedSize()
                AgentStatusLine(availability: model.availability[model.draft.agentId])
                if let agent = catalog.agents.first(where: { $0.id == model.draft.agentId }) {
                    LabeledContent("Comando") {
                        Text(NewSessionDraft.commandLine(of: agent))
                            .font(.system(.callout, design: .monospaced))
                            .textSelection(.enabled)
                    }
                    .font(.callout)
                    Text("Os argumentos vêm de interactiveArguments no agents.json. Sem esse campo, o executável abre sem argumentos.")
                        .font(.caption)
                        .foregroundStyle(Theme.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                NoticeBox(systemImage: "exclamationmark.triangle.fill", color: StatusColor.failure, text: "Não foi possível ler agents.json.")
            }
        }
    }

    // MARK: Folder

    private var folderSection: some View {
        DetailPanel(title: "Pasta", systemImage: "folder") {
            Button("Escolher pasta…") { choosingFolder = true }
                .buttonStyle(.theme(.secondary, size: .small))
        } content: {
            if !model.draft.directory.isEmpty {
                HStack(spacing: 12) {
                    Image(systemName: "folder.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(Theme.textTertiary)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(URL(fileURLWithPath: model.draft.resolvedDirectory).lastPathComponent)
                            .font(.title3.weight(.semibold))
                        Text((model.draft.resolvedDirectory as NSString).abbreviatingWithTildeInPath)
                            .font(.callout)
                            .foregroundStyle(Theme.textTertiary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
            }
            let recents = Array(model.recentProjects.filter { $0.path != model.draft.resolvedDirectory }.prefix(Self.recentLimit))
            if recents.isEmpty {
                if model.draft.directory.isEmpty { PanelEmptyText("Escolha a pasta do projeto.") }
            } else {
                Text("Recentes")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Theme.textTertiary)
                VStack(spacing: 0) {
                    ForEach(Array(recents.enumerated()), id: \.element.id) { index, entry in
                        if index > 0 { Divider().padding(.leading, 40) }
                        RecentProjectRow(entry: entry) { model.draft.directory = entry.path }
                    }
                }
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.window))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Theme.textPrimary.opacity(0.08), lineWidth: 0.5))
            }
        }
    }

    // MARK: Footer

    private var footer: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 12) {
                Group {
                    if let blocker = model.blockers.first {
                        Text(blocker.message)
                    } else {
                        Text("Tudo pronto.")
                    }
                }
                .font(.callout)
                .foregroundStyle(Theme.textTertiary)
                .frame(maxWidth: .infinity, alignment: .leading)
                Button {
                    if let id = model.open() { onOpen(id) }
                } label: {
                    HStack(spacing: 8) {
                        Text("Abrir sessão")
                        Text("⌘↩").fontWeight(.regular).opacity(0.8)
                    }
                    .padding(.horizontal, 18)
                }
                .buttonStyle(.themePrimary)
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(!model.canOpen)
                .help("Abrir a sessão (⌘↩)")
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 14)
        }
        .background(Theme.card)
    }
}
