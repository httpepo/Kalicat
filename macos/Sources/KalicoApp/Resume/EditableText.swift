import AppKit
import KalicoCore
import SwiftUI

struct EditableText: NSViewRepresentable {
    let title: String
    let field: ResumeField
    let text: ResumePart<String>
    let isInUse: Bool
    var prompt = ""
    var lettering = Lettering.body
    var weight: Font.Weight?
    var ink = Ink.text
    var fillsWidth = false
    var hasLines = false
    var accepts: (String) -> Bool = { _ in true }

    func makeNSView(context _: Context) -> EditableTextView {
        .make()
    }

    func updateNSView(_ view: EditableTextView, context: Context) {
        view.source = self
        view.setAccessibilityLabel(title)
        view.setAccessibilityPlaceholderValue(prompt)
        view.style = style(in: context.environment)
        view.show(text.value)
        view.followFocus()
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: EditableTextView, context _: Context) -> CGSize? {
        nsView.size(within: proposal.width)
    }

    private func style(in environment: EnvironmentValues) -> EditableTextView.Style {
        let scale = environment.textScale
        let font = lettering.font(scale: scale, weight: weight).resolve(in: environment.fontResolutionContext)
        return EditableTextView.Style(
            font: font.ctFont as NSFont, lineHeight: lettering.lineHeight * scale, baseline: lettering.baseline * scale,
            tracking: lettering.tracking * lettering.size * scale, ink: NSColor(ink.resolve(in: environment)),
            promptInk: NSColor(Ink.textMuted.resolve(in: environment)),
            caret: NSColor(Ink.accentText.resolve(in: environment)),
        )
    }
}

final class EditableTextView: NSTextView {
    struct Style: Equatable {
        let font: NSFont
        let lineHeight: CGFloat
        let baseline: CGFloat
        let tracking: CGFloat
        let ink: NSColor
        let promptInk: NSColor
        let caret: NSColor

        var attributes: [NSAttributedString.Key: Any] {
            let paragraph = NSMutableParagraphStyle()
            paragraph.minimumLineHeight = lineHeight
            paragraph.maximumLineHeight = lineHeight
            return [.font: font, .foregroundColor: ink, .kern: tracking, .paragraphStyle: paragraph]
        }
    }

    private static let leastWidth: CGFloat = 24
    private static let noLimit: CGFloat = 100_000
    private static let ruler = make()

    fileprivate var source: EditableText?
    private let edits = UndoManager()
    private var sizes: [CGFloat: CGSize] = [:]

    fileprivate var style: Style? {
        didSet {
            guard let style, style != oldValue else { return }
            sizes = [:]
            typingAttributes = style.attributes
            defaultParagraphStyle = style.attributes[.paragraphStyle] as? NSParagraphStyle
            insertionPointColor = style.caret
            textStorage?.setAttributes(style.attributes, range: NSRange(location: 0, length: textStorage?.length ?? 0))
        }
    }

    fileprivate static func make() -> EditableTextView {
        let view = EditableTextView(usingTextLayoutManager: false)
        view.delegate = view
        view.layoutManager?.delegate = view
        view.isRichText = false
        view.allowsUndo = true
        view.enabledTextCheckingTypes = 0
        view.isAutomaticTextCompletionEnabled = false
        view.inlinePredictionType = .no
        view.drawsBackground = false
        view.isVerticallyResizable = false
        view.textContainerInset = .zero
        view.textContainer?.lineFragmentPadding = 0
        view.setAccessibilityEnabled(true)
        return view
    }

    fileprivate func show(_ text: String) {
        guard string != text, !hasMarkedText(), !(isFirstResponder && source?.text.isWritten(as: string) == true) else {
            return
        }
        let selection = selectedRange().location
        textStorage?.setAttributedString(NSAttributedString(string: text, attributes: style?.attributes))
        setSelectedRange(NSRange(location: min(selection, (text as NSString).length), length: 0))
        edits.removeAllActions()
        sizes = [:]
    }

    fileprivate func size(within proposed: CGFloat?) -> CGSize {
        let width = proposed.map { min(max($0, Self.leastWidth), Self.noLimit) } ?? Self.noLimit
        if let known = sizes[width] {
            return known
        }
        let used = Self.ruler.lay(string.isEmpty ? prompt : string, style, within: width)
        let fills = source?.fillsWidth == true && width < Self.noLimit
        let size = CGSize(
            width: fills ? width : min(max(used.width.rounded(.up) + 1, Self.leastWidth), width), height: used.height,
        )
        sizes[width] = size
        return size
    }

