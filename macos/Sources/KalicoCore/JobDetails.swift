import Foundation

public enum Workplace: String, Decodable, Sendable {
    case unknown = ""
    case remote
    case hybrid
    case onsite
}

public struct JobDetails: Decodable, Equatable, Identifiable, Sendable {
    public struct Salary: Decodable, Equatable, Sendable {
        public enum Period: String, Decodable, Sendable {
            case unknown = ""
            case hour
            case month
            case year
        }

        public let text: String
        public let currency: String
        public let min: Double
        public let max: Double
        public let period: Period
    }

    public struct Skills: Decodable, Equatable, Sendable {
        public let matched: [String]
        public let missing: [String]
    }

    public let id: FoundJob.ID
    public let workplace: Workplace
    public let locations: [String]
    public let salary: Salary?
    public let description: String
    public let skills: Skills
    public let summary: String

    public static func decode(_ data: Data) throws(EngineError) -> JobDetails {
        try EngineJSON.decode(JobDetails.self, from: data)
    }
}

extension EngineClient {
    public func details(of job: FoundJob.ID) async throws(EngineError) -> JobDetails {
        try await .decode(run(["jobs", "show", String(job), "--json"], timeout: timeout))
    }
}
