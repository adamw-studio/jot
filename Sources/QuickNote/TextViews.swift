import AppKit
import SwiftUI

// MARK: - Shared text view

/// Draws selection (and code backgrounds) as rounded rectangles that hug the text: the
/// paragraph's line spacing is left out, so a highlight sits evenly around its line instead of
/// hanging below it. Used by the note title and body.
final class NoteLayoutManager: NSLayoutManager {
    /// Quote paragraphs get a thin bar down their left edge.
    /// Tables are drawn first, so the selection highlight sits on top of their fills.
    override func drawBackground(forGlyphRange glyphsToShow: NSRange, at origin: NSPoint) {
        guard let storage = textStorage, storage.length > 0 else {
            return super.drawBackground(forGlyphRange: glyphsToShow, at: origin)
        }
        let characters = characterRange(forGlyphRange: glyphsToShow, actualGlyphRange: nil)
        drawTables(forCharacterRange: characters, at: origin)
        drawKeyChips(forCharacterRange: characters, at: origin)
        super.drawBackground(forGlyphRange: glyphsToShow, at: origin)
        storage.enumerateAttribute(.qnBlock, in: characters) { value, range, _ in
            guard value as? String == BlockKind.quote.rawValue else { return }
            NSTokens.textTertiary.setFill()
            let glyphs = glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            enumerateLineFragments(forGlyphRange: glyphs) { rect, _, _, _, _ in
                NSRect(x: origin.x + rect.minX, y: origin.y + rect.minY, width: 2,
                       height: rect.height - Tokens.bodyLineSpacing).fill()
            }
        }
    }

    /// Shortcuts marked by `RichStyle` (`qnKeys`) sit on a key chip: 6pt either side of the
    /// keys, 20pt tall (16pt line + 2pt padding) centred on the keys' capitals, 6pt corners.
    private func drawKeyChips(forCharacterRange characters: NSRange, at origin: NSPoint) {
        guard let storage = textStorage, let container = textContainers.first else { return }
        let font = TypeScale.bodyMedium.nsFont()   // RichStyle.keyChipFont
        storage.enumerateAttribute(.qnKeys, in: characters) { value, range, _ in
            guard let name = value as? String else { return }
            let glyphs = glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            (KeyColor(rawValue: name) ?? .grey).fillColor.setFill()
            enumerateLineFragments(forGlyphRange: glyphs) { fragment, _, _, lineGlyphs, _ in
                let part = NSIntersectionRange(lineGlyphs, glyphs)
                guard part.length > 0 else { return }
                let bounds = self.boundingRect(forGlyphRange: part, in: container)
                let baseline = fragment.minY + self.location(forGlyphAt: part.location).y
                // The bounds include the extra space kerned in after the last key.
                let width = max(bounds.width - (NSMaxRange(part) == NSMaxRange(glyphs) ? RichStyle.keyChipGap : 0), 1)
                let middle = baseline - font.capHeight / 2
                let chip = NSRect(x: origin.x + bounds.minX - 6, y: origin.y + middle - 10, width: width + 12, height: 20)
                NSBezierPath(roundedRect: chip, xRadius: 6, yRadius: 6).fill()
            }
        }
    }

    /// Draws the highlight one line at a time, each a rounded rectangle that hugs that line's
    /// words. AppKit's rectangles can't be used as they are: for a selection over several lines
    /// it merges the middle lines into one tall rectangle (and runs line ends out to the
    /// container's edge), so fitting each of those to "its" line put bands on random lines.
    override func fillBackgroundRectArray(_ rectArray: UnsafePointer<NSRect>, count rectCount: Int,
                                          forCharacterRange charRange: NSRange, color: NSColor) {
        guard let container = textContainers.first, charRange.length > 0 else { return }
        // Only lines AppKit asked for (it may draw part of a selection at a time).
        var asked = NSRect.null
        for i in 0..<rectCount { asked = asked.union(rectArray[i]) }
        let origin = firstTextView?.textContainerOrigin ?? .zero
        color.setFill()
        for rect in lineRects(forCharacterRange: charRange, in: container)
        where rect.offsetBy(dx: origin.x, dy: origin.y).intersects(asked) {
            let r = rect.offsetBy(dx: origin.x, dy: origin.y).insetBy(dx: -1, dy: 0)
            NSBezierPath(roundedRect: r, xRadius: 3, yRadius: 3).fill()
        }
    }

