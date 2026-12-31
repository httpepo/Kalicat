import SwiftUI

struct RowLayout: Layout {
    var spacing: CGFloat = 0

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache _: inout ()) -> CGSize {
        guard let width = proposal.width, width > 0, width < .infinity else { return .zero }
        let row = ProposedViewSize(width: width, height: nil)
        let heights = subviews.map { $0.sizeThatFits(row).height }
        return CGSize(width: width, height: heights.reduce(0, +) + spacing * CGFloat(max(heights.count - 1, 0)))
    }

    func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        let row = ProposedViewSize(width: bounds.width, height: nil)
        var top = bounds.minY
        for subview in subviews {
            subview.place(at: CGPoint(x: bounds.minX, y: top), proposal: row)
            top += subview.sizeThatFits(row).height + spacing
        }
    }

    func explicitAlignment(
        of _: VerticalAlignment, in _: CGRect, proposal _: ProposedViewSize, subviews _: Subviews, cache _: inout (),
    ) -> CGFloat? {
        nil
    }

    func explicitAlignment(
        of _: HorizontalAlignment, in _: CGRect, proposal _: ProposedViewSize, subviews _: Subviews, cache _: inout (),
    ) -> CGFloat? {
        nil
    }
}
