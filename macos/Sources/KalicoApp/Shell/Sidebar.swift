import SwiftUI

struct Sidebar<Items: View, Footer: View>: View {
    private static var width: CGFloat { 232 }

    let title: String
    @ViewBuilder let items: Items
    @ViewBuilder let footer: Footer
    @Environment(\.textScale) private var scale

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Color.clear
                .frame(height: 44)
                .contentShape(.rect)
                .gesture(WindowDragGesture())
            items
            Spacer(minLength: 8)
            footer
        }
        .padding([.horizontal, .bottom], 9)
        .frame(width: Self.width * min(scale, 1.25))
        .card(radius: 16, fill: .panel)
        .padding([.vertical, .leading], 8)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }
}

struct NavRow: View {
    struct Count: Equatable {
        let text: String
        var asksForYou = false
    }

    let title: String
    let symbol: String
    var isSelected = false
    var count: Count?
    let open: () -> Void
    @Environment(\.textScale) private var scale

    var body: some View {
        Button(action: open) {
            Content(title: title, symbol: symbol, isSelected: isSelected, count: count)
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, minHeight: 32 * scale)
        }
        .buttonStyle(.row(radius: 8, isSelected: isSelected))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(count?.text ?? "")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(.default, open)
    }

    private struct Content: View {
        let title: String
        let symbol: String
        let isSelected: Bool
        let count: Count?
        @Environment(\.isRowHovered) private var isHovered
        @Environment(\.textScale) private var scale

        var body: some View {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .symbolSize(14)
                    .foregroundStyle(isSelected ? .accentText : .textMuted)
                    .frame(width: 17 * scale)
                Text(title)
                    .lettering(.body, isSelected ? .semibold : .medium)
                    .foregroundStyle(isSelected || isHovered ? .title : .textSecondary)
                    .lineLimit(1)
                Spacer(minLength: 0)
                if let count {
                    Text(count.text)
                        .lettering(.support, count.asksForYou ? .semibold : .regular)
                        .monospacedDigit()
                        .foregroundStyle(count.asksForYou ? .accentText : .textMuted)
                }
            }
        }
    }
}

struct StatusBlock: View {
    let headline: Headline
    let caption: String
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 10) {
                Eye(mood: headline.mood)
                    .frame(width: 28, height: 28)
                VStack(alignment: .leading, spacing: 0) {
                    Text(headline.label)
                        .lettering(.name)
                        .foregroundStyle(.title)
                    Text(caption)
                        .lettering(.detail)
                        .monospacedDigit()
                        .foregroundStyle(.textMuted)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 46)
        }
        .buttonStyle(.row(radius: 10))
        .accessibilityElement(children: .combine)
    }
}
