import AppKit
import SwiftUI

// MARK: - Shared text view

/// Draws selection (and code backgrounds) as rounded rectangles that hug the text: the
/// paragraph's line spacing is left out, so a highlight sits evenly around its line instead of
/// hanging below it. Used by the note title and body.
final class NoteLayoutManager: NSLayoutManager {
    /// Quote paragraphs get a thin bar down their left edge.
    override func drawBackground(forGlyphRange glyphsToShow: NSRange, at origin: NSPoint) {
        super.drawBackground(forGlyphRange: glyphsToShow, at: origin)
        guard let storage = textStorage, storage.length > 0 else { return }
        let characters = characterRange(forGlyphRange: glyphsToShow, actualGlyphRange: nil)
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

    override func fillBackgroundRectArray(_ rectArray: UnsafePointer<NSRect>, count rectCount: Int,
                                          forCharacterRange charRange: NSRange, color: NSColor) {
        color.setFill()
        for i in 0..<rectCount {
            let rect = textRect(for: rectArray[i]).insetBy(dx: -1, dy: 0)
            NSBezierPath(roundedRect: rect, xRadius: 3, yRadius: 3).fill()
        }
    }

    /// Fits a line's highlight to its text: from the font's ascender to its descender around the
    /// line's baseline. Space AppKit adds to the line box (above headings, between lines) is left
    /// out, so the highlight always sits evenly on the words.
    func textRect(for rect: NSRect) -> NSRect {
        guard let storage = textStorage, storage.length > 0, let container = textContainers.first else { return rect }
        let origin = firstTextView?.textContainerOrigin ?? .zero
        let probe = NSPoint(x: rect.minX - origin.x + 0.5, y: rect.midY - origin.y)
        let glyph = glyphIndex(for: probe, in: container)
        guard glyph < numberOfGlyphs else { return rect }
        let character = min(characterIndexForGlyph(at: glyph), storage.length - 1)
        guard let font = storage.attribute(.font, at: character, effectiveRange: nil) as? NSFont else { return rect }
        let fragment = lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        let baseline = fragment.minY + location(forGlyphAt: glyph).y + origin.y
        let top = baseline - font.ascender - 1
        let bottom = baseline - font.descender + 1
        return NSRect(x: rect.minX, y: top, width: rect.width, height: bottom - top)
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
        super.drawInsertionPoint(in: caretRect(for: rect), color: NSTokens.text, turnedOn: flag)
    }

    func caretRect(for rect: NSRect) -> NSRect {
        guard let layout = layoutManager, let storage = textStorage else { return rect }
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
            let glyph = layout.glyphIndexForCharacter(at: min(index, length - 1))
            let fragment = layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            baseline = fragment.minY + layout.location(forGlyphAt: glyph).y + textContainerOrigin.y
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

/// The note title: a single-line text view (24pt, tracking -0.72) sharing the body's selection
/// drawing. Return or Tab moves on to the body via `onSubmit`.
struct TitleEditor: NSViewRepresentable {
    @Binding var text: String
    /// Showing the "Untitled" default (drawn in secondary grey).
    var isDefault: Bool
    /// Increment to put the cursor in the title, at the end.
    var focusRequest: Int
    var onSubmit: () -> Void

    static let font = NSFont.systemFont(ofSize: 24, weight: .medium)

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
            .font: font, .kern: -0.72,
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

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let textView = RichTextView.make()
        textView.isRichText = true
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
            storage.setAttributedString(RichMarkdown.parse(markdown))
            RichStyle.render(storage)
            textView.typingAttributes = RichStyle.typingAttributes(
                for: RichDocument.block(at: storage.length - 1, in: storage))
        }

        func textDidChange(_ notification: Notification) {
            guard let storage = textView?.textStorage else { return }
            let markdown = RichMarkdown.serialize(storage)
            lastText = markdown
            if parent.text != markdown { parent.text = markdown }
            parent.formatter.refresh()
        }

        func textViewDidChangeSelection(_ notification: Notification) {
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
            guard range.length > 0 else { return setSelectionRect(nil) }
            let glyphs = layout.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            var rect = layout.boundingRect(forGlyphRange: glyphs, in: container)
            rect.origin.x += textView.textContainerOrigin.x
            rect.origin.y += textView.textContainerOrigin.y
            let inClip = textView.convert(rect, to: clip)
            setSelectionRect(inClip.offsetBy(dx: -clip.bounds.origin.x, dy: -clip.bounds.origin.y))
        }

        private func setSelectionRect(_ rect: CGRect?) {
            if parent.selectionRect != rect { parent.selectionRect = rect }
        }

        nonisolated func textStorage(_ textStorage: NSTextStorage, didProcessEditing editedMask: NSTextStorageEditActions,
                                     range editedRange: NSRange, changeInLength delta: Int) {
            MainActor.assumeIsolated { RichStyle.render(textStorage) }
        }

        func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            switch selector {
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

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        // Text scrolled up under the header is hidden: a click on the header's empty space
        // shouldn't put the cursor there.
        if let scrollView = enclosingScrollView,
           point.y < scrollView.contentView.bounds.minY + scrollView.contentInsets.top {
            window?.makeFirstResponder(nil)
            return
        }
        if RichEditing.toggleCheckbox(at: point, in: self) { return }
        super.mouseDown(with: event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard window?.firstResponder === self, let formatter else { return super.performKeyEquivalent(with: event) }
        let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([.capsLock, .numericPad, .function])
        let key = event.charactersIgnoringModifiers?.lowercased() ?? ""
        switch (mods, key) {
        case ([.command], "b"): formatter.toggle(.bold)
        case ([.command], "i"): formatter.toggle(.italic)
        case ([.command], "e"): formatter.toggle(.code)
        case ([.command, .shift], "x"): formatter.toggle(.strikethrough)
        case ([.command, .option], "0"): formatter.setBlock(.text)
        case ([.command, .option], "1"): formatter.setBlock(.heading1)
        case ([.command, .option], "2"): formatter.setBlock(.heading2)
        case ([.command, .option], "3"): formatter.setBlock(.heading3)
        case ([.command, .shift], "7"), ([.command, .shift], "&"): formatter.setBlock(.numbered)
        case ([.command, .shift], "8"), ([.command, .shift], "*"): formatter.setBlock(.bullet)
        case ([.command, .shift], "9"), ([.command, .shift], "("): formatter.setBlock(.checklist)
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
        case .text:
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
        guard let storage = textView.textStorage, storage.length > 0 else { return false }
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
