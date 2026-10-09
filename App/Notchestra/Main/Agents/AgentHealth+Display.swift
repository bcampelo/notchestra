import NotchestraCore
import SwiftUI

extension AgentHealth {
    var symbol: String {
        switch self {
        case .checking: "circle.dotted"
        case .notFound: "xmark.circle.fill"
        case .installed: "checkmark.circle"
        case .testing: "circle.dotted.circle.fill"
        case .responded: "checkmark.circle.fill"
        case .failed: "exclamationmark.circle.fill"
        }
    }

    var color: Color {
        switch self {
        case .checking: StatusColor.neutral
        case .notFound, .failed: StatusColor.failure
        case .installed, .responded: StatusColor.success
        case .testing: StatusColor.running
        }
    }

    var title: String {
        switch self {
        case .checking: "Procurando…"
        case .notFound: "Não encontrado"
        case .installed: "Instalado"
        case .testing: "Testando…"
        case .responded: "Respondeu"
        case .failed: "Falhou no teste"
        }
    }
}

extension AgentCheck.Result {
    /// One line for the test panel.
    var title: String {
        switch self {
        case .responded(_, let seconds):
            "Respondeu em \(Formatters.seconds(seconds))"
        case .failed(let code, _):
            looksLikeLoginProblem ? "A sessão parece ter expirado" : "Saiu com código \(code)"
        case .emptyAnswer:
            "Respondeu sem texto"
        case .timedOut(let seconds):
            "Sem resposta em \(seconds) s"
        case .notFound(let executable):
            "\(executable) não foi encontrado no PATH"
        case .couldNotStart:
            "Não foi possível iniciar"
        }
    }

    /// What the agent said, or the reason it failed.
    var detail: String? {
        switch self {
        case .responded(let reply, _): reply.isEmpty ? "A resposta veio vazia." : reply
        case .failed(_, let message): message
        case .emptyAnswer(let message): message ?? "O agente terminou sem escrever nada na saída."
        case .timedOut: "O agente não terminou a tempo. Pode estar esperando uma confirmação ou um login."
        case .notFound: "Instale a CLI ou informe o caminho completo no campo Executável."
        case .couldNotStart(let reason): reason
        }
    }

    /// How to fix it, when there is an obvious next step.
    func hint(executable: String) -> String? {
        if looksLikeLoginProblem {
            return "Rode \(executable) no Terminal e entre de novo. Depois teste outra vez."
        }
        if looksLikePermissionProblem {
            return "O modo sem interface recusou uma ferramenta. Libere a ferramenta nos ajustes da CLI ou adicione o argumento que aprova as permissões (no agy, --dangerously-skip-permissions)."
        }
        return nil
    }
}

extension AgentDraft.Problem {
    var message: String {
        switch self {
        case .emptyName: "Dê um nome ao agente."
        case .emptyExecutable: "Informe o executável."
        case .missingPromptPlaceholder: "Um dos argumentos precisa ter {prompt}, que é trocado pela tarefa."
        case .invalidTimeout: "Use um número inteiro de segundos, maior que zero."
        case .invalidEnvironmentLine(let line): "Linha \(line): use NOME=valor."
        case .invalidEnvironmentKey(let key): "\(key.isEmpty ? "Nome vazio" : "“\(key)”") não é um nome de variável válido."
        case .duplicatedEnvironmentKey(let key): "\(key) aparece mais de uma vez."
        case .emptyTextPath: "Informe onde está o texto da resposta no JSON (por exemplo result)."
        case .invalidPath: "Use chaves separadas por ponto, sem espaços (por exemplo data.0.text)."
        case .invalidColor: "Use uma cor em hexadecimal, como #8B7CF6, ou deixe vazio para a cor padrão."
        }
    }
}

extension Formatters {
    /// "4,2 s", "1 min 12 s".
    static func seconds(_ value: Double) -> String {
        if value < 60 {
            return value.formatted(.number.precision(.fractionLength(1)).locale(locale)) + " s"
        }
        let total = Int(value.rounded())
        return "\(total / 60) min \(total % 60) s"
    }
}
