import KalicoCore
import SwiftUI

struct StatusView: View {
    let model: KalicoModel
    @Environment(\.textScale) private var scale

    var body: some View {
        VStack(spacing: 0) {
            ScreenHeader(title: "Status") {
                HStack(spacing: 12) {
                    if model.isCheckingSetup {
                        SearchingLabel("Verificando…")
                    }
                    Button("Verificar de novo", systemImage: "arrow.clockwise") {
                        Task { await model.reload() }
                    }
                    .buttonStyle(.pill())
                    .disabled(model.isCheckingSetup)
                }
            }
            TimelineView(.everyMinute) { _ in
                page(Phrasing(calendar: model.status?.calendar ?? .current))
            }
        }
    }

    private func page(_ phrasing: Phrasing) -> some View {
        let line = DayLine(model.status, model.health, phrasing)
        return ScrollView {
            VStack(spacing: 0) {
                HealthHero(model: model, phrasing: phrasing, now: line.now)
                DayLineView(line: line)
                SideBySide(scale: scale) {
                    AttentionSection(model: model, phrasing: phrasing)
                    ActivitySection(activity: model.status?.activity, phrasing: phrasing)
                }
                .padding(EdgeInsets(top: 27, leading: 24, bottom: 24, trailing: 24))
            }
        }
    }
}

struct StatusSection<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .lettering(.long, .semibold)
                .foregroundStyle(.title)
                .accessibilityAddTraits(.isHeader)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }
}

struct QuietLine: View {
    private let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .lettering(.body)
            .foregroundStyle(.textSecondary)
            .padding(.vertical, 8)
    }
}

private struct SideBySide: Layout {
    private static let gap = CGSize(width: 40, height: 26)

    let scale: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache _: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions().width
        return CGSize(width: width, height: frames(of: subviews, in: width).map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        for (subview, frame) in zip(subviews, frames(of: subviews, in: bounds.width)) {
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                proposal: ProposedViewSize(width: frame.width, height: nil),
            )
        }
    }

    private func frames(of subviews: Subviews, in width: CGFloat) -> [CGRect] {
        let least = (first: 480 * scale, second: 320 * scale)
        let spare = width - least.first - least.second - Self.gap.width
        let isWide = spare >= 0
        let widths = isWide ? [least.first + spare * 1.7 / 2.7, least.second + spare / 2.7] : [width, width]
        let sizes = zip(subviews, widths).map { subview, width in
            CGSize(width: width, height: subview.sizeThatFits(ProposedViewSize(width: width, height: nil)).height)
        }
        let second = isWide
            ? CGPoint(x: widths[0] + Self.gap.width, y: 0) : CGPoint(x: 0, y: sizes[0].height + Self.gap.height)
        return [CGRect(origin: .zero, size: sizes[0]), CGRect(origin: second, size: sizes[1])]
    }
}
