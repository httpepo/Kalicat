import Foundation

enum EngineJSON {
    private struct Header: Decodable {
        let schema: Int
    }

    private static let schema = 1

    static func decode<Value: Decodable>(_: Value.Type, from data: Data) throws(EngineError) -> Value {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        do {
            let header = try decoder.decode(Header.self, from: data)
            guard header.schema == schema else { throw EngineError.unknownSchema(header.schema) }
            return try decoder.decode(Value.self, from: data)
        } catch let error as EngineError {
            throw error
        } catch {
            throw .badJSON(String(describing: error))
        }
    }

    static func encode(_ value: some Encodable) throws(EngineError) -> Data {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        encoder.outputFormatting = .sortedKeys
        do {
            return try encoder.encode(value)
        } catch {
            throw .badJSON(String(describing: error))
        }
    }
}
