import Foundation

public struct Board: Decodable, Equatable, Sendable {
    public enum Column: String, CaseIterable, Decodable, Identifiable, Sendable {
        case sent
        case confirmed
        case interview
        case offer
        case closed

        public var id: Self {
            self
        }
    }

    public struct Card: Decodable, Equatable, Identifiable, Sendable {
        public let id: Int64
        public let company: String
        public let title: String
        public let location: String?
        public let link: String?
        public let channel: String
        public internal(set) var column: Column
        public internal(set) var expired: Bool
        public internal(set) var note: String?
        public let appliedAt: Date
        public let confirmedAt: Date?
        public let resumePath: String?
        public let addedByHand: Bool
        public let reply: Reply?
    }

    public struct Reply: Decodable, Equatable, Sendable {
        public let kind: ReplyKind
        public let subject: String
        public let sender: String
        public let receivedAt: Date
    }

    public let cooldownDays: Int
    public internal(set) var applications: [Card]

    public static func decode(_ data: Data) throws(EngineError) -> Board {
        try EngineJSON.decode(Board.self, from: data)
    }
}

extension [Board.Card] {
    public func firstMoved(since before: Self) -> Board.Card? {
        let columns = Dictionary(before.map { ($0.id, $0.column) }) { column, _ in column }
        return first { columns[$0.id, default: $0.column] != $0.column }
    }
}
