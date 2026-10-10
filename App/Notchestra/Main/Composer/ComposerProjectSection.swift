import AppKit
import NotchestraCore
import SwiftUI
import UniformTypeIdentifiers

/// Project card of the composer: chosen folder, branch, clean or dirty, recent projects and "Escolher pasta".
struct ComposerProjectSection: View {
    @Bindable var model: ComposerModel

    @State private var choosingFolder = false

    private static let recentLimit = 5

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Group {
                if model.composer.directory.isEmpty {
                    DetailPanel(title: "Projeto") { emptyState }
                } else {
                    chosenProject
                        .padding(.horizontal, 18)
                        .padding(.vertical, 16)
                        .themePanel(radius: Theme.Radius.panel, padding: nil, background: Theme.card)
                }
            }
            if !model.composer.directory.isEmpty { recentChips }
            Text(model.mode == .orchestra
                 ? "As tarefas rodam em worktrees a partir do último commit e são mescladas no branch notchestra/orq-…. A sua pasta e o main não mudam."
                 : "Cada rodada vira um commit num branch notchestra/… novo. A pasta precisa estar limpa.")
                .font(.system(size: 11.5))
                .foregroundStyle(Theme.textLabel)
                .fixedSize(horizontal: false, vertical: true)
        }
        .fileImporter(isPresented: $choosingFolder, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result { model.chooseProject(url.path) }
        }
    }

    /// "RECENTES" with one chip per other recent project.
    @ViewBuilder
    private var recentChips: some View {
        let others = model.recentProjects.filter { $0.path != model.composer.resolvedDirectory }.prefix(Self.recentLimit)
        if !others.isEmpty {
            HStack(spacing: 6) {
                SilkLabel("Recentes").padding(.trailing, 4)
                ForEach(Array(others)) { entry in
                    Button {
                        model.chooseProject(entry.path)
                    } label: {
                        Text(entry.name)
                            .font(.system(size: 12))
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(1)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .overlay(Capsule().strokeBorder(Theme.buttonBorder, lineWidth: 1))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .help(entry.path)
                    .checkAnchor("recent-chip:\(entry.name)")
                }
            }
        }
    }

    // MARK: Empty

    @ViewBuilder
    private var emptyState: some View {
        let recents = Array(model.recentProjects.prefix(Self.recentLimit))
        if recents.isEmpty {
            PanelEmptyText("Escolha a pasta de um repositório git.")
        } else {
            VStack(alignment: .leading, spacing: 8) {
                VStack(spacing: 0) {
                    ForEach(Array(recents.enumerated()), id: \.element.id) { index, entry in
                        if index > 0 { Divider().padding(.leading, 40) }
                        RecentProjectRow(entry: entry) { model.chooseProject(entry.path) }
                            .checkAnchor("recent:\(entry.name)")
                    }
                }
                .background(Theme.window, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
            }
        }
        Button("Escolher pasta…") { choosingFolder = true }
            .buttonStyle(.themeSecondary)
            .checkAnchor("choose-folder")
    }

    // MARK: Chosen

    private var switchMenu: some View {
        Menu {
            let recents = model.recentProjects.filter { $0.path != model.composer.resolvedDirectory }
            if !recents.isEmpty {
                Section("Recentes") {
                    ForEach(recents.prefix(8)) { entry in
                        Button(entry.name) { model.chooseProject(entry.path) }
                    }
                }
                Divider()
            }
            Button("Escolher pasta…") { choosingFolder = true }
        } label: {
            Text("Trocar")
                .font(.system(size: 12.5))
                .foregroundStyle(Theme.textPrimary)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control, style: .continuous).strokeBorder(Theme.buttonBorder, lineWidth: 1))
        .help("Trocar de projeto")
    }

    private var chosenProject: some View {
        let path = model.composer.resolvedDirectory
        let project = model.currentProject
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 14) {
                Image(systemName: "folder")
                    .font(.system(size: 16))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: 40, height: 40)
                    .background(Theme.control, in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(URL(fileURLWithPath: path).lastPathComponent)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.textPrimary)
                    Button {
                        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
                    } label: {
                        Text((path as NSString).abbreviatingWithTildeInPath)
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(Theme.textLabel)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    .buttonStyle(.plain)
                    .help("Mostrar no Finder")
                }
                Spacer(minLength: 8)
                ProjectStatusLine(project: project)
                Button {
                    model.checkProject()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Theme.textLabel)
                }
                .buttonStyle(.plain)
                .help("Verificar de novo")
                .accessibilityLabel("Verificar a pasta de novo")
                switchMenu
            }

            if let project, case .dirty(let files) = project.state, model.mode == .orchestra {
                NoticeBox(
                    systemImage: "exclamationmark.triangle.fill", color: StatusColor.warning,
                    text: files.count == 1
                        ? "1 alteração não commitada fica fora da orquestra, que parte do último commit."
                        : "\(files.count) alterações não commitadas ficam fora da orquestra, que parte do último commit."
                )
            } else if let project, let message = project.state.blockingMessage {
                ProjectBlockedBox(message: message, state: project.state)
            }
            if project?.isNotchestraRepository == true {
                NoticeBox(
                    systemImage: "exclamationmark.triangle.fill", color: StatusColor.warning,
                    text: "Esta é a pasta do próprio Notchestra. Os agentes vão alterar o código do app. Confira se é isso mesmo."
                )
            }
        }
    }
}

