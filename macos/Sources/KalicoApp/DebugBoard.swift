#if DEBUG
import KalicoCore

@MainActor
enum DebugBoard {
    static func perform(_ action: String, _ model: KalicoModel) async -> Bool? {
        let parts = action.split(separator: ":", maxSplits: 2).map(String.init)
        guard ["board", "move", "note", "add", "remove"].contains(parts.first) else { return nil }
        let board = BoardModel(engine: model.engine, home: model.home)
        await board.refresh()
        let card = parts.dropFirst().first.flatMap(Board.Card.ID.init).flatMap { id in
            board.cards.first { $0.id == id }
        }
        switch (parts[0], card, parts.last.flatMap(Board.Column.init)) {
        case ("board", nil, nil):
            break
        case let ("move", card?, column?):
            board.move(card.id, to: column)
        case let ("note", card?, _):
            board.write(parts.dropFirst(2).joined(), on: card)
        case let ("remove", card?, nil):
            board.remove(card)
        case ("add", _, _) where parts.count == 3:
            await add(company: parts[1], title: parts[2], to: board)
        default:
            return nil
        }
        let isSaved = await board.finish()
        describe(board)
        return isSaved && board.failure == nil && board.readError == nil
    }

    private static func add(company: String, title: String, to board: BoardModel) async {
        var application = NewApplication()
        application.company = company
        application.title = title
        do throws(EngineError) {
            try await board.add(application)
        } catch {
            print(error.explanation)
        }
    }

    private static func describe(_ board: BoardModel) {
        if let failure = board.failure {
            print("\(failure.title). \(failure.error.explanation)")
        }
        for card in board.cards {
            print("#\(card.id) \(card.company), \(card.title). \(card.spokenState)")
        }
    }
}
#endif
