import Foundation

extension EngineClient {
    public func board() async throws(EngineError) -> Board {
        try await .decode(run(["applications", "--json"], timeout: timeout))
    }

    public func move(_ card: Board.Card.ID, to column: Board.Column) async throws(EngineError) {
        _ = try await text(["applications", "move", String(card), column.rawValue])
    }

    public func setNote(_ note: String, of card: Board.Card.ID) async throws(EngineError) {
        _ = try await text(["applications", "note", String(card)], input: Data(note.utf8))
    }

    public func add(_ application: NewApplication) async throws(EngineError) -> Board.Card.ID {
        let answer = try await text(["applications", "add"] + application.flags(), input: Data(application.note.utf8))
        guard let id = Board.Card.ID(answer) else { throw .badJSON(answer) }
        return id
    }

    public func remove(_ card: Board.Card.ID) async throws(EngineError) {
        _ = try await text(["applications", "remove", String(card)])
    }
}
