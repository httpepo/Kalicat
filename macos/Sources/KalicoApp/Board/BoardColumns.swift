import AppKit
import KalicoCore
import SwiftUI

struct BoardColumns: View {
    private enum Metrics {
        static let leading: CGFloat = 16
        static let trailing: CGFloat = 12
        static let spacing: CGFloat = 8
        static let minimumWidth: CGFloat = 196
        static let detailsWidth: CGFloat = 364
    }

    let board: BoardModel
    let phrasing: Phrasing
    @FocusState private var isFocused: Bool
    @State private var dragged: Board.Card.ID?
    @State private var traveler: Board.Card.ID?
    @Namespace private var places
    @Environment(\.isStill) private var isStill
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
                            let cards = cards[column] ?? []
                            BoardColumn(
                                column: column, cards: cards, board: board, phrasing: phrasing, places: places,
                                traveler: traveler, dragged: $dragged,
                            )
                            .frame(width: columnWidth(in: space.size.width))
                            .zIndex(cards.contains { $0.id == traveler } ? 1 : 0)
                        }
                    }
                    .animation(isStill ? nil : .smooth(duration: 0.4), value: board.cards)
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
                .onChange(of: board.cards) { before, after in
                    guard let moved = after.firstMoved(since: before) else { return }
                    traveler = moved.id
                    if dragged == moved.id {
                        dragged = nil
                    }
                }
                .onChange(of: board.selection) {
                    isFocused = true
                    reveal(board.selectedCard, scroller)
                }
                .onChange(of: openCard?.column) { reveal(board.selectedCard, scroller) }
                .onChange(of: space.size.width, initial: true) { reveal(board.selectedCard, scroller) }
                .onAppear { isFocused = true }
            }
            .overlay(alignment: .trailing) {
                if let openCard {
                    CardDetails(card: openCard, board: board, phrasing: phrasing)
                        .frame(width: details)
                        .padding([.bottom, .trailing], Metrics.trailing)
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
            .animation(slide, value: openCard == nil)
        }
    }

    private func reveal(_ card: Board.Card?, _ scroller: ScrollViewProxy) {
        if let card {
            withAnimation(slide) {
                scroller.scrollTo(card.column)
                scroller.scrollTo(card.id)
            }
        }
    }

    private var slide: Animation? {
        isStill ? nil : .lid(0.4)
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
    private static let reach: CGFloat = 4000

    let column: Board.Column
    let cards: [Board.Card]
    let board: BoardModel
    let phrasing: Phrasing
    let places: Namespace.ID
    let traveler: Board.Card.ID?
    @Binding var dragged: Board.Card.ID?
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
                            .opacity(dragged == card.id ? 0.4 : 1)
                            .matchedGeometryEffect(id: card.id, in: places)
                            .transition(.asymmetric(insertion: .identity, removal: .opacity))
                            .zIndex(card.id == traveler ? 1 : 0)
                            .onTapGesture {
                                if !NSApplication.shared.isSecondClick {
                                    toggle(card)
                                }
                            }
                            .draggable(DraggedCard(card))
                            .dragConfiguration(DragConfiguration(allowMove: true))
                            .onDragSessionUpdated { session in follow(session, of: card) }
                            .accessibilityAction { toggle(card) }
                            .accessibilityActions {
                                ForEach(Board.Column.allCases.filter { $0 != card.column }) { target in
                                    Button("Mover para \(target.title)") { board.move(card.id, to: target) }
                                }
                            }
                    }
                }
            }
            .contentMargins(.all, EdgeInsets(top: 1, leading: 1, bottom: 16, trailing: 1), for: .scrollContent)
            .scrollIndicators(.never)
            .scrollClipDisabled()
            .mask { Rectangle().padding(.horizontal, -Self.reach) }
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
        .dropDestination(for: DraggedCard.self) { cards, _ in
            var alreadyThere = Transaction()
            alreadyThere.disablesAnimations = true
            return withTransaction(alreadyThere) { board.drop(cards, on: column) }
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

    private func follow(_ session: DragSession, of card: Board.Card) {
        switch session.phase {
        case .initial, .active:
            if dragged != card.id {
                dragged = card.id
                board.select(nil)
            }
        default:
            dragged = nil
        }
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
