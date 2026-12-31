import Foundation

public struct SearchRules: Codable, Equatable, Sendable {
    public struct Place: Codable, Equatable, Identifiable, Sendable {
        public enum Kind: String, Codable, Sendable {
            case remote
            case onsite
        }

        public let id: String
        public let kind: Kind
        public let name: String
        public var isOn: Bool
    }

    public struct Salary: Codable, Equatable, Identifiable, Sendable {
        public let currency: String
        public var amount: Int

        public var id: String {
            currency
        }
    }

    public var terms: [String]
    public var places: [Place]
    public var monthlySalary: [Salary]

    public static func decode(_ data: Data) throws(EngineError) -> SearchRules {
        try EngineJSON.decode(SearchRules.self, from: data)
    }
}

extension EngineClient {
    public func searchRules() async throws(EngineError) -> SearchRules {
        try await .decode(run(["rules", "show", "--json"], timeout: timeout))
    }

    public func save(_ rules: SearchRules) async throws(EngineError) -> SearchRules {
        try await .decode(run(["rules", "set", "--json"], input: EngineJSON.encode(rules), timeout: timeout))
    }
}
