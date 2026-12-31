import SwiftUI

struct FlowLayout: Layout {
    struct EndsTheLine: LayoutValueKey {
        static let defaultValue = false
    }

    private struct Line {
        var items: [(index: Int, x: CGFloat, size: CGSize, baseline: CGFloat)] = []
        var width: CGFloat = 0
    }

    var spacing: CGFloat = 6
    var lineSpacing: CGFloat = 6
    var alignment = VerticalAlignment.top

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache _: inout ()) -> CGSize {
        let frames = frames(of: subviews, within: proposal.width ?? .infinity)
        return CGSize(width: frames.map(\.maxX).max() ?? 0, height: frames.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        for (subview, frame) in zip(subviews, frames(of: subviews, within: bounds.width)) {
            let origin = CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY)
            subview.place(at: origin, proposal: ProposedViewSize(frame.size))
        }
    }

    func explicitAlignment(
        of _: VerticalAlignment, in _: CGRect, proposal _: ProposedViewSize, subviews _: Subviews, cache _: inout (),
    ) -> CGFloat? {
        nil
    }

    private func frames(of subviews: Subviews, within width: CGFloat) -> [CGRect] {
        var frames = Array(repeating: CGRect.zero, count: subviews.count)
        var top: CGFloat = 0
        for line in lines(of: subviews, within: width) {
            let baseline = line.items.map(\.baseline).max() ?? 0
            for item in line.items {
                let origin = CGPoint(x: item.x, y: top + baseline - item.baseline)
                frames[item.index] = CGRect(origin: origin, size: item.size)
            }
            top = (line.items.map { frames[$0.index].maxY }.max() ?? top) + lineSpacing
        }
        return frames
    }

    private func lines(of subviews: Subviews, within width: CGFloat) -> [Line] {
        subviews.indices.reduce(into: [Line()]) { lines, index in
            let subview = subviews[index]
            let ideal = subview.sizeThatFits(.unspecified)
            let proposal = ideal.width > width ? ProposedViewSize(width: width, height: nil) : .unspecified
            let size = ideal.width > width ? subview.sizeThatFits(proposal) : ideal
            if lines[lines.count - 1].width > 0, lines[lines.count - 1].width + spacing + size.width > width {
                lines.append(Line())
            }
            var line = lines[lines.count - 1]
            var x = line.items.isEmpty ? 0 : line.width + spacing
            if subview[EndsTheLine.self], width < .infinity {
                x = max(x, width - size.width)
            }
            line.items.append((index, x, size, subview.dimensions(in: proposal)[alignment]))
            line.width = x + size.width
            lines[lines.count - 1] = line
        }
    }
}
