import KalicoCore
import SwiftUI

struct DayLineView: View {
    nonisolated static let margins = EdgeInsets(top: 0, leading: 92, bottom: 0, trailing: 24)
    private static let hours = [0, 3, 6, 9, 12, 15, 18, 21, 24]

    let line: DayLine
    @State private var hovered: DayLine.Mark.ID?
    @State private var chosen: DayLine.Mark.ID?
    @FocusState private var isFocused: Bool
    @Environment(\.textScale) private var scale

    var body: some View {
        GeometryReader { track in
            let width = track.size.width
            ZStack(alignment: .topLeading) {
                GlowBar(fraction: line.now, height: 4, trackHeight: 2)
                    .offset(y: -1)
                    .accessibilityHidden(true)
                rowTitle("Envios", at: 9)
                rowTitle("Buscas", at: 39)
                ForEach(Array(line.searches.enumerated()), id: \.offset) { _, search in
                    Circle()
                        .fill(.lineStrong)
                        .frame(width: 8, height: 8)
                        .offset(x: width * search - 4, y: 46)
                }
                Capsule()
                    .fill(.title)
                    .frame(width: 2, height: 60)
                    .offset(x: width * line.now - 1)
                ForEach(line.marks) { mark in
                    DayMark(mark: mark, isLit: mark.id == shown?.id, isFocused: isFocused && mark.id == chosen)
                        .offset(x: width * mark.fraction - DayMark.size.width / 2, y: 7)
                }
                hours
                    .offset(y: 64)
            }
            .contentShape(.rect)
            .onContinuousHover { hovered = mark(under: $0, in: width)?.id }
            .overlay(alignment: .topLeading) {
                if let shown {
                    DayTip(mark: shown)
                        .visualEffect { tip, place in
                            tip.offset(
                                x: DayPlacement.start(
                                    of: place.size.width, around: width * shown.fraction,
                                    in: (Self.margins.trailing - Self.margins.leading)...width,
                                ),
                                y: -place.size.height - 6,
                            )
                        }
                }
            }
        }
        .frame(height: 69 + 15 * scale)
        .padding(Self.margins)
        .focusable(!line.marks.isEmpty, interactions: .activate)
        .focusEffectDisabled()
        .focused($isFocused)
        .onChange(of: isFocused) {
            chosen = isFocused ? line.marks.last { !$0.isNext }?.id ?? line.marks.last?.id : nil
        }
        .onMoveCommand(perform: move)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(line.spoken)
    }

    private var shown: DayLine.Mark? {
        let id = hovered ?? chosen
        return line.marks.first { $0.id == id }
    }

    private var hours: some View {
        HourRow {
            Text(line.nowText)
                .lettering(.detail, .semibold)
                .foregroundStyle(.title)
                .layoutValue(key: DayFraction.self, value: line.now)
            ForEach(Self.hours, id: \.self) { hour in
                ViewThatFits(in: .horizontal) {
                    Text("\(hour)h")
                        .lettering(.detail)
                        .foregroundStyle(.textMuted)
                    Color.clear
                }
                .layoutValue(key: DayFraction.self, value: Double(hour) / 24)
            }
        }
        .monospacedDigit()
        .lineLimit(1)
        .accessibilityHidden(true)
    }

    private func rowTitle(_ title: String, at top: CGFloat) -> some View {
        Text(title)
            .lettering(.detail)
            .foregroundStyle(.textMuted)
            .fixedSize()
            .frame(width: 80, height: 24, alignment: .trailing)
            .offset(x: -Self.margins.leading, y: top)
            .accessibilityHidden(true)
    }

    private func mark(under pointer: HoverPhase, in width: CGFloat) -> DayLine.Mark? {
        guard case let .active(place) = pointer, place.y < DayMark.size.height + 10 else { return nil }
        return line.mark(near: place.x / width, within: DayMark.size.width / 2 / width)
    }

    private func move(_ direction: MoveCommandDirection) {
        guard let chosen else { return }
        switch direction {
        case .left: self.chosen = max(chosen - 1, 0)
        case .right: self.chosen = min(chosen + 1, line.marks.count - 1)
        case .up, .down: break
        @unknown default: break
        }
    }
}

private struct DayMark: View {
    static let size = CGSize(width: 16, height: 30)

    let mark: DayLine.Mark
    let isLit: Bool
    let isFocused: Bool

    var body: some View {
        bar
            .frame(width: 6, height: 24)
            .frame(width: Self.size.width, height: Self.size.height)
            .overlay {
                if isFocused {
                    RoundedRectangle(cornerRadius: 3)
                        .inset(by: -3)
                        .stroke(.accentText, lineWidth: 2)
                }
            }
            .accessibilityElement()
            .accessibilityLabel(mark.spoken)
            .accessibilityAddTraits(.isStaticText)
    }

    @ViewBuilder
    private var bar: some View {
        let shape = RoundedRectangle(cornerRadius: 3)
        if mark.isNext {
            shape.strokeBorder(.accentLine, lineWidth: 1.5)
        } else {
            shape
                .fill(isLit ? AnyShapeStyle(.title) : AnyShapeStyle(Glow.color(at: mark.fraction)))
                .background { shape.inset(by: -1).fill(.glowEdge) }
        }
    }
}

private struct DayTip: View {
    let mark: DayLine.Mark

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(mark.title)
                .lettering(.support, .semibold)
                .foregroundStyle(.title)
            Text(mark.detail)
                .lettering(.support)
                .monospacedDigit()
                .foregroundStyle(.textSecondary)
        }
        .lineLimit(1)
        .fixedSize()
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .card(radius: 9, fill: .raised, edge: .lineStrong)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct DayFraction: LayoutValueKey {
    static let defaultValue = 0.0
}

private struct HourRow: Layout {
    private static let gap: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache _: inout ()) -> CGSize {
        CGSize(
            width: proposal.replacingUnspecifiedDimensions().width,
            height: subviews.map { $0.sizeThatFits(.unspecified).height }.max() ?? 0,
        )
    }

    func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        let labels = subviews.map {
            DayPlacement.Label(fraction: $0[DayFraction.self], length: $0.sizeThatFits(.unspecified).width)
        }
        for (place, label) in labels.enumerated() {
            let hasRoom = place == 0 || DayPlacement.hasRoom(label, beside: labels[0], in: bounds.width, gap: Self.gap)
            subviews[place].place(
                at: CGPoint(x: bounds.minX + DayPlacement.start(of: label, in: bounds.width), y: bounds.minY),
                proposal: hasRoom ? .unspecified : .zero,
            )
        }
    }
}
