import Foundation

public struct Activity: Decodable, Hashable, Sendable {
    public enum Event: Hashable, Sendable {
        case newJobs(count: Int, sources: [String])
        case submitted(Posting)
        case confirmed(Posting)
        case failed(Posting)
        case review(Posting)
        case replied(ReplyKind, Posting)
    }

    public struct Posting: Decodable, Hashable, Sendable {
        public let jobId: Int64
        public let company: String
        public let title: String
        public let detail: String?
    }

    private enum Kind: String, Decodable {
        case newJobs = "new_jobs"
        case submitted
        case confirmed
        case failed
        case review
        case reply
    }

    private enum CodingKeys: CodingKey {
        case at
        case kind
        case count
        case sources
        case detail
    }

    public let at: Date
    public let event: Event

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        at = try values.decode(Date.self, forKey: .at)
        event = switch try values.decode(Kind.self, forKey: .kind) {
        case .newJobs:
            try .newJobs(
                count: values.decode(Int.self, forKey: .count),
                sources: values.decode([String].self, forKey: .sources),
            )
        case .submitted: try .submitted(Posting(from: decoder))
        case .confirmed: try .confirmed(Posting(from: decoder))
        case .failed: try .failed(Posting(from: decoder))
        case .review: try .review(Posting(from: decoder))
        case .reply: try .replied(values.decode(ReplyKind.self, forKey: .detail), Posting(from: decoder))
        }
    }
}
