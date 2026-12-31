import Foundation

public enum EngineError: Error, Equatable, Sendable {
    case binaryMissing(path: String)
    case failed(exitCode: Int32, output: String)
    case timedOut(seconds: Double)
    case badJSON(String)
    case unknownSchema(Int)
    case launchFailed(String)
    case noResume
}

extension EngineError {
    public var explanation: String {
        switch self {
        case .binaryMissing, .badJSON, .unknownSchema: "O app está incompleto. Instale o Kalicat de novo."
        case let .failed(_, output): output.isEmpty ? "O Kalicat parou sem dizer o motivo." : output
        case .timedOut: "O Kalicat demorou demais para responder. Tente de novo."
        case let .launchFailed(reason): reason
        case .noResume: "Essa pasta não tem um currículo do Kalicat, o arquivo config/master_cv.yaml."
        }
    }

    public var kind: String {
        switch self {
        case .binaryMissing: "binary missing"
        case let .failed(code, _): "engine failed, exit \(code)"
        case .timedOut: "engine timed out"
        case .badJSON: "bad JSON"
        case let .unknownSchema(schema): "unknown schema \(schema)"
        case .launchFailed: "launch failed"
        case .noResume: "no resume"
        }
    }
}
