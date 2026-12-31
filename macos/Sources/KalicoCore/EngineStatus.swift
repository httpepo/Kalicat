import Foundation

public struct EngineStatus: Decodable, Equatable, Sendable {
    public let generatedAt: Date
    public let timezone: String
    public let agents: [Agent]
    public let cycle: Cycle?
    public let pausedSince: Date?
    public let nextApplicationAt: Date?
    public let quota: Quota
    public let day: Day
    public let counts: [StatusCount]
    public let queue: [Job]
    public let review: [Job]
    public let failed: [FailedJob]
    public let applications: [Application]
    public let sources: [SourceRun]
    public let breakers: [Breaker]
    public let boards: [String: Int]
    public let visaSponsors: Int
    public let missingSkills: [MissingSkill]
    public let activity: [Activity]
    public let replies: [Reply]

    public var isPaused: Bool {
        pausedSince != nil
    }

    public static func decode(_ data: Data) throws(EngineError) -> EngineStatus {
        try EngineJSON.decode(EngineStatus.self, from: data)
    }
}

extension EngineStatus {
    public struct Agent: Decodable, Equatable, Sendable {
        public enum Name: String, Decodable, Sendable {
            case collect
            case apply
        }

        public enum State: String, Decodable, Sendable {
            case off
            case running
            case restarting
            case failed
        }

        public let name: Name
        public let state: State
        public let home: String?
        public let otherProgram: String?
        public let error: String?
    }

    public struct Cycle: Decodable, Equatable, Sendable {
        public let startedAt: Date
        public let finishedAt: Date?
        public let nextAt: Date?
        public let error: String?
    }

    public struct Quota: Decodable, Equatable, Sendable {
        public let day: String
        public let submitted: Int
        public let maxPerDay: Int
    }

    public struct Day: Decodable, Equatable, Sendable {
        public struct Application: Decodable, Equatable, Hashable, Sendable {
            public let at: Date
            public let company: String
            public let title: String
        }

        public struct Search: Decodable, Equatable, Hashable, Sendable {
            public let at: Date
            public let newJobs: Int
        }

        public let startsAt: Date
        public let applications: [Application]
        public let searches: [Search]
    }

    public struct StatusCount: Decodable, Equatable, Sendable {
        public let status: String
        public let count: Int
    }

    public struct Job: Decodable, Equatable, Identifiable, Sendable {
        public let id: Int64
        public let status: String
        public let company: String
        public let title: String
        public let score: Double
        public let region: String
        public let link: String
        public let postedAt: Date
        public let reason: String
    }

    public struct FailedJob: Decodable, Equatable, Identifiable, Sendable {
        private enum CodingKeys: CodingKey {
            case requeues
            case afterSubmit
            case screenshot
        }

        public let job: Job
        public let requeues: Int
        public let afterSubmit: Bool
        public let screenshot: String?

        public var id: Int64 {
            job.id
        }

        public init(from decoder: any Decoder) throws {
            job = try Job(from: decoder)
            let values = try decoder.container(keyedBy: CodingKeys.self)
            requeues = try values.decode(Int.self, forKey: .requeues)
            afterSubmit = try values.decode(Bool.self, forKey: .afterSubmit)
            screenshot = try values.decodeIfPresent(String.self, forKey: .screenshot)
        }
    }

    public struct Application: Decodable, Equatable, Identifiable, Sendable {
        public let id: Int64
        public let jobId: Int64
        public let company: String
        public let title: String
        public let startedAt: Date
        public let channel: String
        public let status: String
        public let detail: String
        public let resumePath: String?
    }

    public struct SourceRun: Decodable, Equatable, Sendable {
        public let source: String
        public let startedAt: Date
        public let fetched: Int
        public let inserted: Int
        public let error: String
    }

    public struct Breaker: Decodable, Equatable, Sendable {
        public let adapter: String
        public let consecutiveFailures: Int
        public let pausedAt: Date?
        public let retryAt: Date?
        public let lastError: String
    }

    public struct MissingSkill: Decodable, Equatable, Sendable {
        public let name: String
        public let jobs: Int
    }

    public struct Reply: Decodable, Equatable, Sendable {
        public let applicationId: Board.Card.ID
        public let company: String
        public let title: String
        public let kind: ReplyKind
        public let receivedAt: Date
    }
}