    /// For each line `charRange` touches, the rectangle around its part of the range, in
    /// container coordinates: as wide as those characters, and from the tallest font's ascender
    /// to its descender around the line's baseline. Space AppKit adds to the line box (above
    /// headings, between lines) is left out, so the highlight sits evenly on the words. A line
    /// whose only selected character is its newline gets a narrow sliver, as in other editors.
    func lineRects(forCharacterRange charRange: NSRange, in container: NSTextContainer) -> [NSRect] {
        guard let storage = textStorage, storage.length > 0 else { return [] }
        let range = NSIntersectionRange(charRange, NSRange(location: 0, length: storage.length))
        guard range.length > 0 else { return [] }
        let glyphs = glyphRange(forCharacterRange: range, actualCharacterRange: nil)
        let string = storage.string as NSString
        var rects: [NSRect] = []
        enumerateLineFragments(forGlyphRange: glyphs) { fragment, _, _, lineGlyphs, _ in
            let part = NSIntersectionRange(lineGlyphs, glyphs)
            guard part.length > 0 else { return }
            let characters = self.characterRange(forGlyphRange: part, actualGlyphRange: nil)
            var ascender: CGFloat = 0, descender: CGFloat = 0
            storage.enumerateAttribute(.font, in: characters) { value, _, _ in
                guard let font = value as? NSFont else { return }
                ascender = max(ascender, font.ascender)
                descender = min(descender, font.descender)
            }
            if ascender == 0 { ascender = 12; descender = -4 }
            let baseline = fragment.minY + self.location(forGlyphAt: part.location).y

            // The newline's box can run to the container's edge: measure the words without it,
            // then add a short nub so a selected line end still shows.
            let last = string.character(at: NSMaxRange(characters) - 1)
            let endsWithNewline = last == 10 || last == 0x2028   // (U+2028: a line break in a table cell)
            var words = part
            if endsWithNewline { words.length -= 1 }
            var x: CGFloat, width: CGFloat
            if words.length > 0 {
                let bounds = self.boundingRect(forGlyphRange: words, in: container)
                x = bounds.minX
                width = bounds.width + (endsWithNewline ? 4 : 0)
            } else {
                x = self.location(forGlyphAt: part.location).x + fragment.minX
                width = 4
            }
            rects.append(NSRect(x: x, y: baseline - ascender - 1,
                                width: max(width, 1), height: ascender - descender + 2))
        }
        return rects
    }
}

/// A TextKit 1 text view built on `NoteLayoutManager` (TextKit 1 so the layout manager, and
/// with it the selection drawing, is ours from the start).
class NoteTextView: NSTextView {
    required override init(frame: NSRect, textContainer: NSTextContainer?) {
        super.init(frame: frame, textContainer: textContainer)
    }

    required init?(coder: NSCoder) { super.init(coder: coder) }

    /// The text cursor, centred on the letters it sits among: from just above capital height to
    /// just below the baseline, instead of AppKit's full line box (which includes descender
    /// space and line spacing, so the cursor hung low).
    override func drawInsertionPoint(in rect: NSRect, color: NSColor, turnedOn flag: Bool) {
        // Erasing (blink-off, or the cursor moving away): AppKit passes the old cursor's line box.
        // Clear all of it. The cursor drawn there may belong to a selection that has since moved,
        // so its slimmer rect can't be worked out again from the current selection; doing that
        // left ghost cursors behind in empty space.
        guard flag else { return super.drawInsertionPoint(in: rect, color: color, turnedOn: false) }
        super.drawInsertionPoint(in: caretRect(for: rect), color: NSTokens.text, turnedOn: true)
    }