/// Branch and clean or dirty state of the chosen folder, as chips (`main`, `● limpa`).
private struct ProjectStatusLine: View {
    let project: ProjectReadiness?

    var body: some View {
        HStack(spacing: 6) {
            if let project {
                if let branch = project.branch {
                    chip { Text(branch).font(.system(size: 11, design: .monospaced)) }
                        .textSelection(.enabled)
                } else if project.state != .notARepository && project.state != .notFound {
                    chip { Text("HEAD solto").font(.system(size: 11, design: .monospaced)) }
                }
                stateChip(project.state)
            } else {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.mini)
                    Text("Verificando…").font(.system(size: 12)).foregroundStyle(Theme.textTertiary)
                }
            }
        }
        .fixedSize()
    }

    private func chip<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .foregroundStyle(Theme.textSecondary)
            .lineLimit(1)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .overlay(Capsule().strokeBorder(Theme.buttonBorder, lineWidth: 1))
    }

    private func stateChip(_ state: ProjectReadiness.State) -> some View {
        let (text, color): (String, Color) = switch state {
        case .clean: ("limpa", Theme.success)
        case .dirty(let files): (files.count == 1 ? "1 alteração" : "\(files.count) alterações", Theme.danger)
        case .noCommits: ("sem commits", Theme.danger)
        case .notARepository: ("não é git", Theme.danger)
        case .notFound: ("não encontrada", Theme.danger)
        }
        return chip {
            HStack(spacing: 6) {
                Circle().fill(color).frame(width: 6, height: 6)
                Text(text).font(.system(size: 12))
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Pasta: \(text)")
    }
}

/// Why the folder blocks the run, with the first pending files.
private struct ProjectBlockedBox: View {
    let message: String
    let state: ProjectReadiness.State

    private static let fileLimit = 6

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            NoticeBox(systemImage: "xmark.octagon.fill", color: StatusColor.failure, text: message)
            if case .dirty(let files) = state {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(files.prefix(Self.fileLimit), id: \.self) { file in
                        Text(file)
                            .font(.system(.callout, design: .monospaced))
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .textSelection(.enabled)
                    }
                    if files.count > Self.fileLimit {
                        Text("e mais \(files.count - Self.fileLimit)")
                            .font(.callout)
                            .foregroundStyle(Theme.textTertiary)
                    }
                }
                .padding(.leading, 28)
            }
        }
    }
}

/// Icon in a meaningful color next to a short explanation.
struct NoticeBox: View {
    let systemImage: String
    let color: Color
    let text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: systemImage)
                .foregroundStyle(color)
                .frame(width: 20)
                .accessibilityHidden(true)
            Text(text)
                .font(.system(size: 12.5))
                .lineSpacing(2)
                .foregroundStyle(Theme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(color.opacity(0.07), in: RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.tile, style: .continuous).strokeBorder(color.opacity(0.25), lineWidth: 1))
    }
}

/// One recent project in the empty state: folder name and path.
struct RecentProjectRow: View {
    let entry: RecentProjects.Entry
    let action: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: "folder")
                    .foregroundStyle(Theme.textTertiary)
                    .frame(width: 18)
                VStack(alignment: .leading, spacing: 1) {
                    Text(entry.name)
                    Text((entry.path as NSString).abbreviatingWithTildeInPath)
                        .font(.caption)
                        .foregroundStyle(Theme.textTertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer(minLength: 8)
                Text(entry.lastUsed, format: .relative(presentation: .named))
                    .font(.caption)
                    .foregroundStyle(Theme.textTertiary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
            .background(hovering ? Theme.textPrimary.opacity(0.05) : .clear)
            .themeAnimation(.resposta, value: hovering)
        }
        .buttonStyle(PressableStyle())
        .onHover { hovering = $0 }
        .help(entry.path)
    }
}
