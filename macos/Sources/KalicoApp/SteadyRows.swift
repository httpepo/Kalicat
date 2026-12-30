import AppKit
import SwiftUI

extension View {
    func steadyRows(_ ids: [some Hashable], height: CGFloat) -> some View {
        environment(\.defaultMinListRowHeight, height)
            .background(SteadyRows(ids: ids))
    }
}

private struct SteadyRows<ID: Hashable>: NSViewRepresentable {
    let ids: [ID]

    func makeNSView(context _: Context) -> KeeperView {
        KeeperView(ids: ids)
    }

    func updateNSView(_ view: KeeperView, context _: Context) {
        view.ids = ids
    }

    final class KeeperView: NSView {
        private var position: CGFloat?

        var ids: [ID] {
            didSet {
                if ids != oldValue {
                    position = position(after: oldValue)
                    needsLayout = true
                }
            }
        }

        init(ids: [ID]) {
            self.ids = ids
            super.init(frame: .zero)
        }

        @available(*, unavailable)
        required init?(coder _: NSCoder) {
            fatalError("init(coder:) is not used")
        }

        override func layout() {
            super.layout()
            guard let table, let clip = table.enclosingScrollView?.contentView else { return }
            table.usesAutomaticRowHeights = false
            guard let position else { return }
            self.position = nil
            table.layoutSubtreeIfNeeded()
            let target = NSRect(origin: NSPoint(x: clip.bounds.minX, y: position), size: clip.bounds.size)
            clip.scroll(to: clip.constrainBoundsRect(target).origin)
            table.enclosingScrollView?.reflectScrolledClipView(clip)
        }

        private var table: NSTableView? {
            sequence(first: self as NSView, next: \.superview).lazy.compactMap(\.firstTable).first
        }

        private func position(after old: [ID]) -> CGFloat? {
            guard let table, let clip = table.enclosingScrollView?.contentView else { return nil }
            let top = -clip.contentInsets.top
            let current = clip.bounds.minY
            guard current > top else { return top }
            let firstVisible = Int((current - top) / table.rowHeight)
            let places = Dictionary(uniqueKeysWithValues: zip(ids, ids.indices))
            let isStillThere = { (index: Int) in places[old[index]] != nil }
            guard
                let kept = old.indices.dropFirst(firstVisible).first(where: isStillThere)
                    ?? old.indices.prefix(firstVisible).last(where: isStillThere),
                let place = places[old[kept]]
            else { return top }
            return current + CGFloat(place - kept) * table.rowHeight
        }
    }
}

extension NSView {
    fileprivate var firstTable: NSTableView? {
        self as? NSTableView ?? subviews.lazy.compactMap(\.firstTable).first
    }
}
