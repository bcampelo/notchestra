import Foundation

/// How the process of a session ended.
public enum SessionExit: Sendable, Equatable {
    case exited(code: Int32)
    case signaled(signal: Int32)
    /// The terminal lost the process without a status (I/O error).
    case unknown

    /// Decodes the raw `waitpid` status, which is what the terminal reports.
    public init(waitStatus: Int32?) {
        guard let status = waitStatus else {
            self = .unknown
            return
        }
        let low = status & 0x7f
        if low == 0 {
            self = .exited(code: (status >> 8) & 0xff)
        } else if low != 0x7f {
            self = .signaled(signal: low)
        } else {
            self = .unknown // Stopped, not ended; not reported for a finished child.
        }
    }

    public var isSuccess: Bool { self == .exited(code: 0) }

    /// "Saiu com código 1", "Encerrado pelo sinal 15 (SIGTERM)".
    public var message: String {
        switch self {
        case .exited(let code): "Saiu com código \(code)"
        case .signaled(let signal):
            if let name = Self.signalNames[signal] { "Encerrado pelo sinal \(signal) (\(name))" } else { "Encerrado pelo sinal \(signal)" }
        case .unknown: "O processo terminou sem código de saída"
        }
    }

    static let signalNames: [Int32: String] = [
        SIGHUP: "SIGHUP", SIGINT: "SIGINT", SIGQUIT: "SIGQUIT", SIGABRT: "SIGABRT", SIGKILL: "SIGKILL",
        SIGSEGV: "SIGSEGV", SIGPIPE: "SIGPIPE", SIGTERM: "SIGTERM", SIGBUS: "SIGBUS",
    ]
}
