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
        public var largeCompaniesOnly: Bool?
        public var needsVisa: Bool?
    }

    public struct Salary: Codable, Equatable, Identifiable, Sendable {
        public let currency: String
        public var amount: Int
        public var onsite: Int?
        public var isRequired = true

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

extension SearchRules {
    public enum Gap: Equatable, Sendable {
        case terms
        case places
    }

    public var gap: Gap? {
        if terms.isEmpty {
            .terms
        } else {
            places.contains(where: \.isOn) ? nil : .places
        }
    }

    public func gap(adding typed: String) -> Gap? {
        var rules = self
        rules.add(typed)
        return rules.gap
    }

    func keepingPay(_ id: Salary.ID?, of other: SearchRules?) -> SearchRules {
        guard let row = monthlySalary.firstIndex(where: { $0.id == id }),
              let pay = other?.monthlySalary.first(where: { $0.id == id })
        else { return self }
        var rules = self
        rules.monthlySalary[row] = pay
        return rules
    }

    public mutating func add(_ typed: String) {
        for term in typed.split(separator: ",").map({ $0.trimmingCharacters(in: .whitespacesAndNewlines) }) {
            let isKnown = terms.contains { $0.caseInsensitiveCompare(term) == .orderedSame }
            if !term.isEmpty, !isKnown {
                terms.append(term)
            }
        }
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
