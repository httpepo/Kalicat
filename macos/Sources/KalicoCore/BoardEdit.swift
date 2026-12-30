public struct BoardEdit: Equatable, Sendable {
    public enum Change: Equatable, Sendable {
        case move(to: Board.Column)
        case note(String)
        case remove
    }

    public let card: Board.Card
    public let change: Change

    func apply(to cards: inout [Board.Card]) {
        guard let index = cards.firstIndex(where: { $0.id == card.id }) else { return }
        switch change {
        case let .move(column):
            cards[index].column = column
            cards[index].expired = false
        case let .note(text): cards[index].note = text.isEmpty ? nil : text
        case .remove: cards.remove(at: index)
        }
    }
}