    func caretRect(for rect: NSRect) -> NSRect {
        guard let layout = layoutManager, let storage = textStorage, let container = textContainer else { return rect }
        let index = selectedRange().location
        let length = storage.length
        // The font the cursor sits in: the character before it, else the one after, else typing attributes.
        var font = typingAttributes[.font] as? NSFont ?? NSFont.systemFont(ofSize: NSFont.systemFontSize)
        let fontIndex = index > 0 ? index - 1 : index
        if length > 0, fontIndex < length, (string as NSString).character(at: fontIndex) != 10 {
            font = storage.attribute(.font, at: fontIndex, effectiveRange: nil) as? NSFont ?? font
        }
        // Baseline of the cursor's line (an empty last line has no glyphs: use the line box top).
        var baseline = rect.minY + font.ascender
        let onEmptyLastLine = index == length && (length == 0 || (string as NSString).character(at: length - 1) == 10)
        if !onEmptyLastLine, layout.numberOfGlyphs > 0 {
            // The line the cursor is drawn on, found from the rect itself: at the end of a wrapped
            // line the selection index belongs to the next line, and measuring that one put the
            // cursor's top below its bottom (a 1pt, invisible cursor).
            let origin = textContainerOrigin
            let glyph = layout.glyphIndex(for: NSPoint(x: rect.midX - origin.x, y: rect.midY - origin.y), in: container)
            let fragment = layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            // An empty line (a blank paragraph, an empty table cell) holds only its newline, whose
            // reported location is the bottom of the line box, not the baseline: the cursor sank
            // to the bottom there. Use the font's own baseline in the line instead.
            let empty = layout.lineFragmentUsedRect(forGlyphAt: glyph, effectiveRange: nil).width == 0
            let offset = empty ? layout.defaultBaselineOffset(for: font) : layout.location(forGlyphAt: glyph).y
            baseline = fragment.minY + offset + textContainerOrigin.y
        }
        let top = max(baseline - font.capHeight - font.pointSize * 0.2, rect.minY)
        let bottom = min(baseline + font.pointSize * 0.22, rect.maxY)
        return NSRect(x: rect.minX, y: top, width: rect.width, height: max(bottom - top, 1))
    }

    static func make() -> Self {
        let storage = NSTextStorage()
        let layout = NoteLayoutManager()
        storage.addLayoutManager(layout)
        let container = NSTextContainer(size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        container.lineFragmentPadding = 0
        layout.addTextContainer(container)
        let view = Self(frame: .zero, textContainer: container)
        view.isRichText = false
        view.allowsUndo = true
        view.drawsBackground = false
        view.textContainerInset = .zero
        view.isVerticallyResizable = true
        view.isHorizontallyResizable = false
        view.autoresizingMask = [.width]
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.isAutomaticTextReplacementEnabled = false
        view.smartInsertDeleteEnabled = false
        view.insertionPointColor = NSTokens.text
        return view
    }
}

// MARK: - Title

/// The note title: a single-line text view (heading/large) sharing the body's selection
/// drawing. Return or Tab moves on to the body via `onSubmit`.
struct TitleEditor: NSViewRepresentable {
    @Binding var text: String
    /// Showing the "Untitled" default (drawn in secondary grey).
    var isDefault: Bool
    /// Increment to put the cursor in the title, at the end.
    var focusRequest: Int
    var onSubmit: () -> Void

    static let font = TypeScale.headingLarge.nsFont()   // heading/large, SF Pro Display

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NoteTextView {
        let view = NoteTextView.make()
        view.delegate = context.coordinator
        view.isVerticallyResizable = false   // SwiftUI sizes the title (32pt)
        view.textContainer?.maximumNumberOfLines = 1
        view.textContainer?.lineBreakMode = .byTruncatingTail
        view.textContainerInset = NSSize(width: 0, height: 2)
        view.string = text
        context.coordinator.view = view
        context.coordinator.lastFocusRequest = focusRequest
        Self.style(view, isDefault: isDefault)
        return view
    }

    func updateNSView(_ view: NoteTextView, context: Context) {
        context.coordinator.parent = self
        if view.string != text, !view.hasMarkedText() {
            let wasEditing = view.window?.firstResponder === view
            view.string = text
            if wasEditing { view.setSelectedRange(NSRange(location: (text as NSString).length, length: 0)) }
        }
        Self.style(view, isDefault: isDefault)
        if focusRequest != context.coordinator.lastFocusRequest {
            context.coordinator.lastFocusRequest = focusRequest
            DispatchQueue.main.async {
                FieldEditingDismissal.allowFocus()
                view.window?.makeFirstResponder(view)
                view.setSelectedRange(NSRange(location: (view.string as NSString).length, length: 0))
            }
        }
    }

