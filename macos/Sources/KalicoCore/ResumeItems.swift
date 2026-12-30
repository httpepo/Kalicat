import Foundation

public struct ItemID: Hashable, Sendable {
    private let value = UUID()

    public init() {}
}

public protocol ItemValue: Codable, Equatable, Sendable {
    var text: String { get set }
    var isBlank: Bool { get }

    init()
}

public struct Item<Value: ItemValue>: Codable, Equatable, Identifiable, Sendable {
    public let id: ItemID
    public var value: Value

    public init(_ value: Value = Value()) {
        id = ItemID()
        self.value = value
    }

    public init(from decoder: any Decoder) throws {
        try self.init(Value(from: decoder))
    }

    public func encode(to encoder: any Encoder) throws {
        try value.encode(to: encoder)
    }

    public var name: String {
        value.text.isBlank ? "um item sem nome" : value.text
    }

    var isBlank: Bool {
        value.isBlank
    }
}

extension Array {
    public subscript<Value>(id id: ItemID) -> Value where Element == Item<Value> {
        get { first { $0.id == id }?.value ?? Value() }
        set {
            if let index = firstIndex(where: { $0.id == id }) {
                self[index].value = newValue
            }
        }
    }
}
