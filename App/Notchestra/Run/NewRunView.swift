import NotchestraCore
import SwiftUI
import UniformTypeIdentifiers

/// Small window to start a review loop.
struct NewRunView: View {
    let viewModel: RunViewModel

    @Environment(\.dismissWindow) private var dismissWindow

    // Remembered between runs.
    @AppStorage("newRun.directory") private var directory = ""
    @AppStorage("newRun.executor") private var executor = ""
    @AppStorage("newRun.reviewer") private var reviewer = ""
    @AppStorage("newRun.maxRounds") private var maxRounds = ReviewLoopConfig.defaultMaxRounds

    @State private var task = ""
    @State private var criteria = ""
    @State private var choosingFolder = false
    @State private var submitted = false

    private var draft: ReviewLoopDraft {
        ReviewLoopDraft(
            workingDirectory: directory, task: task, criteriaText: criteria,
            executor: executor, reviewer: reviewer, maxRounds: maxRounds
        )
    }

    private var problems: [ReviewLoopDraft.Problem] { draft.problems(catalog: viewModel.catalog) }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section {
                    folderRow
                } footer: {
                    Text("Precisa ser um repositório git sem alterações pendentes. Cada rodada vira um commit na branch notchestra/<id>.")
                        .foregroundStyle(.secondary)
                }

                Section {
                    TextField("Tarefa", text: $task, prompt: Text("O que o executor deve fazer"), axis: .vertical)
                        .lineLimit(3...8)
                    TextField("Critérios", text: $criteria, prompt: Text("Um critério por linha"), axis: .vertical)
                        .lineLimit(2...8)
                }

                Section {
                    agentsSection
                    Stepper(value: $maxRounds, in: ReviewLoopDraft.maxRoundsRange) {
                        LabeledContent("Máximo de rodadas") {
                            Text("\(maxRounds)").monospacedDigit()
                        }
                    }
                }
            }
            .formStyle(.grouped)

            Divider()
            footer
                .padding(.horizontal, 20)
                .padding(.vertical, 14)
        }
        .frame(width: 480)
        .fixedSize(horizontal: false, vertical: true)
        .fileImporter(isPresented: $choosingFolder, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result { directory = url.path }
        }
        .onAppear {
            viewModel.reloadAgents()
            applyAgentDefaults()
        }
        .onChange(of: viewModel.state.phase) { _, phase in
            // Close once the run really started; start errors stay visible here.
            if submitted, phase == .running {
                submitted = false
                task = ""
                criteria = ""
                dismissWindow(id: NewRunView.windowID)
            }
        }
    }

    static let windowID = "new-run"

    // MARK: Rows

    private var folderRow: some View {
        LabeledContent("Pasta do projeto") {
            HStack(spacing: 8) {
                if directory.isEmpty {
                    Text("Nenhuma").foregroundStyle(.secondary)
                } else {
                    Text((directory as NSString).abbreviatingWithTildeInPath)
                        .lineLimit(1)
                        .truncationMode(.head)
                        .help(directory)
                }
                Button("Escolher…") { choosingFolder = true }
            }
        }
    }

    @ViewBuilder
    private var agentsSection: some View {
        if let catalog = viewModel.catalog {
            Picker("Executor", selection: $executor) {
                ForEach(catalog.agents) { Text($0.name).tag($0.id) }
            }
            Picker("Revisor", selection: $reviewer) {
                ForEach(catalog.agents) { Text($0.name).tag($0.id) }
            }
        } else {
            VStack(alignment: .leading, spacing: 6) {
                Label("Não foi possível ler agents.json", systemImage: "exclamationmark.triangle")
                if let error = viewModel.catalogError {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
                HStack {
                    Button("Mostrar no Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([AgentCatalog.defaultURL])
                    }
                    Button("Tentar de novo") {
                        viewModel.reloadAgents()
                        applyAgentDefaults()
                    }
                }
                .controlSize(.small)
            }
        }
    }

    private var footer: some View {
        HStack(alignment: .center, spacing: 12) {
            statusMessage
            Spacer(minLength: 0)
            Button("Cancelar") { dismissWindow(id: NewRunView.windowID) }
                .keyboardShortcut(.cancelAction)
            Button("Iniciar") { start() }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .disabled(!problems.isEmpty || viewModel.state.isActive)
        }
    }

    @ViewBuilder
    private var statusMessage: some View {
        if submitted, case .starting = viewModel.state.phase {
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("Preparando…").foregroundStyle(.secondary)
            }
        } else if submitted, case .failed(let message) = viewModel.state.phase {
            Label {
                Text(message).lineLimit(4).textSelection(.enabled)
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
            }
            .font(.callout)
        } else if viewModel.state.isActive {
            Text("Já existe uma execução em andamento.")
                .font(.callout)
                .foregroundStyle(.secondary)
        } else if let first = problems.first(where: { !$0.isEmptyField }) {
            Text(first.message)
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: Actions

    private func applyAgentDefaults() {
        guard let catalog = viewModel.catalog else { return }
        var draft = draft
        draft.applyDefaults(from: catalog)
        executor = draft.executor
        reviewer = draft.reviewer
    }

    private func start() {
        guard let config = draft.makeConfig(catalog: viewModel.catalog) else { return }
        submitted = true
        viewModel.start(config)
    }
}

extension ReviewLoopDraft.Problem {
    /// Empty fields only disable the button; the other problems are explained.
    var isEmptyField: Bool {
        switch self {
        case .missingDirectory, .missingTask, .missingExecutor, .missingReviewer: true
        default: false
        }
    }

    var message: String {
        switch self {
        case .missingDirectory: "Escolha a pasta do projeto."
        case .directoryNotFound: "A pasta escolhida não existe mais."
        case .missingTask: "Descreva a tarefa."
        case .missingExecutor: "Escolha o executor."
        case .missingReviewer: "Escolha o revisor."
        case .unknownAgent(let id): "O agente '\(id)' não está no agents.json."
        case .invalidMaxRounds: "O máximo de rodadas vai de 1 a 20."
        }
    }
}
