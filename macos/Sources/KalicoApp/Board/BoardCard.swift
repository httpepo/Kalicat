import KalicoCore
import SwiftUI

struct BoardCard: View {
    let card: Board.Card
    let isOpen: Bool
    let phrasing: Phrasing
    @State private var isHovered = false
    @Environment(\.textScale) private var scale

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12)
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 9) {
                Monogram(name: card.company, isOnGlow: isOffer)
                VStack(alignment: .leading, spacing: -2) {
                    Text(card.company)
                        .lettering(.name)
                        .foregroundStyle(ink(.title))
                    Text(card.title)
                        .lettering(.support)
                        .foregroundStyle(ink(.textSecondary))
                }
                .lineLimit(1)
            }
            if let note = card.note {
                Text(note)
                    .lettering(.support)
                    .foregroundStyle(ink(.text))
                    .lineLimit(2)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        isOffer ? AnyShapeStyle(.onAccent.opacity(0.1)) : AnyShapeStyle(.raised),
                        in: .rect(cornerRadius: 7),
                    )
            }
            if let reply = card.reply {
                answer(reply)
            }
            origin
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { shape.fill(fill) }
        .overlay {
            if isOpen {
                shape.inset(by: -1).strokeBorder(.accentText, lineWidth: 2)
            } else {
                shape.strokeBorder(isOffer ? .glowEdge : .line)
            }
        }
        .contentShape(shape)
        .onHover { isHovered = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(card.company), \(card.title)")
        .accessibilityValue(card.spokenState)
        .accessibilityAddTraits(isOpen ? [.isButton, .isSelected] : .isButton)
    }

    private func answer(_ reply: Board.Reply) -> some View {
        HStack(spacing: 6) {
            mark("envelope", width: 14)
            Text(reply.kind.title)
                .lettering(.support, .semibold)
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            Text(phrasing.ago(reply.receivedAt))
                .lettering(.detail)
                .monospacedDigit()
                .fixedSize()
        }
        .foregroundStyle(ink(reply.ink))
        .lineLimit(1)
    }

    private var origin: some View {
        HStack(spacing: 6) {
            mark(card.isByHand ? "hand.raised" : "paperplane", width: 13)
            Text(card.channelName)
                .lettering(.detail)
                .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            Group {
                if let tag = card.tag {
                    Tag(text: tag, symbol: "hourglass", height: 18)
                }
                Text(phrasing.ago(card.appliedAt))
                    .lettering(.detail)
                    .monospacedDigit()
            }
            .fixedSize()
        }
        .foregroundStyle(ink(.textMuted))
        .lineLimit(1)
    }

    private func mark(_ symbol: String, width: CGFloat) -> some View {
        Image(systemName: symbol)
            .symbolSize(10)
            .frame(width: width * scale)
    }

    private var isOffer: Bool {
        card.column == .offer
    }

    private var fill: AnyShapeStyle {
        if isOffer {
            AnyShapeStyle(.glow)
        } else {
            AnyShapeStyle(isHovered ? .raised : .card)
        }
    }

    private func ink(_ usual: Ink) -> Ink {
        isOffer ? .onAccent : usual
    }
}

extension Board.Reply {
    var ink: Ink {
        kind == .rejection ? .textSecondary : .accentText
    }
}