    private static func style(_ view: NSTextView, isDefault: Bool) {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font, .kern: TypeScale.headingLarge.kern,
            .foregroundColor: isDefault ? NSTokens.textSecondary : NSTokens.text,
        ]
        view.typingAttributes = attributes
        if let storage = view.textStorage, storage.length > 0 {
            storage.setAttributes(attributes, range: NSRange(location: 0, length: storage.length))
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: TitleEditor
        weak var view: NoteTextView?
        var lastFocusRequest = 0

        init(_ parent: TitleEditor) { self.parent = parent }

        func textDidChange(_ notification: Notification) {
            guard let view else { return }
            var value = view.string
            if value.contains(where: \.isNewline) {   // pasted text: keep the title on one line
                value = value.components(separatedBy: .newlines).joined(separator: " ")
                view.string = value
            }
            if parent.text != value { parent.text = value }
        }

        func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            if selector == #selector(NSResponder.insertNewline(_:)) || selector == #selector(NSResponder.insertTab(_:)) {
                parent.onSubmit()
                return true
            }
            return false
        }
    }
}

// MARK: - Body

/// The note body: a rich-text editor (bold, italic, strikethrough, code; headings, lists,
/// checklists, quotes). It reads and writes the note as Markdown, so formatting symbols never
/// appear while editing. Selecting text reports where the selection is, for the format bar.
struct RichTextEditor: NSViewRepresentable {
    @Binding var text: String
    /// Increment to put the cursor in the editor (at the end of the text).
    var focusRequest: Int
    var formatter: RichFormatter
    /// Where the current selection is, in this view's coordinates (nil when nothing is selected).
    @Binding var selectionRect: CGRect?
    /// Room above the text for the header drawn over it; the text scrolls up into it.
    var topInset: CGFloat = 0
    /// Room below the last line, so a band drawn over the bottom edge doesn't cover it at the end.
    var bottomInset: CGFloat = 0
    /// False shows the note read-only (still selectable), as in Recently Deleted.
    var editable = true

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let textView = RichTextView.make()
        textView.isRichText = true
        textView.isEditable = editable
        textView.importsGraphics = false
        textView.delegate = context.coordinator
        textView.textStorage?.delegate = context.coordinator
        textView.formatter = formatter
        formatter.textView = textView
        context.coordinator.textView = textView
        context.coordinator.load(text)
        // Made with a zero frame, the text view's max size is zero too, so it never grows taller
        // than that: long notes drew past its bottom edge but the scroll view had nothing to
        // scroll. Let it grow with its text.
        textView.minSize = .zero
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)

        let scrollView = NSScrollView()
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        scrollView.borderType = .noBorder
        scrollView.documentView = textView
        Self.applyInsets(top: topInset, bottom: bottomInset, to: scrollView)
        scrollView.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(
            context.coordinator, selector: #selector(Coordinator.scrolled),
            name: NSView.boundsDidChangeNotification, object: scrollView.contentView
        )
        context.coordinator.lastFocusRequest = focusRequest
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        if scrollView.contentInsets.top != topInset || scrollView.contentInsets.bottom != bottomInset {
            Self.applyInsets(top: topInset, bottom: bottomInset, to: scrollView)
        }
        guard let textView = context.coordinator.textView else { return }
        formatter.textView = textView
        textView.formatter = formatter
        if text != context.coordinator.lastText, !textView.hasMarkedText() {
            context.coordinator.load(text)   // changed from outside (undo of a delete, quick capture…)
        }
        if focusRequest != context.coordinator.lastFocusRequest {
            context.coordinator.lastFocusRequest = focusRequest
            DispatchQueue.main.async {
                FieldEditingDismissal.allowFocus()
                textView.window?.makeFirstResponder(textView)
                textView.setSelectedRange(NSRange(location: (textView.string as NSString).length, length: 0))
            }
        }
    }

    /// Starts the text `top` below the top (scrolled to the very top), leaves `bottom` below the
    /// last line, and keeps the scroller out of both bands.
    private static func applyInsets(top: CGFloat, bottom: CGFloat, to scrollView: NSScrollView) {
        scrollView.automaticallyAdjustsContentInsets = false
        scrollView.contentInsets = NSEdgeInsets(top: top, left: 0, bottom: bottom, right: 0)
        scrollView.scrollerInsets = NSEdgeInsets(top: top, left: 0, bottom: bottom, right: 0)
        scrollView.contentView.scroll(to: NSPoint(x: 0, y: -top))
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate, NSTextStorageDelegate {
        var parent: RichTextEditor
        weak var textView: RichTextView?
        var lastFocusRequest = 0
        /// The Markdown last loaded or saved, to tell outside changes from our own.
        var lastText = ""

        init(_ parent: RichTextEditor) { self.parent = parent }

        func load(_ markdown: String) {
            guard let textView, let storage = textView.textStorage else { return }
            lastText = markdown
            storage.setAttributedString(RichMarkdown.parse(markdown))   // styled by the storage delegate's render
            textView.typingAttributes = RichStyle.typingAttributes(
                for: RichDocument.block(at: storage.length - 1, in: storage))
        }

        func textDidChange(_ notification: Notification) {
            textView?.tableHandles?.refresh()
            guard let storage = textView?.textStorage else { return }
            let markdown = RichMarkdown.serialize(storage)
            lastText = markdown
            if parent.text != markdown { parent.text = markdown }
            parent.formatter.refresh()
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            if let textView { TableEditing.fixTypingAttributes(in: textView) }
            reportSelection()
            parent.formatter.refresh()
        }

        func textDidEndEditing(_ notification: Notification) { setSelectionRect(nil) }
        @objc func scrolled() { reportSelection() }

        /// The selection's bounding box in the scroll view's visible coordinates (top-left origin).
        func reportSelection() {
            guard let textView, let layout = textView.layoutManager, let container = textView.textContainer,
                  let clip = textView.enclosingScrollView?.contentView,
                  textView.window?.firstResponder === textView
            else { return setSelectionRect(nil) }
            let range = textView.selectedRange()
            // While Jot's right-click menu is open, it's the only thing showing.
            guard !EditorContextMenu.isOpen else { return setSelectionRect(nil) }
            guard range.length > 0, let noteLayout = layout as? NoteLayoutManager else { return setSelectionRect(nil) }
            // The highlighted lines as drawn (not AppKit's line boxes, which run to the edge).
            let origin = textView.textContainerOrigin
            let rect = noteLayout.lineRects(forCharacterRange: range, in: container)
                .reduce(NSRect.null) { $0.union($1) }
                .offsetBy(dx: origin.x, dy: origin.y)
            guard !rect.isNull else { return setSelectionRect(nil) }
            // In the scroll view's own frame, top-left origin (what SwiftUI lays the bar out in).
            guard let scrollView = clip.enclosingScrollView else { return setSelectionRect(nil) }
            var visible = textView.convert(rect, to: scrollView)
            if !scrollView.isFlipped { visible.origin.y = scrollView.bounds.height - visible.maxY }
            // Only the part between the header and footer bands counts: text scrolled under them
            // is hidden, so the format bar follows what's on screen and leaves when none of the
            // selection is.
            let insets = scrollView.contentInsets
            let textArea = NSRect(x: -CGFloat.greatestFiniteMagnitude / 2, y: insets.top,
                                  width: .greatestFiniteMagnitude,
                                  height: max(scrollView.bounds.height - insets.top - insets.bottom, 0))
            let shown = visible.intersection(textArea)
            setSelectionRect(shown.isNull || shown.height < 1 ? nil : shown)
        }

        private func setSelectionRect(_ rect: CGRect?) {
            if parent.selectionRect != rect { parent.selectionRect = rect }
        }

        nonisolated func textStorage(_ textStorage: NSTextStorage, didProcessEditing editedMask: NSTextStorageEditActions,
                                     range editedRange: NSRange, changeInLength delta: Int) {
            MainActor.assumeIsolated { RichStyle.render(textStorage, editedRange: editedRange) }
        }

        func textView(_ textView: NSTextView, shouldChangeTextIn range: NSRange, replacementString: String?) -> Bool {
            TableEditing.allowChange(in: range, replacement: replacementString, textView: textView)
        }

        func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            if let handled = TableEditing.command(selector, in: textView) { return handled }
            return switch selector {
            case #selector(NSResponder.insertNewline(_:)): RichEditing.newline(in: textView)
            case #selector(NSResponder.deleteBackward(_:)): RichEditing.backspace(in: textView)
            default: false
            }
        }
    }
}

