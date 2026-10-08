import NotchestraCore
import SwiftUI

extension RunComposer.Blocker {
    func message(agentName: (String) -> String) -> String {
        switch self {
        case .runInProgress: "Já existe uma execução em andamento. Espere terminar ou cancele."
        case .draft(let problem): problem.message
        case .checkingProject: "Verificando a pasta do projeto…"
        case .project(let state): state.blockingMessage ?? ""
        case .agentNotFound(let id): "\(agentName(id)) não foi encontrado no PATH. Instale a CLI ou ajuste o agents.json."
        }
    }
}

extension ProjectReadiness.State {
    /// Why this state blocks the run; nil when it does not.
    var blockingMessage: String? {
        switch self {
        case .clean: nil
        case .notFound: "A pasta escolhida não existe mais."
        case .notARepository: "A pasta não é um repositório git. Rode git init e faça um primeiro commit."
        case .noCommits: "O repositório ainda não tem commits. Faça um primeiro commit para o revisor ter uma base."
        case .dirty(let files):
            "A pasta tem \(files.count == 1 ? "1 alteração pendente" : "\(files.count) alterações pendentes"). Faça commit ou stash antes de iniciar."
        }
    }
}

extension ReviewLoopDraft.Problem {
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
