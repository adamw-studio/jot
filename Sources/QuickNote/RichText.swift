import AppKit

// The note body is edited as rich text and saved as plain Markdown. Formatting lives in the
// text as *meaning* (these attributes); how it looks is derived from them by `RichStyle`, so a
// change of theme or design never touches the saved notes.

extension NSAttributedString.Key {
    static let qnBold = NSAttributedString.Key("qnBold")
    static let qnItalic = NSAttributedString.Key("qnItalic")
    static let qnStrike = NSAttributedString.Key("qnStrike")
    static let qnCode = NSAttributedString.Key("qnCode")
    /// A keyboard shortcut written in the text (⌘B, ⇧⌘X, ⌥⌘1…), drawn as a key chip. Display
    /// only: set by `RichStyle.render` from the text itself, never saved.
    static let qnKeys = NSAttributedString.Key("qnKeys")
    /// A key chip the person made with the Key style; its value is the `KeyColor` name. Saved
    /// as `<kbd>`.
    static let qnKey = NSAttributedString.Key("qnKey")
    /// The paragraph's block type (`BlockKind.rawValue`), set on every character of the paragraph.
    static let qnBlock = NSAttributedString.Key("qnBlock")
}

/// Character-level formats.
enum InlineStyle: CaseIterable {
    case bold, italic, strikethrough, code, key

    var key: NSAttributedString.Key {
        switch self {
        case .bold: .qnBold
        case .italic: .qnItalic
        case .strikethrough: .qnStrike
        case .code: .qnCode
        case .key: .qnKey
        }
    }

    /// The Markdown used on disk (a key chip is `<kbd>…</kbd>`, see `kbdOpen`).
    var marker: String {
        switch self {
        case .bold: "**"
        case .italic: "*"
        case .strikethrough: "~~"
        case .code: "`"
        case .key: "<kbd>"
        }
    }

    /// The attribute value when the style is switched on (a key chip's value is its colour).
    var onValue: Any { self == .key ? KeyColor.grey.rawValue : true }
}

/// `<kbd>`, or `<kbd class="blue">` for a coloured chip.
func kbdOpen(_ color: KeyColor) -> String {
    color == .grey ? "<kbd>" : "<kbd class=\"\(color.rawValue)\">"
}

/// Paragraph-level formats ("Turn into…").
enum BlockKind: String, CaseIterable, Identifiable {
    case text, heading1, heading2, heading3, bullet, numbered, checklist, quote, table

    var id: Self { self }

    /// The types offered in the format bar and right-click menu. Checklists, quotes and tables
    /// still load and save, so notes that have them are kept, but they aren't offered for now.
    static let offered: [BlockKind] = [.text, .heading1, .heading2, .heading3, .bullet, .numbered]

    var label: String {
        switch self {
        case .text: "Text"
        case .heading1: "Heading 1"
        case .heading2: "Heading 2"
        case .heading3: "Heading 3"
        case .bullet: "Bulleted List"
        case .numbered: "Numbered List"
        case .checklist: "Checklist"
        case .quote: "Quote"
        case .table: "Table"
        }
    }

    var symbol: String {
        switch self {
        case .text: "text.alignleft"
        case .heading1: "textformat.size.larger"
        case .heading2: "textformat.size"
        case .heading3: "textformat.size.smaller"
        case .bullet: "list.bullet"
        case .numbered: "list.number"
        case .checklist: "checklist"
        case .quote: "text.quote"
        case .table: "tablecells"
        }
    }

    /// The keyboard shortcut shown next to the type in menus.
    var shortcut: String? {
        switch self {
        case .text: "⌥⌘0"
        case .heading1: "⌥⌘1"
        case .heading2: "⌥⌘2"
        case .heading3: "⌥⌘3"
        case .numbered: "⇧⌘7"
        case .bullet: "⇧⌘8"
        case .checklist, .quote, .table: nil
        }
    }

    var isHeading: Bool { [.heading1, .heading2, .heading3].contains(self) }
    var isList: Bool { [.bullet, .numbered, .checklist].contains(self) }
}

// MARK: - Checkboxes

/// A checklist item's box, drawn as the system square / ticked square in the theme's colours.
final class CheckboxAttachment: NSTextAttachment {
    let checked: Bool