/// The body's text view: click-to-tick checkboxes and the formatting shortcuts.
final class RichTextView: NoteTextView {
    weak var formatter: RichFormatter?
    /// Row, column and table handles shown over the table under the pointer.
    private(set) var tableHandles: TableHandles?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil, tableHandles == nil, isEditable { tableHandles = TableHandles(textView: self) }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let area = trackingAreas.first(where: { $0.userInfo?["tables"] != nil }) { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                                       owner: self, userInfo: ["tables": true]))
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        let point = convert(event.locationInWindow, from: nil)
        tableHandles?.update(at: point)
        // Over a table handle the pointer is a hand, whatever the text under it.
        if subviews.contains(where: { $0 is TableHandleView && !$0.isHidden && $0.frame.contains(point) }) {
            NSCursor.pointingHand.set()
        }
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        // Leaving onto a handle (a subview) still counts as being over the table.
        let point = convert(event.locationInWindow, from: nil)
        if !(subviews.contains { $0 is TableHandleView && !$0.isHidden && $0.frame.insetBy(dx: -2, dy: -2).contains(point) }) {
            tableHandles?.hide()
        }
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        // Text scrolled up under the header is hidden: a click on the header's empty space
        // shouldn't put the cursor there.
        if let scrollView = enclosingScrollView,
           point.y < scrollView.contentView.bounds.minY + scrollView.contentInsets.top {
            window?.makeFirstResponder(nil)
            return
        }
        if event.modifierFlags.contains(.control), isEditable {   // Control-click: same as a right-click
            return EditorContextMenu.open(for: event, in: self)
        }
        if RichEditing.toggleCheckbox(at: point, in: self) { return }
        super.mouseDown(with: event)
    }

    /// Right-click opens Jot's own menu (and only that: no format bar over it).
    override func rightMouseDown(with event: NSEvent) {
        guard isEditable else { return super.rightMouseDown(with: event) }
        EditorContextMenu.open(for: event, in: self)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        isEditable ? nil : super.menu(for: event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard window?.firstResponder === self, isEditable, let formatter else { return super.performKeyEquivalent(with: event) }
        let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([.capsLock, .numericPad, .function])
        let key = event.charactersIgnoringModifiers?.lowercased() ?? ""
        switch (mods, key) {
        case ([.command], "b"): formatter.toggle(.bold)
        case ([.command], "i"): formatter.toggle(.italic)
        case ([.command], "e"): formatter.toggle(.code)
        case ([.command, .shift], "x"): formatter.toggle(.strikethrough)
        case ([.command, .shift], "k"): formatter.toggle(.key)
        case ([.command, .option], "0"): formatter.setBlock(.text)
        case ([.command, .option], "1"): formatter.setBlock(.heading1)
        case ([.command, .option], "2"): formatter.setBlock(.heading2)
        case ([.command, .option], "3"): formatter.setBlock(.heading3)
        case ([.command, .shift], "7"), ([.command, .shift], "&"): formatter.setBlock(.numbered)
        case ([.command, .shift], "8"), ([.command, .shift], "*"): formatter.setBlock(.bullet)
        default: return super.performKeyEquivalent(with: event)
        }
        return true
    }
}