    private var prompt: String {
        source?.prompt ?? ""
    }

    private func lay(_ text: String, _ style: Style?, within width: CGFloat) -> CGSize {
        guard let style, let textContainer, let layoutManager else { return .zero }
        self.style = style
        textContainer.widthTracksTextView = false
        textContainer.size = CGSize(width: width, height: Self.noLimit)
        textStorage?.setAttributedString(NSAttributedString(string: text, attributes: style.attributes))
        layoutManager.ensureLayout(for: textContainer)
        let used = layoutManager.usedRect(for: textContainer)
        return CGSize(width: used.width, height: max(used.height, style.lineHeight))
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard string.isEmpty, let style, let painter = Self.ruler.layoutManager else { return }
        _ = Self.ruler.lay(prompt, style, within: bounds.width)
        let whole = NSRange(location: 0, length: (prompt as NSString).length)
        Self.ruler.textStorage?.addAttribute(.foregroundColor, value: style.promptInk, range: whole)
        painter.drawGlyphs(forGlyphRange: painter.glyphRange(forCharacterRange: whole, actualCharacterRange: nil), at: .zero)
    }

    private var isFirstResponder: Bool {
        window?.firstResponder === self
    }

    fileprivate func followFocus() {
        guard source?.isInUse != isFirstResponder else { return }
        DispatchQueue.main.async { [self] in
            guard let source, let window else { return }
            let isWanted = source.text.resume.focus == source.field
            if isWanted, !isFirstResponder {
                window.makeFirstResponder(self)
                placeCaret()
            } else if !isWanted, isFirstResponder {
                window.makeFirstResponder(nil)
            }
        }
    }

    private func placeCaret() {
        if source?.field.place == .properties {
            selectAll(nil)
        } else {
            setSelectedRange(NSRange(location: (string as NSString).length, length: 0))
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        followFocus()
    }

    override var acceptsFirstResponder: Bool {
        NSApplication.shared.currentEvent?.type != .rightMouseDown && super.acceptsFirstResponder
    }

    override func becomeFirstResponder() -> Bool {
        guard super.becomeFirstResponder() else { return false }
        if let source {
            source.text.resume.focus = source.field
        }
        return true
    }

    override func resignFirstResponder() -> Bool {
        setSelectedRange(NSRange(location: selectedRange().location, length: 0))
        guard super.resignFirstResponder() else { return false }
        if let source, source.text.resume.focus == source.field {
            source.text.resume.focus = nil
        }
        return true
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        isFirstResponder ? super.menu(for: event) : nil
    }

    override func didChangeText() {
        super.didChangeText()
        sizes = [:]
        invalidateIntrinsicContentSize()
        source?.text.write(string)
    }

    override func insertNewline(_ sender: Any?) {
        guard let source, source.text.resume.continueAfter(source.field) else {
            insertTab(sender)
            return
        }
    }

    override func insertTab(_: Any?) {
        window?.selectNextKeyView(self)
        (window?.firstResponder as? EditableTextView)?.placeCaret()
    }

    override func insertBacktab(_: Any?) {
        window?.selectPreviousKeyView(self)
        (window?.firstResponder as? EditableTextView)?.placeCaret()
    }

    override func cancelOperation(_: Any?) {
        window?.makeFirstResponder(nil)
    }
}

extension EditableTextView: NSTextViewDelegate {
    func undoManager(for _: NSTextView) -> UndoManager? {
        edits
    }

    func textView(_: NSTextView, shouldChangeTextIn range: NSRange, replacementString: String?) -> Bool {
        guard let source, let replacement = replacementString else { return true }
        if !source.hasLines, replacement.contains(where: \.isNewline) {
            let words = replacement.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
            insertText(words.joined(separator: " "), replacementRange: range)
            return false
        }
        return source.accepts((string as NSString).replacingCharacters(in: range, with: replacement))
    }
}

extension EditableTextView: @preconcurrency NSLayoutManagerDelegate {
    func layoutManager(
        _: NSLayoutManager, shouldSetLineFragmentRect _: UnsafeMutablePointer<NSRect>,
        lineFragmentUsedRect _: UnsafeMutablePointer<NSRect>, baselineOffset: UnsafeMutablePointer<CGFloat>,
        in _: NSTextContainer, forGlyphRange _: NSRange,
    ) -> Bool {
        baselineOffset.pointee = style?.baseline ?? baselineOffset.pointee
        return true
    }
}
