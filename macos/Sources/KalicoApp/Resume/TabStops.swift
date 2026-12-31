import AppKit
import KalicoCore
import SwiftUI

protocol TabStop: NSView {
    func placeCaret()
}

extension TabStop {
    func placeCaret() {}

    func moveOn(by step: Int) {
        guard let window else { return }
        let stops = enclosingScrollView?.documentView?.tabStops ?? []
        let next = stops.firstIndex { $0 === self }.map { $0 + step }
        if let next, stops.indices.contains(next), !NSApplication.shared.isFullKeyboardAccessEnabled {
            window.makeFirstResponder(stops[next])
        } else if step > 0 {
            window.selectNextKeyView(self)
        } else {
            window.selectPreviousKeyView(self)
        }
        (window.firstResponder as? any TabStop)?.placeCaret()
    }
}

extension NSView {
    fileprivate var tabStops: [any TabStop] {
        guard let stop = self as? any TabStop else { return subviews.flatMap { $0.tabStops } }
        return stop.acceptsFirstResponder ? [stop] : []
    }
}

extension View {
    func takesTab(toFill field: ResumeField, in resume: ResumeModel) -> some View {
        background {
            ButtonStop(resume: resume, field: field)
                .padding(-ButtonStop.margin)
        }
    }
}

private struct ButtonStop: NSViewRepresentable {
    static let margin: CGFloat = 4

    let resume: ResumeModel
    let field: ResumeField

    func makeNSView(context _: Context) -> StopView {
        StopView()
    }

    func updateNSView(_ view: StopView, context: Context) {
        view.source = self
        view.ink = NSColor(Ink.accentText.resolve(in: context.environment))
    }

    final class StopView: NSView, TabStop {
        fileprivate var source: ButtonStop?
        fileprivate var ink = NSColor.clear {
            didSet { needsDisplay = true }
        }

        override var acceptsFirstResponder: Bool {
            !NSApplication.shared.isFullKeyboardAccessEnabled
        }

        override func becomeFirstResponder() -> Bool {
            needsDisplay = true
            if let source, let item = source.field.item {
                source.resume.sought = .item(item)
            }
            return super.becomeFirstResponder()
        }

        override func resignFirstResponder() -> Bool {
            needsDisplay = true
            return super.resignFirstResponder()
        }

        override func draw(_: NSRect) {
            guard window?.firstResponder === self else { return }
            let edge = bounds.insetBy(dx: 1, dy: 1)
            let ring = NSBezierPath(roundedRect: edge, xRadius: edge.height / 2, yRadius: edge.height / 2)
            ring.lineWidth = 2
            ink.setStroke()
            ring.stroke()
        }

        override func hitTest(_: NSPoint) -> NSView? {
            nil
        }

        override func keyDown(with event: NSEvent) {
            interpretKeyEvents([event])
        }

        override func insertText(_ insertString: Any) {
            if insertString as? String == " " {
                fill()
            }
        }

        override func insertNewline(_: Any?) {
            fill()
        }

        private func fill() {
            source.map { $0.resume.focus = $0.field }
        }

        override func insertTab(_: Any?) {
            moveOn(by: 1)
        }

        override func insertBacktab(_: Any?) {
            moveOn(by: -1)
        }

        override func cancelOperation(_: Any?) {
            window?.makeFirstResponder(nil)
        }
    }
}
