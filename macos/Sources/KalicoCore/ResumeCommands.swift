import Foundation

public struct ResumeReport: Decodable, Equatable, Sendable {
    private enum CodingKeys: String, CodingKey {
        case version
        case resume = "cv"
        case problems
    }

    public let version: String
    public let resume: Resume
    public let problems: [String]

    public static func decode(_ data: Data) throws(EngineError) -> ResumeReport {
        try EngineJSON.decode(ResumeReport.self, from: data)
    }
}

public enum ResumeAnswer: Decodable, Equatable, Sendable {
    case saved(version: String)
    case changed
    case invalid(problems: [String])

    private enum Reason: String, Decodable {
        case changed
        case invalid
    }

    private enum CodingKeys: CodingKey {
        case saved
        case version
        case reason
        case problems
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        if try values.decode(Bool.self, forKey: .saved) {
            self = try .saved(version: values.decode(String.self, forKey: .version))
            return
        }
        self = switch try values.decode(Reason.self, forKey: .reason) {
        case .changed: .changed
        case .invalid: try .invalid(problems: values.decode([String].self, forKey: .problems))
        }
    }

    public static func decode(_ data: Data) throws(EngineError) -> ResumeAnswer {
        try EngineJSON.decode(ResumeAnswer.self, from: data)
    }
}

extension EngineClient {
    private struct Edit: Encodable {
        let version: String
        let cv: Resume
    }

    public func readResume() async throws(EngineError) -> ResumeReport {
        try await .decode(run(["cv", "show"], timeout: timeout))
    }

    public func saveResume(_ resume: Resume, over version: String) async throws(EngineError) -> ResumeAnswer {
        let edit = try EngineJSON.encode(Edit(version: version, cv: resume))
        return try await .decode(run(["cv", "save"], input: edit, timeout: timeout))
    }
}