// MARK: - Editing behaviour

@MainActor
enum RichEditing {
    /// Return: continue a list (next bullet/number/checkbox), end it on an empty item, and start
    /// plain text after a heading. Returns true when handled.
    static func newline(in textView: NSTextView) -> Bool {
        guard let storage = textView.textStorage else { return false }
        let selection = textView.selectedRange()
        guard selection.length == 0 else { return false }
        let s = storage.string as NSString
        let paragraph = RichDocument.paragraphs(in: s, touching: selection).first ?? selection
        let block = RichDocument.block(at: paragraph.location, in: storage)
        let text = s.substring(with: paragraph) as NSString
        let prefixLength = RichDocument.prefixLength(of: text, block: block)
        let content = text.substring(from: prefixLength).trimmingCharacters(in: .whitespaces)

        switch block {
        case .text, .table:
            return false
        case .heading1, .heading2, .heading3:
            insert("\n", then: nil, block: .text, in: textView, at: selection)
            return true
        case .bullet, .numbered, .checklist, .quote:
            if content.isEmpty {
                setBlock(.text, paragraphs: [paragraph], in: textView)   // empty item: end the list
                return true
            }
            let next = RichDocument.prefix(for: block, number: RichDocument.number(in: text) + 1,
                                           attributes: RichStyle.typingAttributes(for: block))
            insert("\n", then: next, block: block, in: textView, at: selection)
            return true
        }
    }

    /// Backspace at the very start of a heading, list item or quote turns it back into text.
    static func backspace(in textView: NSTextView) -> Bool {
        guard let storage = textView.textStorage else { return false }
        let selection = textView.selectedRange()
        guard selection.length == 0 else { return false }
        let s = storage.string as NSString
        guard let paragraph = RichDocument.paragraphs(in: s, touching: selection).first else { return false }
        let block = RichDocument.block(at: paragraph.location, in: storage)
        guard block != .text else { return false }
        let prefixLength = RichDocument.prefixLength(of: s.substring(with: paragraph) as NSString, block: block)
        guard selection.location == paragraph.location + prefixLength else { return false }
        setBlock(.text, paragraphs: [paragraph], in: textView)
        return true
    }