    init(checked: Bool) {
        self.checked = checked
        super.init(data: nil, ofType: nil)
        attachmentCell = CheckboxCell(checked: checked)
    }

    required init?(coder: NSCoder) {
        checked = false
        super.init(coder: coder)
    }
}

final class CheckboxCell: NSTextAttachmentCell {
    private let checked: Bool

    init(checked: Bool) {
        self.checked = checked
        super.init(imageCell: nil)
    }

    required init(coder: NSCoder) {
        checked = false
        super.init(coder: coder)
    }

    override func cellSize() -> NSSize { NSSize(width: 16, height: 14) }
    override func cellBaselineOffset() -> NSPoint { NSPoint(x: 0, y: -2.5) }

    override func draw(withFrame cellFrame: NSRect, in controlView: NSView?) {
        let name = checked ? "checkmark.square.fill" : "square"
        guard let symbol = NSImage(systemSymbolName: name, accessibilityDescription: checked ? "Done" : "To do")?
            .withSymbolConfiguration(.init(pointSize: 13, weight: .regular)) else { return }
        let color = NSTokens.textSecondary   // dynamic: resolves for light or dark as it draws
        let tinted = NSImage(size: symbol.size, flipped: false) { rect in
            symbol.draw(in: rect)
            color.set()
            rect.fill(using: .sourceIn)   // recolour the symbol, keeping its shape
            return true
        }
        let rect = NSRect(x: cellFrame.minX, y: cellFrame.midY - symbol.size.height / 2,
                          width: symbol.size.width, height: symbol.size.height)
        tinted.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }
}

// MARK: - Document helpers

enum RichDocument {
    static let bulletPrefix = "• "
    /// The attachment character a checkbox occupies in the text.
    static let attachmentCharacter: unichar = 0xFFFC
    private static let numberPrefix = try! NSRegularExpression(pattern: #"^\d+\. "#)

    static func checkbox(checked: Bool, attributes: [NSAttributedString.Key: Any] = [:]) -> NSAttributedString {
        let box = NSMutableAttributedString(attachment: CheckboxAttachment(checked: checked))
        box.append(NSAttributedString(string: " "))
        box.addAttributes(attributes, range: NSRange(location: 0, length: box.length))
        return box
    }

    /// Whether the checklist item starting at `index` is ticked (nil if there's no checkbox there).
    static func isChecked(at index: Int, in text: NSAttributedString) -> Bool? {
        guard index < text.length else { return nil }
        return (text.attribute(.attachment, at: index, effectiveRange: nil) as? CheckboxAttachment)?.checked
    }

    static func block(at index: Int, in text: NSAttributedString) -> BlockKind {
        guard text.length > 0 else { return .text }
        let i = min(max(index, 0), text.length - 1)
        return (text.attribute(.qnBlock, at: i, effectiveRange: nil) as? String).flatMap(BlockKind.init) ?? .text
    }

    /// Length of the visible list marker ("• ", a checkbox and space, "3. ") at the start of a paragraph.
    static func prefixLength(of paragraph: NSString, block: BlockKind) -> Int {
        let s = paragraph as String
        switch block {
        case .bullet: return s.hasPrefix(bulletPrefix) ? 2 : 0
        case .checklist:
            guard paragraph.length > 0, paragraph.character(at: 0) == attachmentCharacter else { return 0 }
            return paragraph.length > 1 && paragraph.character(at: 1) == 32 ? 2 : 1
        case .numbered:
            return numberPrefix.firstMatch(in: s, range: NSRange(location: 0, length: paragraph.length))?.range.length ?? 0
        default: return 0
        }
    }

    static func prefix(for block: BlockKind, number: Int, attributes: [NSAttributedString.Key: Any] = [:]) -> NSAttributedString {
        switch block {
        case .bullet: NSAttributedString(string: bulletPrefix, attributes: attributes)
        case .numbered: NSAttributedString(string: "\(number). ", attributes: attributes)
        case .checklist: checkbox(checked: false, attributes: attributes)
        default: NSAttributedString(string: "", attributes: attributes)
        }
    }

    static func number(in paragraph: NSString) -> Int {
        Int((paragraph as String).prefix { $0.isNumber }) ?? 1
    }

    /// Paragraph ranges (without their newline) touched by `range`.
    static func paragraphs(in s: NSString, touching range: NSRange) -> [NSRange] {
        var result: [NSRange] = []
        var location = s.paragraphRange(for: NSRange(location: min(range.location, s.length), length: 0)).location
        repeat {
            let paragraph = s.paragraphRange(for: NSRange(location: location, length: 0))
            var content = paragraph
            if content.length > 0, s.character(at: NSMaxRange(content) - 1) == 10 { content.length -= 1 }
            result.append(content)
            location = NSMaxRange(paragraph)
        } while location < NSMaxRange(range) && location < s.length
        return result
    }
}

// MARK: - Markdown on disk

enum RichMarkdown {
    // Escaped characters are swapped for private-use stand-ins while parsing, then restored.
    private static let escapable: [Character] = ["\\", "*", "_", "`", "~", "#", ">", "-", "+", "[", "]"]
    private static func standIn(_ c: Character) -> Character {
        Character(UnicodeScalar(0xE000 + Int(c.asciiValue ?? 0))!)
    }

