import KalicoCore
import SwiftUI

struct BoardColumns: View {
    private enum Metrics {
        static let leading: CGFloat = 16
        static let trailing: CGFloat = 12
        static let spacing: CGFloat = 8
        static let minimumWidth: CGFloat = 200
        static let detailsWidth: CGFloat = 364
    }

    let board: BoardModel
    let phrasing: Phrasing
    @FocusState private var isFocused: Bool
    @Environment(\.textScale) private var scale

    var body: some View {
        let cards = Dictionary(grouping: board.cards, by: \.column)
        let openCard = board.selectedCard
        GeometryReader { space in
            let details = detailsWidth(in: space.size.width)
            ScrollViewReader { scroller in
                ScrollView(.horizontal) {
                    HStack(alignment: .top, spacing: Metrics.spacing) {
                        ForEach(Board.Column.allCases) { column in
                            BoardColumn(column: column, cards: cards[column] ?? [], board: board, phrasing: phrasing)
                                .frame(width: columnWidth(in: space.size.width))
                        }
                    }
                    .padding(.leading, Metrics.leading)
                    .padding(.trailing, Metrics.trailing)
                }
                .contentMargins(
                    .trailing, openCard == nil ? 0 : details + Metrics.trailing + Metrics.spacing, for: .scrollContent,
                )
                .contentShape(.rect)
                .onTapGesture { board.select(nil) }
                .focusable()
                .focused($isFocused)
                .focusEffectDisabled()
                .onMoveCommand { direction in board.selectNext(.init(direction)) }
                .onChange(of: board.selection) {
                    isFocused = true
                    reveal(board.selectedCard, scroller)
                }
                .onChange(of: openCard?.column) { reveal(board.selectedCard, scroller) }
                .onChange(of: space.size.width) { reveal(board.selectedCard, scroller) }
            }
            .overlay(alignment: .trailing) {
                if let openCard {
                    CardDetails(card: openCard, board: board, phrasing: phrasing)
                        .frame(width: details)
                        .padding([.bottom, .trailing], Metrics.trailing)
                }
            }
            .onExitCommand { board.select(nil) }
        }
    }

    private func reveal(_ card: Board.Card?, _ scroller: ScrollViewProxy) {
        if let card {
            scroller.scrollTo(card.column)
            scroller.scrollTo(card.id)
        }
    }

    private func columnWidth(in width: CGFloat) -> CGFloat {
        let columns = CGFloat(Board.Column.allCases.count)
        let available = width - Metrics.leading - Metrics.trailing - (columns - 1) * Metrics.spacing
        return max(available / columns, Metrics.minimumWidth * scale)
    }

    private func detailsWidth(in width: CGFloat) -> CGFloat {
        min(Metrics.detailsWidth * scale, width - 2 * Metrics.trailing)
    }
}

private struct BoardColumn: View {
    let column: Board.Column
    let cards: [Board.Card]
    let board: BoardModel
    let phrasing: Phrasing
    @State private var isTargeted = false
    @Environment(\.textScale) private var scale

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14)
        VStack(alignment: .leading, spacing: 8) {
            title
            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(cards) { card in
                        BoardCard(card: card, isOpen: board.selection == card.id, phrasing: phrasing)
                            .onTapGesture { toggle(card) }
                            .draggable(DraggedCard(card))
                            .dragConfiguration(DragConfiguration(allowMove: true))
                            .accessibilityAction { toggle(card) }
                            .accessibilityActions {
                                ForEach(Board.Column.allCases.filter { $0 != card.column }) { target in
                                    Button("Mover para \(target.title)") { board.move(card.id, to: target) }
                                }
                            }
                    }
                }
                .padding(1)
                .padding(.bottom, 15)
            }
            .scrollIndicators(.never)
            .padding(-1)
        }
        .padding(.horizontal, 4)
        .frame(maxHeight: .infinity, alignment: .top)
        .background { shape.fill(isTargeted ? AnyShapeStyle(.accentSoft) : AnyShapeStyle(.clear)) }
        .overlay {
            if isTargeted {
                shape.strokeBorder(.accentLine, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
            }
        }
        .dropDestination(for: DraggedCard.self) { dragged, _ in
            board.drop(dragged, on: column)
        } isTargeted: { isTargeted = $0 }
        .dropConfiguration { _ in DropConfiguration(operation: .move) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(column.title)
    }

    private var title: some View {
        HStack(spacing: 10) {
            Eye(mood: column.mood)
                .frame(width: 28, height: 28)
            Text(column.title)
                .lettering(.column)
                .foregroundStyle(.title)
            if board.isLoaded {
                Text(cards.count, format: .number)
                    .lettering(.support)
                    .monospacedDigit()
                    .foregroundStyle(.textMuted)
            }
        }
        .lineLimit(1)
        .padding(.horizontal, 4)
        .frame(minHeight: 46 * scale)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(board.isLoaded ? column.spokenTitle(cards.count) : column.title)
        .accessibilityAddTraits(.isHeader)
    }

    private func toggle(_ card: Board.Card) {
        board.select(board.selection == card.id ? nil : card.id)
    }
}

extension BoardModel.Direction {
    fileprivate init(_ direction: MoveCommandDirection) {
        self = switch direction {
        case .up: .up
        case .down: .down
        case .left: .left
        case .right: .right
        @unknown default: .down
        }
    }
}
