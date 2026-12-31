import AppKit
import KalicoCore
import SwiftUI

struct EditableText: NSViewRepresentable {
    struct Halo: Equatable {
        static let ring: CGFloat = 2
        static let radius: CGFloat = 6

        let margins: CGSize

        var inset: CGSize {
            CGSize(width: margins.width + Self.ring, height: margins.height + Self.ring)
        }
    }

    let title: String
    let field: ResumeField
    let text: ResumePart<String>
    var prompt = ""
    var lettering = Lettering.body
    var weight: Font.Weight?
    var ink = Ink.text
    var halo: Halo?
    var fillsWidth = false
    var hasLines = false
    var hasCommands = false
    var accepts: (String) -> Bool = { _ in true }

    func makeNSView(context _: Context) -> EditableTextView {
        .make()
    }

    func updateNSView(_ view: EditableTextView, context: Context) {
        if view.source?.prompt != prompt {
            view.forgetPrompt()
        }
        view.source = self
        view.style = style(in: context.environment)
        view.show(text.value)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: EditableTextView, context _: Context) -> CGSize? {
        nsView.size(within: proposal.width)
    }

    private func style(in environment: EnvironmentValues) -> EditableTextView.Style {
        let scale = environment.textScale
        let font = lettering.font(scale: scale, weight: weight).resolve(in: environment.fontResolutionContext)
        let color = { (ink: Ink) in NSColor(ink.resolve(in: environment)) }
        return EditableTextView.Style(
            font: font.ctFont as NSFont, lineHeight: lettering.lineHeight * scale, baseline: lettering.baseline * scale,
            tracking: lettering.tracking * lettering.size * scale, halo: halo, ink: color(ink),
            promptInk: color(.textMuted), light: color(.card), accent: color(.accentText),
        )
    }
}

struct TextFocus: NSViewRepresentable {
    let resume: ResumeModel
    let field: ResumeField?

    func makeNSView(context _: Context) -> NSView {
        NSView()
    }

    func updateNSView(_ view: NSView, context _: Context) {
        DispatchQueue.main.async {
            guard resume.focus == field, let window = view.window else { return }
            let current = window.firstResponder as? EditableTextView
            if let field, current?.field != field {
                window.contentView?.firstText(of: field)?.takeFocus()
            } else if field == nil, current != nil {
                window.makeFirstResponder(nil)
            }
        }
    }
}

extension NSView {
    fileprivate func firstText(of field: ResumeField) -> EditableTextView? {
        if let text = self as? EditableTextView {
            return text.field == field ? text : nil
        }
        return subviews.lazy.compactMap { $0.firstText(of: field) }.first
    }
}

final class EditableTextView: NSTextView, TabStop {
    struct Style: Equatable {
        let font: NSFont
        let lineHeight: CGFloat
        let baseline: CGFloat
        let tracking: CGFloat
        let halo: EditableText.Halo?
        let ink: NSColor
        let promptInk: NSColor
        let light: NSColor
        let accent: NSColor

        var attributes: [NSAttributedString.Key: Any] {
            let paragraph = NSMutableParagraphStyle()
            paragraph.minimumLineHeight = lineHeight
            paragraph.maximumLineHeight = lineHeight
            return [.font: font, .foregroundColor: ink, .kern: tracking, .paragraphStyle: paragraph]
        }

        var inset: CGSize {
            halo?.inset ?? .zero
        }
    }

    private static let margin: CGFloat = 16
    private static let leastWidth: CGFloat = 24
    private static let noLimit: CGFloat = 100_000
    private static let ruler = make()

    fileprivate var source: EditableText?
    private let edits = UndoManager()
    private lazy var hoverArea = NSTrackingArea(
        rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self,
    )
    private var sizes: [CGFloat: CGSize] = [:]
    private var isResizing = false
    private var isHovered = false {
        didSet { needsDisplay = true }
    }