    private static func insert(_ string: String, then prefix: NSAttributedString?, block: BlockKind,
                               in textView: NSTextView, at range: NSRange) {
        let attributes = RichStyle.typingAttributes(for: block)
        let text = NSMutableAttributedString(string: string, attributes: attributes)
        if let prefix { text.append(prefix) }
        textView.insertText(text, replacementRange: range)
        textView.typingAttributes = attributes
    }

    /// Turns paragraphs into `kind`: swaps their list markers and sets the block type.
    /// Keeps the selection on the same text.
    static func setBlock(_ kind: BlockKind, paragraphs: [NSRange], in textView: NSTextView) {
        guard let storage = textView.textStorage, !paragraphs.isEmpty else { return }
        let selection = textView.selectedRange()
        textView.undoManager?.beginUndoGrouping()
        var delta = 0
        var firstDelta: Int?
        var number = 0
        for original in paragraphs {
            let paragraph = NSRange(location: original.location + delta, length: original.length)
            let s = storage.string as NSString
            let oldBlock = RichDocument.block(at: paragraph.location, in: storage)
            let oldPrefix = RichDocument.prefixLength(of: s.substring(with: paragraph) as NSString, block: oldBlock)
            number += 1
            let newPrefix = RichDocument.prefix(for: kind, number: number, attributes: RichStyle.typingAttributes(for: kind))
            let prefixRange = NSRange(location: paragraph.location, length: oldPrefix)
            if textView.shouldChangeText(in: prefixRange, replacementString: newPrefix.string) {
                storage.replaceCharacters(in: prefixRange, with: newPrefix)
                textView.didChangeText()
            }
            let change = newPrefix.length - oldPrefix
            if firstDelta == nil { firstDelta = change }
            var whole = NSRange(location: paragraph.location, length: paragraph.length + change)
            if NSMaxRange(whole) < storage.length { whole.length += 1 }   // the newline carries the type too
            if whole.length > 0, textView.shouldChangeText(in: whole, replacementString: nil) {
                storage.addAttribute(.qnBlock, value: kind.rawValue, range: whole)
                textView.didChangeText()
            }
            delta += change
        }
        textView.undoManager?.endUndoGrouping()
        textView.undoManager?.setActionName("Format")
        let start = max(selection.location + (firstDelta ?? 0), paragraphs[0].location + RichDocument.prefix(for: kind, number: 1).length)
        let end = max(NSMaxRange(selection) + delta, start)
        textView.setSelectedRange(NSRange(location: min(start, storage.length), length: min(end, storage.length) - min(start, storage.length)))
        if selection.length == 0 { textView.typingAttributes = RichStyle.typingAttributes(for: kind) }
    }

    /// Clicking a checkbox ticks or unticks it (undoable). The click is matched by line (the text
    /// view's own hit-testing) and by x within the box at the start of that line.
    static func toggleCheckbox(at point: NSPoint, in textView: NSTextView) -> Bool {
        guard textView.isEditable, let storage = textView.textStorage, storage.length > 0 else { return false }
        let s = storage.string as NSString
        let index = min(textView.characterIndexForInsertion(at: point), max(s.length - 1, 0))
        let paragraph = s.paragraphRange(for: NSRange(location: index, length: 0))
        guard paragraph.length > 0, RichDocument.block(at: paragraph.location, in: storage) == .checklist,
              let checked = RichDocument.isChecked(at: paragraph.location, in: storage) else { return false }
        let x = point.x - textView.textContainerOrigin.x
        guard x >= -3, x <= CheckboxCell(checked: checked).cellSize().width + 3 else { return false }
        let box = NSRange(location: paragraph.location, length: 1)
        let attributes = storage.attributes(at: box.location, effectiveRange: nil)
        let replacement = NSMutableAttributedString(attachment: CheckboxAttachment(checked: !checked))
        replacement.addAttributes(attributes.filter { $0.key != .attachment }, range: NSRange(location: 0, length: 1))
        guard textView.shouldChangeText(in: box, replacementString: replacement.string) else { return false }
        storage.replaceCharacters(in: box, with: replacement)
        textView.didChangeText()
        textView.undoManager?.setActionName(checked ? "Untick" : "Tick")
        return true
    }
}
