import KalicoCore
import SwiftUI

struct BoardColumns: View {
    private enum Metrics {
        static let margin: CGFloat = 16
        static let spacing: CGFloat = 12
        static let minimumWidth: CGFloat = 200
    }

    let board: BoardModel
    let phrasing: Phrasing
    @FocusState private var isFocused: Bool

    var body: some View {
        let cards = Dictionary(grouping: board.cards, by: \.column)
        ScrollViewReader { scroller in
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: Metrics.spacing) {
                    ForEach(Board.Column.allCases) { column in
                        BoardColumn(column: column, cards: cards[column] ?? [], board: board, phrasing: phrasing)
                            .containerRelativeFrame(.horizontal) { width, _ in Self.columnWidth(in: width) }
                    }
                }
                .padding(Metrics.margin)
            }
            .contentShape(.rect)
            .onTapGesture { board.select(nil) }
            .focusable()
            .focused($isFocused)
            .focusEffectDisabled()
            .onMoveCommand { direction in board.selectNext(.init(direction)) }
            .onExitCommand { board.select(nil) }
            .onChange(of: board.selection) {
                isFocused = true
                reveal(board.selectedCard, scroller)
            }
            .onChange(of: board.selectedCard?.column) { reveal(board.selectedCard, scroller) }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { _ in
                reveal(board.selectedCard, scroller)
            }
        }
    }

    private func reveal(_ card: Board.Card?, _ scroller: ScrollViewProxy) {
        if let card {
            scroller.scrollTo(card.column)
            scroller.scrollTo(card.id)
        }
    }

    private static func columnWidth(in width: CGFloat) -> CGFloat {
        let columns = CGFloat(Board.Column.allCases.count)
        let available = width - 2 * Metrics.margin - (columns - 1) * Metrics.spacing
        return max(available / columns, Metrics.minimumWidth)
    }
}

private struct BoardColumn: View {
    let column: Board.Column
    let cards: [Board.Card]
    let board: BoardModel
    let phrasing: Phrasing
    @State private var isTargeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Circle()
                    .fill(column.color)
                    .frame(width: 8, height: 8)
                Text(column.title)
                    .font(.headline)
                if board.isLoaded {
                    Text(cards.count, format: .number)
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 4)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(board.isLoaded ? column.spokenTitle(cards.count) : column.title)
            .accessibilityAddTraits(.isHeader)
            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(cards) { card in
                        BoardCard(card: card, board: board, phrasing: phrasing)
                            .onTapGesture { board.select(card.id) }
                            .draggable(DraggedCard(card))
                            .dragConfiguration(DragConfiguration(allowMove: true))
                            .accessibilityAction { board.select(card.id) }
                            .accessibilityActions {
                                ForEach(Board.Column.allCases.filter { $0 != card.column }) { target in
                                    Button("Mover para \(target.title)") { board.move(card.id, to: target) }
                                }
                            }
                    }
                }
            }
            .scrollIndicators(.never)
        }
        .padding(10)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(
            isTargeted ? AnyShapeStyle(column.color.opacity(0.14)) : AnyShapeStyle(.quaternary.opacity(0.35)),
            in: .rect(cornerRadius: 14),
        )
        .dropDestination(for: DraggedCard.self) { dragged, _ in
            board.drop(dragged, on: column)
        } isTargeted: { isTargeted = $0 }
        .dropConfiguration { _ in DropConfiguration(operation: .move) }
    }
}

private struct BoardCard: View {
    let card: Board.Card
    let board: BoardModel
    let phrasing: Phrasing

    var body: some View {
        let isSelected = board.selection == card.id
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Monogram(name: card.company)
                VStack(alignment: .leading, spacing: 1) {
                    Text(card.company)
                        .font(.callout.weight(.semibold))
                    Text(card.title)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .lineLimit(1)
            }
            if let tag = card.tag {
                HStack(spacing: 4) {
                    Image(systemName: "hourglass.bottomhalf.filled")
                    Text(tag)
                }
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(.quaternary, in: .capsule)
            }
            if let note = card.note {
                Text(note)
                    .font(.caption)
                    .lineLimit(2)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.quaternary.opacity(0.6), in: .rect(cornerRadius: 6))
            }
            if let reply = card.reply {
                HStack(spacing: 4) {
                    Image(systemName: "envelope")
                    Text(reply.kind.title)
                    Spacer()
                    Text(phrasing.ago(reply.receivedAt))
                }
                .font(.caption)
                .lineLimit(1)
            }
            HStack(spacing: 4) {
                Image(systemName: card.isByHand ? "hand.raised" : "paperplane")
                Text(card.channelName)
                Spacer()
                Text(phrasing.ago(card.appliedAt))
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
        .padding(10)
        .background(.background, in: .rect(cornerRadius: 10))
        .overlay {
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(
                    isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.separator), lineWidth: isSelected ? 2 : 1,
                )
        }
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(card.company), \(card.title)")
        .accessibilityValue(card.spokenState)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}

extension Board.Column {
    fileprivate var color: Color {
        switch self {
        case .sent: .blue
        case .confirmed: .teal
        case .interview: .orange
        case .offer: .green
        case .closed: .gray
        }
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