    fileprivate var style: Style? {
        didSet {
            guard let style, style != oldValue else { return }
            sizes = [:]
            typingAttributes = style.attributes
            defaultParagraphStyle = style.attributes[.paragraphStyle] as? NSParagraphStyle
            insertionPointColor = style.accent
            textContainerInset = style.inset
            textStorage?.setAttributes(style.attributes, range: NSRange(location: 0, length: textStorage?.length ?? 0))
            needsDisplay = true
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
        view.textContainer?.lineFragmentPadding = 0
        view.setAccessibilityEnabled(true)
        return view
    }

    var field: ResumeField? {
        source?.field
    }

    private var isInUse: Bool {
        window?.firstResponder === self
    }

    fileprivate func show(_ text: String) {
        guard string != text, !hasMarkedText(), !(isInUse && source?.text.isWritten(as: string) == true) else { return }
        let selection = selectedRange().location
        textStorage?.setAttributedString(NSAttributedString(string: text, attributes: style?.attributes))
        setSelectedRange(NSRange(location: min(selection, (text as NSString).length), length: 0))
        edits.removeAllActions()
        sizes = [:]
    }

    fileprivate func size(within proposed: CGFloat?) -> CGSize {
        guard let style, let source else { return .zero }
        let inset = style.inset
        let width = (proposed ?? .infinity) - 2 * inset.width
        if source.fillsWidth, width <= Self.leastWidth || width >= Self.noLimit {
            return CGSize(width: proposed ?? Self.leastWidth, height: style.lineHeight + 2 * inset.height)
        }
        let box = box(within: min(max(width, Self.leastWidth), Self.noLimit))
        return CGSize(
            width: (source.fillsWidth ? width : box.width) + 2 * inset.width, height: box.height + 2 * inset.height,
        )
    }

    private func box(within width: CGFloat) -> CGSize {
        if let known = sizes[width] {
            return known
        }
        let used = Self.ruler.lay(string.isEmpty ? prompt : string, style, within: width)
        let size = CGSize(width: min(max(used.width.rounded(.up) + 1, Self.leastWidth), width), height: used.height)
        sizes[width] = size
        return size
    }

    private var prompt: String {
        source?.prompt ?? ""
    }

    fileprivate func forgetPrompt() {
        sizes = [:]
        needsDisplay = true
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
        drawHalo()
        super.draw(dirtyRect)
        guard string.isEmpty, let style, let painter = Self.ruler.layoutManager else { return }
        _ = Self.ruler.lay(prompt, style, within: bounds.width - 2 * style.inset.width)
        Self.ruler.textColor = style.promptInk
        painter.drawGlyphs(forGlyphRange: NSRange(location: 0, length: painter.numberOfGlyphs), at: textContainerOrigin)
    }

    private func drawHalo() {
        guard let style, style.halo != nil, isInUse || isHovered else { return }
        let (ring, radius) = (EditableText.Halo.ring, EditableText.Halo.radius)
        style.light.setFill()
        NSBezierPath(roundedRect: bounds.insetBy(dx: ring, dy: ring), xRadius: radius, yRadius: radius).fill()
        if isInUse {
            let edge = NSBezierPath(
                roundedRect: bounds.insetBy(dx: ring / 2, dy: ring / 2), xRadius: radius + ring / 2,
                yRadius: radius + ring / 2,
            )
            edge.lineWidth = ring
            style.accent.setStroke()
            edge.stroke()
        }
    }

    override func setFrameSize(_ size: NSSize) {
        let old = frame.size
        isResizing = true
        super.setFrameSize(size)
        isResizing = false
        if isInUse, frame.size != old {
            scrollRangeToVisible(selectedRange())
        }
    }

    override func scrollToVisible(_ rect: NSRect) -> Bool {
        isInUse && !isResizing && super.scrollToVisible(rect.insetBy(dx: 0, dy: -Self.margin))
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        guard !trackingAreas.contains(hoverArea) else { return }
        addTrackingArea(hoverArea)
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        if event.trackingArea === hoverArea {
            isHovered = true
        }
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        if event.trackingArea === hoverArea {
            isHovered = false
        }
    }

    fileprivate func takeFocus() {
        window?.makeFirstResponder(self)
        placeCaret()
    }

    func placeCaret() {
        if field?.place == .properties {
            selectAll(nil)
            _ = scrollToVisible(bounds)
        } else {
            setSelectedRange(NSRange(location: (string as NSString).length, length: 0))
        }
    }

    override func mouseDown(with event: NSEvent) {
        super.mouseDown(with: event)
        if isInUse {
            source?.text.resume.focus = field
        }
    }

    override var acceptsFirstResponder: Bool {
        !isMenuClickGoingDown && super.acceptsFirstResponder
    }

    private var isMenuClickGoingDown: Bool {
        guard let event = NSApplication.shared.currentEvent else { return false }
        return event.type == .rightMouseDown || event.type == .leftMouseDown && event.modifierFlags.contains(.control)
    }

    override func becomeFirstResponder() -> Bool {
        guard super.becomeFirstResponder() else { return false }
        needsDisplay = true
        if !isMouseGoingDown {
            source?.text.resume.focus = field
        }
        return true
    }

    override func resignFirstResponder() -> Bool {
        setSelectedRange(NSRange(location: selectedRange().location, length: 0))
        guard super.resignFirstResponder() else { return false }
        needsDisplay = true
        if isMouseGoingDown {
            DispatchQueue.main.async { [self] in
                if !(window?.firstResponder is EditableTextView) {
                    leaveField()
                }
            }
        } else {
            leaveField()
        }
        source.map { show($0.text.current) }
        return true
    }

    private var isMouseGoingDown: Bool {
        NSApplication.shared.currentEvent?.type == .leftMouseDown
    }

    private func leaveField() {
        if let source, source.text.resume.focus == source.field {
            source.text.resume.focus = nil
        }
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
        moveOn(by: 1)
    }

    override func insertBacktab(_: Any?) {
        moveOn(by: -1)
    }

    override func cancelOperation(_: Any?) {
        window?.makeFirstResponder(nil)
    }

    private var commands: [(command: ItemCommand, act: () -> Void)] {
        guard let source, source.hasCommands, let item = source.field.item else { return [] }
        let resume = source.text.resume
        return ItemCommand.allCases.map { command in (command, { command.perform(on: item, in: resume) }) }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        guard !isInUse else { return super.menu(for: event) }
        guard !commands.isEmpty else { return nil }
        let menu = NSMenu()
        menu.items = commands.map(CommandItem.init)
        return menu
    }

    override func accessibilityLabel() -> String? {
        source?.title
    }

    override func accessibilityPlaceholderValue() -> String? {
        source?.prompt
    }

    override func accessibilityCustomActions() -> [NSAccessibilityCustomAction]? {
        commands.map { command, act in
            NSAccessibilityCustomAction(name: command.title) {
                act()
                return true
            }
        }
    }

    private final class CommandItem: NSMenuItem {
        private let act: () -> Void

        init(_ command: ItemCommand, act: @escaping () -> Void) {
            self.act = act
            super.init(title: command.title, action: #selector(run), keyEquivalent: String(command.key.character))
            keyEquivalentModifierMask = [.control, .command]
            target = self
        }

        @available(*, unavailable)
        required init(coder _: NSCoder) {
            fatalError("init(coder:) is not used")
        }

        @objc private func run() {
            act()
        }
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
