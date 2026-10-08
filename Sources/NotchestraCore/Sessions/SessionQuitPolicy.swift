import Foundation

/// What quitting the app does with the open sessions: quit right away when nothing is running, or
/// ask first and list what would be ended.
public enum SessionQuitPolicy: Sendable, Equatable {
    case quit
    case ask(title: String, message: String)

    public static func decide(_ list: SessionList) -> SessionQuitPolicy {
        let alive = list.alive
        guard !alive.isEmpty else { return .quit }
        let title = alive.count == 1
            ? "Encerrar a sessão aberta?"
            : "Encerrar as \(alive.count) sessões abertas?"
        let names = alive.prefix(5).map { "\(list.displayName(of: $0)) em \($0.projectName)" }
        var message = names.joined(separator: "\n")
        if alive.count > 5 { message += "\ne mais \(alive.count - 5)" }
        message += "\n\nOs agentes são encerrados ao sair. O que não foi salvo por eles se perde."
        return .ask(title: title, message: message)
    }
}

extension TerminalSession {
    /// Banner over the terminal when the process is gone: what happened and whether it was an error.
    public var endBanner: (text: String, isError: Bool)? {
        switch status {
        case .exited(let exit):
            exit.isSuccess ? ("O agente terminou (código 0).", false) : ("\(exit.message).", true)
        case .stopped: ("Sessão encerrada.", false)
        case .failed(let reason): ("Não foi possível abrir o agente. \(reason)", true)
        case .starting, .running, .stopping: nil
        }
    }
}
