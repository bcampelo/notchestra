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
        DetailPanel(title: "Projeto", systemImage: "folder") {
            if !model.composer.directory.isEmpty { switchMenu }
        } content: {
            if model.composer.directory.isEmpty {
                emptyState
            } else {
                chosenProject
            }
            Text(model.mode == .orchestra
                 ? "As tarefas rodam em worktrees a partir do último commit e são mescladas no branch notchestra/orq-…. A sua pasta e o main não mudam."
                 : "Cada rodada vira um commit num branch notchestra/… novo. A pasta precisa estar limpa.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .fileImporter(isPresented: $choosingFolder, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result { model.chooseProject(url.path) }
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
                Text("Recentes")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                VStack(spacing: 0) {
                    ForEach(Array(recents.enumerated()), id: \.element.id) { index, entry in
                        if index > 0 { Divider().padding(.leading, 40) }
                        RecentProjectRow(entry: entry) { model.chooseProject(entry.path) }
                            .checkAnchor("recent:\(entry.name)")
                    }
                }
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color(nsColor: .controlBackgroundColor))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
                )
            }
        }
        Button("Escolher pasta…") { choosingFolder = true }
            .checkAnchor("choose-folder")
    }

    // MARK: Chosen

    private var switchMenu: some View {
        Menu("Trocar") {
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
        }
        .menuStyle(.button)
        .controlSize(.small)
        .fixedSize()
    }

    private var chosenProject: some View {
        let path = model.composer.resolvedDirectory
        let project = model.currentProject
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: "folder.fill")
                    .font(.system(size: 26))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(URL(fileURLWithPath: path).lastPathComponent)
                        .font(.title3.weight(.semibold))
                    Button {
                        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
                    } label: {
                        Text((path as NSString).abbreviatingWithTildeInPath)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    .buttonStyle(.link)
                    .font(.callout)
                    .help("Mostrar no Finder")
                }
                Spacer(minLength: 8)
                Button {
                    model.checkProject()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.borderless)
                .help("Verificar de novo")
                .accessibilityLabel("Verificar a pasta de novo")
            }

            ProjectStatusLine(project: project)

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

/// Branch and clean or dirty state of the chosen folder.
private struct ProjectStatusLine: View {
    let project: ProjectReadiness?

    var body: some View {
        HStack(spacing: 16) {
            if let project {
                if let branch = project.branch {
                    Label(branch, systemImage: "arrow.triangle.branch")
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                } else if project.state != .notARepository && project.state != .notFound {
                    Label("Sem branch (HEAD solto)", systemImage: "arrow.triangle.branch")
                        .foregroundStyle(.secondary)
                }
                stateLabel(project.state)
            } else {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("Verificando…").foregroundStyle(.secondary)
                }
            }
        }
        .font(.callout)
        .labelStyle(.titleAndIcon)
    }

    @ViewBuilder
    private func stateLabel(_ state: ProjectReadiness.State) -> some View {
        switch state {
        case .clean:
            Label("Limpa", systemImage: "checkmark.circle.fill")
                .foregroundStyle(StatusColor.success)
        case .dirty(let files):
            Label(files.count == 1 ? "1 alteração pendente" : "\(files.count) alterações pendentes", systemImage: "xmark.circle.fill")
                .foregroundStyle(StatusColor.failure)
        case .noCommits:
            Label("Sem commits", systemImage: "xmark.circle.fill")
                .foregroundStyle(StatusColor.failure)
        case .notARepository:
            Label("Não é um repositório git", systemImage: "xmark.circle.fill")
                .foregroundStyle(StatusColor.failure)
        case .notFound:
            Label("Pasta não encontrada", systemImage: "xmark.circle.fill")
                .foregroundStyle(StatusColor.failure)
        }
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
                            .foregroundStyle(.secondary)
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
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(color.opacity(0.1))
        )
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
                    .foregroundStyle(.secondary)
                    .frame(width: 18)
                VStack(alignment: .leading, spacing: 1) {
                    Text(entry.name)
                    Text((entry.path as NSString).abbreviatingWithTildeInPath)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer(minLength: 8)
                Text(entry.lastUsed, format: .relative(presentation: .named))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
            .background(hovering ? Color.primary.opacity(0.05) : .clear)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(entry.path)
    }
}
