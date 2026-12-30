import Foundation

public struct SetupCheck: Decodable, Equatable, Sendable {
    public enum Subject: String, CaseIterable, Decodable, Sendable {
        case engine
        case profileRules = "profile_rules"
        case masterCV = "master_cv"
        case qaMemory = "qa_memory"
        case data
        case database
        case boards
        case visa
        case esco
        case typst
        case pdftotext
        case pandoc
        case browser
        case model
        case reranker
        case mailbox
    }

    public enum State: String, Decodable, Sendable {
        case ok
        case problem
        case info
    }

    private enum CodingKeys: String, CodingKey {
        case subject = "id"
        case state
        case detail
    }

    public let subject: Subject
    public let state: State
    public let detail: String

    public static func decode(_ data: Data) throws(EngineError) -> [SetupCheck] {
        struct Report: Decodable {
            let checks: [SetupCheck]
        }
        return try EngineJSON.decode(Report.self, from: data).checks
    }
}