    private static func regex(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p) }
    private static let heading = regex(#"^(#{1,3}) (.*)$"#)
    private static let check = regex(#"^[-*+] \[([ xX])\] (.*)$"#)
    private static let bullet = regex(#"^[-*+] (.*)$"#)
    private static let numbered = regex(#"^(\d+)[.)] (.*)$"#)
    private static let quote = regex(#"^> ?(.*)$"#)
    private static let inlinePatterns: [(InlineStyle, NSRegularExpression)] = [
        (.code, regex(#"`([^`\n]+)`"#)),
        (.bold, regex(#"\*\*(?=\S)(.+?)(?<=\S)\*\*"#)),
        (.bold, regex(#"(?<!\w)__(?=\S)(.+?)(?<=\S)__(?!\w)"#)),
        (.strikethrough, regex(#"~~(?=\S)(.+?)(?<=\S)~~"#)),
        (.italic, regex(#"(?<![*\w])\*(?![*\s])(.+?)(?<![*\s])\*(?![*\w])"#)),
        (.italic, regex(#"(?<![_\w])_(?![_\s])(.+?)(?<![_\s])_(?![_\w])"#)),
    ]

    /// Tables are switched off for now: pipe tables in saved notes show as their plain text
    /// lines and are saved back exactly as they were. Set to true to bring tables back.
    static var tablesEnabled = false

    /// Markdown → rich text (formatting as `qn*` attributes; Markdown symbols removed).
    static func parse(_ markdown: String) -> NSAttributedString {
        let result = NSMutableAttributedString()
        let lines = markdown.components(separatedBy: "\n")
        var i = 0
        while i < lines.count {
            // A pipe table takes several lines; its cells always end in a newline.
            if tablesEnabled, let (table, used) = parseTable(lines, at: i) {
                result.append(table)
                i += used
                continue
            }
            defer { i += 1 }
            var line = protectEscapes(lines[i])
            var block = BlockKind.text
            var prefix = NSAttributedString(string: "")
            func match(_ r: NSRegularExpression) -> NSTextCheckingResult? {
                r.firstMatch(in: line, range: NSRange(location: 0, length: (line as NSString).length))
            }
            func group(_ m: NSTextCheckingResult, _ n: Int) -> String { (line as NSString).substring(with: m.range(at: n)) }

            if let m = match(heading) {
                block = [.heading1, .heading2, .heading3][m.range(at: 1).length - 1]
                line = group(m, 2)
            } else if let m = match(check) {
                block = .checklist
                prefix = RichDocument.checkbox(checked: group(m, 1) != " ")
                line = group(m, 2)
            } else if let m = match(bullet) {
                block = .bullet
                prefix = NSAttributedString(string: RichDocument.bulletPrefix)
                line = group(m, 1)
            } else if let m = match(numbered) {
                block = .numbered
                prefix = NSAttributedString(string: "\(group(m, 1)). ")
                line = group(m, 2)
            } else if let m = match(quote) {
                block = .quote
                line = group(m, 1)
            }

            let paragraph = NSMutableAttributedString(attributedString: prefix)
            paragraph.append(parseInline(line))
            if i < lines.count - 1 { paragraph.append(NSAttributedString(string: "\n")) }
            if paragraph.length > 0 {
                paragraph.addAttribute(.qnBlock, value: block.rawValue, range: NSRange(location: 0, length: paragraph.length))
            }
            result.append(paragraph)
        }
        return restoreEscapes(result)
    }

    private static let kbdPattern = regex(#"<kbd(?: class="([a-z]+)")?>(.+?)</kbd>"#)

    static func parseInline(_ text: String) -> NSAttributedString {
        let out = NSMutableAttributedString(string: text)
        // Key chips first: their text can hold other formatting, read by the patterns below.
        while let m = kbdPattern.firstMatch(in: out.string, range: NSRange(location: 0, length: out.length)) {
            let color = m.range(at: 1).location == NSNotFound ? KeyColor.grey
                : KeyColor(rawValue: (out.string as NSString).substring(with: m.range(at: 1))) ?? .grey
            let inner = NSMutableAttributedString(attributedString: out.attributedSubstring(from: m.range(at: 2)))
            inner.addAttribute(.qnKey, value: color.rawValue, range: NSRange(location: 0, length: inner.length))
            out.replaceCharacters(in: m.range, with: inner)
        }
        for (style, pattern) in inlinePatterns {
            while let m = pattern.firstMatch(in: out.string, range: NSRange(location: 0, length: out.length)),
                  m.range.length > 0 {
                // Code spans are literal: skip a match that starts inside one.
                if style != .code, out.attribute(.qnCode, at: m.range.location, effectiveRange: nil) != nil { break }
                let inner = NSMutableAttributedString(attributedString: out.attributedSubstring(from: m.range(at: 1)))
                inner.addAttribute(style.key, value: true, range: NSRange(location: 0, length: inner.length))
                out.replaceCharacters(in: m.range, with: inner)
            }
        }
        return out
    }

    static func protectEscapes(_ line: String) -> String {
        var out = ""
        var escaping = false
        for c in line {
            if escaping {
                out.append(escapable.contains(c) ? standIn(c) : c)
                escaping = false
            } else if c == "\\" {
                escaping = true
            } else {
                out.append(c)
            }
        }
        if escaping { out.append("\\") }
        return out
    }

    private static func restoreEscapes(_ text: NSMutableAttributedString) -> NSAttributedString {
        for c in escapable {
            let stand = String(standIn(c))
            var range = (text.string as NSString).range(of: stand)
            while range.location != NSNotFound {
                text.replaceCharacters(in: range, with: String(c))
                range = (text.string as NSString).range(of: stand)
            }
        }
        return text
    }

    /// Rich text → Markdown.
    static func serialize(_ text: NSAttributedString) -> String {
        let s = text.string as NSString
        var lines: [String] = []
        /// Which output lines belong to tables (`nil` for other lines).
        var tableLine: [Bool] = []
        var skipUntil = 0
        for paragraph in RichDocument.paragraphs(in: s, touching: NSRange(location: 0, length: s.length)) {
            if paragraph.location < skipUntil { continue }
            if let span = TableText.span(at: paragraph.location, in: text) {
                let rows = serializeTable(span, in: text)
                lines += rows
                tableLine += rows.map { _ in true }
                skipUntil = NSMaxRange(span.range)
                continue
            }
            let block = paragraph.length > 0 || paragraph.location < s.length
                ? RichDocument.block(at: paragraph.location, in: text) : .text
            let paragraphText = s.substring(with: paragraph) as NSString
            let prefixLength = RichDocument.prefixLength(of: paragraphText, block: block)
            let content = NSRange(location: paragraph.location + prefixLength, length: paragraph.length - prefixLength)
            var line: String
            switch block {
            case .heading1: line = "# "
            case .heading2: line = "## "
            case .heading3: line = "### "
            case .bullet: line = "- "
            case .numbered: line = "\(RichDocument.number(in: paragraphText)). "
            case .checklist: line = RichDocument.isChecked(at: paragraph.location, in: text) == true ? "- [x] " : "- [ ] "
            case .quote: line = "> "
            case .text, .table: line = ""
            }
            var body = serializeInline(text.attributedSubstring(from: content))
            if block == .text, needsLineEscape(body) { body = "\\" + body }
            line += body
            lines.append(line)
            tableLine.append(false)
        }
        if s.length > 0, s.character(at: s.length - 1) == 10 { lines.append(""); tableLine.append(false) }   // a trailing empty line
        // Text that would read as part of a table (a line with pipes above a "---|---" line, or
        // right after a table) gets its pipes escaped.
        for k in lines.indices where tablesEnabled && !tableLine[k] && lines[k].contains("|") {
            let afterTable = k > 0 && tableLine[k - 1]
            let aboveDelimiter = k + 1 < lines.count && !tableLine[k + 1] && isDelimiterRow(lines[k + 1])
            if afterTable || aboveDelimiter { lines[k] = escapePipes(lines[k]) }
        }
        return lines.joined(separator: "\n")
    }

    /// Escapes every pipe not already escaped.
    private static func escapePipes(_ line: String) -> String {
        var out = "", escaped = false
        for c in line {
            if c == "|", !escaped { out.append("\\") }
            escaped = c == "\\" && !escaped
            out.append(c)
        }
        return out
    }

    /// A text paragraph that would read as a heading, list or quote gets a leading backslash.
    private static func needsLineEscape(_ line: String) -> Bool {
        line.hasPrefix("#") || line.hasPrefix(">") || line.hasPrefix("- ") || line.hasPrefix("* ") || line.hasPrefix("+ ")
            || line.range(of: #"^\d+[.)] "#, options: .regularExpression) != nil
    }

    private static func escape(_ text: String) -> String {
        var out = ""
        for c in text {
            if c == "\\" || c == "*" || c == "`" || c == "~" { out.append("\\") }
            out.append(c)
        }
        return out
    }

    static func serializeInline(_ text: NSAttributedString) -> String {
        // Runs grouped by their set of formats (other attribute changes don't split them). Key
        // chips of different colours are different groups.
        var groups: [(styles: [InlineStyle], color: KeyColor, text: String)] = []
        text.enumerateAttributes(in: NSRange(location: 0, length: text.length)) { attrs, range, _ in
            let styles = InlineStyle.allCases.filter { attrs[$0.key] != nil }
            let color = (attrs[.qnKey] as? String).flatMap(KeyColor.init) ?? .grey
            let piece = (text.string as NSString).substring(with: range)
            if let last = groups.last, last.styles == styles, last.color == color {
                groups[groups.count - 1].text += piece
            } else {
                groups.append((styles, color, piece))
            }
        }
        var out = ""
        for group in groups {
            // Markers hug the text: surrounding spaces stay outside them.
            let core = group.text.trimmingCharacters(in: .whitespaces)
            guard !group.styles.isEmpty, !core.isEmpty else {
                out += group.styles.contains(.code) ? group.text : escape(group.text)
                continue
            }
            let lead = String(group.text.prefix { $0 == " " })
            let trail = String(group.text.reversed().prefix { $0 == " " })
            let order: [InlineStyle] = [.strikethrough, .bold, .italic, .code]
            let open = order.filter(group.styles.contains)
            let inner = group.styles.contains(.code) ? core : escape(core)
            var piece = open.map(\.marker).joined() + inner + open.reversed().map(\.marker).joined()
            if group.styles.contains(.key) { piece = kbdOpen(group.color) + piece + "</kbd>" }
            out += lead + piece + trail
        }
        return out
    }
}

// MARK: - Appearance

@MainActor
enum RichStyle {
    static let bodySize: CGFloat = TypeScale.bodyLarge.size

    /// The Figma type token for each block. The note's title is heading/large, so headings inside
    /// the note step down from it: H1 heading/medium, H2 heading/small, H3 heading/small in grey.
    static func type(for block: BlockKind) -> TypeScale {
        switch block {
        case .heading1: .headingMedium
        case .heading2, .heading3: .headingSmall
        default: .bodyLarge
        }
    }

    static func size(for block: BlockKind) -> CGFloat { type(for: block).size }

    static func font(block: BlockKind, bold: Bool, italic: Bool, code: Bool) -> NSFont {
        let size = size(for: block)
        if code { return .monospacedSystemFont(ofSize: size - 1, weight: bold ? .semibold : .regular) }
        // Headings (SF Pro Display) and bold text are the 550 weight; bold inside a heading goes one step up.
        let type = type(for: block)
        let weight = block.isHeading ? (bold ? JotFont.bold : JotFont.strong) : (bold ? JotFont.strong : JotFont.regular)
        return JotFont.make(size: size, weight: weight, display: type.display, italic: italic)
    }

    /// Space above a heading, on the 4pt grid: more above bigger headings, so each heading sits
    /// closer to the text it introduces than to the text before it.
    static func spacingBefore(_ block: BlockKind) -> CGFloat {
        switch block {
        case .heading1: 12
        case .heading2: 8
        case .heading3: 4
        default: 0
        }
    }

    static func color(for block: BlockKind) -> NSColor {
        block == .quote || block == .heading3 ? NSTokens.textSecondary : NSTokens.text
    }

    /// Attributes for new text in a block (used for typing and inserted lines).
    static func typingAttributes(for block: BlockKind) -> [NSAttributedString.Key: Any] {
        [.qnBlock: block.rawValue, .font: font(block: block, bold: false, italic: false, code: false),
         .foregroundColor: color(for: block), .kern: type(for: block).kern,
         .paragraphStyle: paragraphStyle(for: block, indent: 0)]
    }

    /// A table cell: body text (the header row in secondary grey) in the cell's layout block.
    private static func renderCell(_ range: NSRange, table: JotTable, row: Int, column: Int, in storage: NSMutableAttributedString) {
        storage.removeAttribute(.strikethroughStyle, range: range)
        storage.removeAttribute(.backgroundColor, range: range)
        storage.addAttributes([.qnBlock: BlockKind.table.rawValue, .qnTableCell: table,
                               .paragraphStyle: cellParagraphStyle(table, row: row, column: column),
                               .kern: TypeScale.bodyLarge.kern,
                               .foregroundColor: row == 0 ? NSTokens.textSecondary : NSTokens.text], range: range)
        storage.enumerateAttributes(in: range) { attrs, sub, _ in
            let code = attrs[.qnCode] != nil
            storage.addAttribute(.font, value: font(block: .text, bold: attrs[.qnBold] != nil,
                                                    italic: attrs[.qnItalic] != nil, code: code), range: sub)
            if attrs[.qnStrike] != nil {
                storage.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: sub)
            }
            if code { storage.addAttribute(.backgroundColor, value: NSTokens.codeBackground, range: sub) }
        }
    }

    /// One or more of ⌃⌥⇧⌘, then optionally a key: a capital letter or digit (not the start of
    /// a word, so "⌘Click" stays text), an arrow or other key symbol, or a key name.
    private static let shortcutPattern = try! NSRegularExpression(
        pattern: #"[⌃⌥⇧⌘]+(?:Return|Space|Tab|Delete|Esc|[A-Z0-9](?![a-z])|[↩⌫⌦↑↓←→⇥⎋]+)?"#)
    /// Room between a key chip and the text around it (the chip's 6pt sides sit inside it).
    nonisolated static let keyChipGap: CGFloat = 5
    static let keyChipFont = TypeScale.bodyMedium.nsFont()

    /// Shortcuts in the text get the key-chip look (Figma "Quick Notes" 27-1636): body/medium
    /// in tertiary grey, drawn on a chip by `NoteLayoutManager`, with extra space either side.
    /// Bold around a shortcut (as in **⌘N**) only changes the saved Markdown, not the chip.
    private static func markShortcutKeys(in storage: NSMutableAttributedString) {
        let s = storage.string as NSString
        let whole = NSRange(location: 0, length: s.length)
        storage.removeAttribute(.qnKeys, range: whole)
        // Chips the person made (any text, any colour), then shortcuts typed in plain text.
        var chips: [(NSRange, KeyColor)] = []
        storage.enumerateAttribute(.qnKey, in: whole) { value, range, _ in
            guard let name = value as? String else { return }
            chips.append((range, KeyColor(rawValue: name) ?? .grey))
        }
        for match in shortcutPattern.matches(in: storage.string, range: whole) {
            let r = match.range
            guard r.length > 0, storage.attribute(.qnCode, at: r.location, effectiveRange: nil) == nil,
                  !chips.contains(where: { NSIntersectionRange($0.0, r).length > 0 }) else { continue }
            chips.append((r, .grey))
        }
        for (r, color) in chips {
            guard r.length > 0 else { continue }
            let bold = storage.attribute(.qnBold, at: r.location, effectiveRange: nil) != nil
            storage.removeAttribute(.backgroundColor, range: r)
            storage.removeAttribute(.strikethroughStyle, range: r)
            storage.addAttributes([.qnKeys: color.rawValue,
                                   .font: bold ? TypeScale.bodyMedium.nsFont(strong: true) : keyChipFont,
                                   .foregroundColor: color.textColor, .kern: 0.055], range: r)
            // Kerning after a character widens the space that follows it: before the chip (on
            // the character in front) and after it (on its last character).
            let last = NSMaxRange(r) - 1
            storage.addAttribute(.kern, value: 0.055 + keyChipGap, range: NSRange(location: last, length: 1))
            if r.location > 0, s.character(at: r.location - 1) != 10 {
                let before = NSRange(location: r.location - 1, length: 1)
                let kern = (storage.attribute(.kern, at: before.location, effectiveRange: nil) as? CGFloat) ?? 0
                storage.addAttribute(.kern, value: kern + keyChipGap, range: before)
            }
        }
    }

    private static var isRendering = false

    /// Built once per block type and indent; the note is restyled on every keystroke.
    private static var paragraphStyles: [String: NSParagraphStyle] = [:]

    static func paragraphStyle(for block: BlockKind, indent: CGFloat) -> NSParagraphStyle {
        let key = "\(block.rawValue)|\(indent)"
        if let style = paragraphStyles[key] { return style }
        let style = makeParagraphStyle(for: block, indent: indent)
        paragraphStyles[key] = style
        return style
    }

    private static func makeParagraphStyle(for block: BlockKind, indent: CGFloat) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        // Exact Figma line heights: 22pt for body and heading/small, 25pt for heading/medium.
        style.lineSpacing = type(for: block).lineSpacing(for: font(block: block, bold: false, italic: false, code: false))
        style.paragraphSpacingBefore = spacingBefore(block)
        switch block {
        case .quote:
            style.firstLineHeadIndent = 14
            style.headIndent = 14
        default:
            style.headIndent = indent   // wrapped list lines align with the text, not the marker
        }
        return style
    }

    /// Re-derives the whole body's appearance from its `qn*` attributes. Also makes each
    /// paragraph a single block type (the type of its first character).
    ///
    /// Runs after every edit, given the edited range. A paragraph's look depends only on its own
    /// text, so only the paragraphs the edit touched are restyled (the whole note when there's
    /// no range, or when the note has a table, whose cells are numbered across paragraphs). The
    /// styling is worked out on a detached copy, and only runs whose attributes actually changed
    /// are written back: every attribute write makes AppKit lay that text out again, and
    /// restyling the whole note in place on each keystroke made typing lag in long notes.
    static func render(_ storage: NSTextStorage, editedRange: NSRange? = nil) {
        // Every attribute set here is itself an edit, and the editor re-renders after each edit:
        // without this guard and the batching below, one render set off hundreds more (a
        // 4,000-character note took ~2s to open instead of ~15ms).
        guard !isRendering else { return }
        isRendering = true
        defer { isRendering = false }
        let whole = NSRange(location: 0, length: storage.length)
        guard whole.length > 0 else { return }
        fitTableColumns(in: storage)
        // Fitting columns changes the table objects in place, which an attribute comparison can't
        // see: with a table in the note, write every run back as before so its layout updates.
        let hasTables = !TableText.spans(in: storage, touching: whole).isEmpty
        var range = whole
        if let edited = editedRange, !hasTables {
            let start = min(max(edited.location, 0), whole.length)
            let clamped = NSRange(location: start, length: min(max(edited.length, 0), whole.length - start))
            range = (storage.string as NSString).paragraphRange(for: clamped)
        }
        guard range.length > 0 else { return }
        let styled = NSMutableAttributedString(attributedString: storage.attributedSubstring(from: range))
        style(styled)
        storage.beginEditing()
        defer { storage.endEditing() }   // (its processEditing calls back here and is skipped)
        styled.enumerateAttributes(in: NSRange(location: 0, length: styled.length)) { wanted, run, _ in
            let target = NSRange(location: run.location + range.location, length: run.length)
            if hasTables { return storage.setAttributes(wanted, range: target) }
            storage.enumerateAttributes(in: target) { current, part, _ in
                if !(current as NSDictionary).isEqual(to: wanted) { storage.setAttributes(wanted, range: part) }
            }
        }
    }

    /// The styling pass itself, on a copy of the note's text (no layout attached).
    private static func style(_ storage: NSMutableAttributedString) {
        let s = storage.string as NSString
        guard s.length > 0 else { return }
        var currentTable: JotTable?
        var cellIndex = 0
        for paragraph in RichDocument.paragraphs(in: s, touching: NSRange(location: 0, length: s.length)) {
            var full = paragraph
            if NSMaxRange(full) < s.length { full.length += 1 }   // include the newline
            guard full.length > 0 else { continue }

            // A table cell is decided by its newline (or, for a last line without one, its first
            // character), so text typed at a cell's edge joins that cell and nothing else.
            let hasNewline = s.character(at: NSMaxRange(full) - 1) == 10
            if let table = TableText.table(at: hasNewline ? NSMaxRange(full) - 1 : full.location, in: storage) {
                cellIndex = table === currentTable ? cellIndex + 1 : 0
                currentTable = table
                renderCell(full, table: table, row: cellIndex / table.columns, column: cellIndex % table.columns, in: storage)
                continue
            }
            currentTable = nil
            storage.removeAttribute(.qnTableCell, range: full)
            var block = RichDocument.block(at: full.location, in: storage)
            if block == .table { block = .text }   // a cell's text pasted outside its table
            storage.addAttribute(.qnBlock, value: block.rawValue, range: full)

            let text = s.substring(with: paragraph) as NSString
            let prefixLength = RichDocument.prefixLength(of: text, block: block)
            let prefixWidth = prefixLength > 0
                ? text.substring(to: prefixLength).size(withAttributes: [.font: font(block: block, bold: false, italic: false, code: false)]).width
                : 0
            let checked = block == .checklist && RichDocument.isChecked(at: paragraph.location, in: storage) == true
            let baseColor: NSColor = checked ? NSTokens.textSecondary : color(for: block)
            storage.removeAttribute(.strikethroughStyle, range: full)
            storage.removeAttribute(.backgroundColor, range: full)
            storage.addAttributes([.paragraphStyle: paragraphStyle(for: block, indent: prefixWidth),
                                   .foregroundColor: baseColor, .kern: type(for: block).kern], range: full)

            storage.enumerateAttributes(in: full) { attrs, range, _ in
                let code = attrs[.qnCode] != nil
                storage.addAttribute(.font, value: font(block: block, bold: attrs[.qnBold] != nil,
                                                        italic: attrs[.qnItalic] != nil, code: code), range: range)
                if attrs[.qnStrike] != nil {
                    storage.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: range)
                }
                if code { storage.addAttribute(.backgroundColor, value: NSTokens.codeBackground, range: range) }
            }
            if prefixLength > 0 {
                let marker = NSRange(location: paragraph.location, length: prefixLength)
                storage.addAttributes([.foregroundColor: block == .checklist && !checked ? NSTokens.textTertiary : NSTokens.textSecondary,
                                       .font: font(block: block, bold: false, italic: false, code: false)], range: marker)
                storage.removeAttribute(.strikethroughStyle, range: marker)
            }
            if checked, paragraph.length > prefixLength {
                storage.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue,
                                     range: NSRange(location: paragraph.location + prefixLength, length: paragraph.length - prefixLength))
            }
        }
        markShortcutKeys(in: storage)
        // SF Pro has no glyph for some characters (⋯, ↩, emoji…). AppKit swaps in a font that
        // has them before this pass runs, and setting the note fonts above undoes that, so those
        // characters drew as nothing. Redo the substitution for them; everything else keeps
        // the font set above.
        storage.fixFontAttribute(in: NSRange(location: 0, length: s.length))
    }
}
