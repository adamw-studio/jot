import AppKit
import SwiftUI

// Tables in the note body. Each cell is one paragraph (line breaks inside a cell are U+2028),
// laid out by TextKit 1's `NSTextTable`. Which table a cell belongs to is the `qnTableCell`
// attribute (a `JotTable`, on every character of the cell including its newline); a cell's row
// and column follow from its position among the table's cells, so the text alone is the model.
// A `JotTable` never changes: adding a row or column builds the table anew with a new
// `JotTable`, so undo, which restores the old text, also restores the old shape.
//
// On disk a table is a GitHub-style pipe table; the first row is always the header.

extension NSAttributedString.Key {
    /// The `JotTable` a cell paragraph belongs to.
    static let qnTableCell = NSAttributedString.Key("qnTableCell")
}

final class JotTable: NSObject {
    enum Alignment { case none, left, center, right }

    let columns: Int
    let alignments: [Alignment]
    /// Columns as wide as their text (the ↔ control), instead of sharing the full width.
    /// Saved as a compact delimiter row (`|---|---|`); full width is `| --- | --- |`.
    let fitsContent: Bool
    let textTable = NSTextTable()
    private var blocks: [Int: NSTextTableBlock] = [:]
    /// For a table that fits its content: each column's width, measured from its text on
    /// every render (not part of the table's identity, so undo needn't restore it).
    private(set) var columnWidths: [CGFloat] = []

    func setColumnWidths(_ widths: [CGFloat]) {
        guard widths != columnWidths else { return }
        columnWidths = widths
        textTable.setValue(widths.reduce(0, +), type: .absoluteValueType, for: .width)
        for (key, block) in blocks where widths.indices.contains(key % 1024) {
            block.setValue(widths[key % 1024], type: .absoluteValueType, for: .width)
        }
    }

    init(columns: Int, alignments: [Alignment] = [], fitsContent: Bool = false) {
        self.fitsContent = fitsContent
        self.columns = max(columns, 1)
        self.alignments = (0..<max(columns, 1)).map { alignments.indices.contains($0) ? alignments[$0] : .none }
        super.init()
        textTable.numberOfColumns = self.columns
        textTable.layoutAlgorithm = .fixedLayoutAlgorithm
        textTable.collapsesBorders = true
        textTable.hidesEmptyCells = false
        if !fitsContent { textTable.setValue(100, type: .percentageValueType, for: .width) }
        textTable.setWidth(TableStyle.marginTop, type: .absoluteValueType, for: .margin, edge: .minY)
        textTable.setWidth(TableStyle.marginBottom, type: .absoluteValueType, for: .margin, edge: .maxY)
    }

    /// The (reused) layout block for a cell, so re-rendering doesn't change the paragraph style.
    func block(row: Int, column: Int) -> NSTextTableBlock {
        let key = row * 1024 + column
        if let block = blocks[key] { return block }
        let block = NSTextTableBlock(table: textTable, startingRow: row, rowSpan: 1, startingColumn: column, columnSpan: 1)
        if fitsContent {
            let width = columnWidths.indices.contains(column) ? columnWidths[column] : TableStyle.minimumColumnWidth
            block.setValue(width, type: .absoluteValueType, for: .width)
        } else {
            block.setValue(100 / CGFloat(columns), type: .percentageValueType, for: .width)
        }
        block.setWidth(TableStyle.paddingX, type: .absoluteValueType, for: .padding, edge: .minX)
        block.setWidth(TableStyle.paddingX, type: .absoluteValueType, for: .padding, edge: .maxX)
        block.setWidth(TableStyle.paddingTop, type: .absoluteValueType, for: .padding, edge: .minY)
        block.setWidth(TableStyle.paddingBottom, type: .absoluteValueType, for: .padding, edge: .maxY)
        block.verticalAlignment = .topAlignment
        blocks[key] = block
        return block
    }
}

enum TableStyle {
    static let paddingX: CGFloat = 10
    /// Lines carry `bodyLineSpacing` below them, so the bottom padding is that much smaller.
    static let paddingTop: CGFloat = 8
    static let paddingBottom: CGFloat = 8 - Tokens.bodyLineSpacing
    static let marginTop: CGFloat = 6
    static let marginBottom: CGFloat = 6
    static let radius: CGFloat = 8
    static let minimumColumnWidth: CGFloat = 72
    static let lineBreak = "\u{2028}"
}

// MARK: - Finding tables in the text

/// One table as it sits in the text: its range and its cells' paragraph ranges (with newlines).
struct TableSpan {
    let table: JotTable
    let range: NSRange
    let cells: [NSRange]

    var rows: Int { (cells.count + table.columns - 1) / table.columns }
    func row(of cell: Int) -> Int { cell / table.columns }
    func column(of cell: Int) -> Int { cell % table.columns }
    func cell(row: Int, column: Int) -> Int? {
        let i = row * table.columns + column
        return cells.indices.contains(i) ? i : nil
    }
    /// A cell's text without its newline.
    func content(_ cell: Int, in text: NSString) -> NSRange {
        var r = cells[cell]
        if r.length > 0, NSMaxRange(r) <= text.length, text.character(at: NSMaxRange(r) - 1) == 10 { r.length -= 1 }
        return r
    }
    func cellIndex(containing location: Int) -> Int? {
        cells.firstIndex { location >= $0.location && location < NSMaxRange($0) }
    }
}

enum TableText {
    static func table(at index: Int, in text: NSAttributedString) -> JotTable? {
        guard index >= 0, index < text.length else { return nil }
        return text.attribute(.qnTableCell, at: index, effectiveRange: nil) as? JotTable
    }

    static func span(at index: Int, in text: NSAttributedString) -> TableSpan? {
        guard let table = table(at: index, in: text) else { return nil }
        var range = NSRange()
        _ = text.attribute(.qnTableCell, at: index, longestEffectiveRange: &range,
                           in: NSRange(location: 0, length: text.length))
        let s = text.string as NSString
        var cells: [NSRange] = []
        var location = range.location
        while location < NSMaxRange(range) {
            let end = s.range(of: "\n", range: NSRange(location: location, length: NSMaxRange(range) - location)).location
            let cellEnd = end == NSNotFound ? NSMaxRange(range) : end + 1
            cells.append(NSRange(location: location, length: cellEnd - location))
            location = cellEnd
        }
        return TableSpan(table: table, range: range, cells: cells)
    }

    static func span(of table: JotTable, in text: NSAttributedString) -> TableSpan? {
        var found: Int?
        text.enumerateAttribute(.qnTableCell, in: NSRange(location: 0, length: text.length)) { value, range, stop in
            if value as? JotTable === table { found = range.location; stop.pointee = true }
        }
        return found.flatMap { span(at: $0, in: text) }
    }

    static func spans(in text: NSAttributedString, touching range: NSRange) -> [TableSpan] {
        var result: [TableSpan] = []
        let clamped = NSIntersectionRange(range, NSRange(location: 0, length: text.length))
        text.enumerateAttribute(.qnTableCell, in: clamped) { value, sub, _ in
            guard value is JotTable, let span = span(at: sub.location, in: text),
                  result.last?.range != span.range else { return }
            result.append(span)
        }
        return result
    }

    /// Attributes for a cell's text before `RichStyle.render` styles it.
    static func cellAttributes(_ table: JotTable) -> [NSAttributedString.Key: Any] {
        // Fonts, colours and the cell's layout block come from `RichStyle.render`.
        [.qnBlock: BlockKind.table.rawValue, .qnTableCell: table]
    }

    /// Builds a table's text from its cells' contents, row by row (each cell ends in a newline).
    static func build(_ rows: [[NSAttributedString]], alignments: [JotTable.Alignment],
                      fitsContent: Bool = false) -> NSAttributedString {
        let columns = max(rows.map(\.count).max() ?? 1, 1)
        let table = JotTable(columns: columns, alignments: alignments, fitsContent: fitsContent)
        let attributes = cellAttributes(table)
        let out = NSMutableAttributedString()
        for row in rows {
            for column in 0..<columns {
                let cell = NSMutableAttributedString(attributedString: row.indices.contains(column) ? row[column] : NSAttributedString())
                cell.append(NSAttributedString(string: "\n"))
                let whole = NSRange(location: 0, length: cell.length)
                cell.addAttributes([.qnBlock: BlockKind.table.rawValue, .qnTableCell: table], range: whole)
                // Keep inline formats; take everything else from the table.
                cell.enumerateAttributes(in: whole) { attrs, range, _ in
                    for (key, value) in attributes where attrs[key] == nil { cell.addAttribute(key, value: value, range: range) }
                }
                out.append(cell)
            }
        }
        return out
    }

    /// The cells' contents as a grid (without newlines).
    static func grid(of span: TableSpan, in text: NSAttributedString) -> [[NSAttributedString]] {
        let s = text.string as NSString
        return (0..<span.rows).map { row in
            (0..<span.table.columns).map { column in
                span.cell(row: row, column: column).map { text.attributedSubstring(from: span.content($0, in: s)) } ?? NSAttributedString()
            }
        }
    }

    static func empty(rows: Int, columns: Int) -> NSAttributedString {
        build(Array(repeating: Array(repeating: NSAttributedString(), count: columns), count: rows), alignments: [])
    }
}

// MARK: - Markdown

extension RichMarkdown {
    private static let delimiterCell = try! NSRegularExpression(pattern: #"^:?-+:?$"#)

    /// The cells of a pipe-table row, or nil when the line has no unescaped pipe.
    static func tableCells(_ line: String) -> [String]? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        var cells: [String] = [], current = "", escaped = false, sawPipe = false, endsWithPipe = false
        for c in trimmed {
            endsWithPipe = false
            if escaped { current.append(c); escaped = false; continue }
            if c == "\\" { current.append(c); escaped = true; continue }
            if c == "|" { cells.append(current); current = ""; sawPipe = true; endsWithPipe = true; continue }
            current.append(c)
        }
        guard sawPipe else { return nil }
        if !endsWithPipe { cells.append(current) }
        if trimmed.hasPrefix("|") { cells.removeFirst() }
        return cells.map { $0.trimmingCharacters(in: .whitespaces) }
    }

    static func isDelimiterRow(_ line: String) -> Bool {
        guard let cells = tableCells(line), !cells.isEmpty else { return false }
        return cells.allSatisfy { delimiterCell.firstMatch(in: $0, range: NSRange(location: 0, length: ($0 as NSString).length)) != nil }
    }

    /// A pipe table starting at `lines[start]`: its text (every cell ending in a newline) and how
    /// many lines it used. A header row, a delimiter row with as many cells, then rows until a
    /// line without a pipe.
    static func parseTable(_ lines: [String], at start: Int) -> (NSAttributedString, Int)? {
        guard start + 1 < lines.count, let header = tableCells(lines[start]), isDelimiterRow(lines[start + 1]),
              let delimiter = tableCells(lines[start + 1]), delimiter.count == header.count else { return nil }
        let alignments: [JotTable.Alignment] = delimiter.map {
            switch ($0.hasPrefix(":"), $0.hasSuffix(":")) {
            case (true, true): .center
            case (true, false): .left
            case (false, true): .right
            case (false, false): .none
            }
        }
        var rows = [header]
        var end = start + 2
        while end < lines.count, !lines[end].trimmingCharacters(in: .whitespaces).isEmpty, let row = tableCells(lines[end]) {
            rows.append(row)
            end += 1
        }
        let grid = rows.map { row in
            (0..<header.count).map { column in
                row.indices.contains(column) ? parseCell(row[column]) : NSAttributedString()
            }
        }
        let compact = !lines[start + 1].trimmingCharacters(in: .whitespaces).contains(" ")
        return (TableText.build(grid, alignments: alignments, fitsContent: compact), end - start)
    }

    private static func parseCell(_ raw: String) -> NSAttributedString {
        let text = raw.replacingOccurrences(of: "\\|", with: "|")
        let cell = NSMutableAttributedString(attributedString: parseInline(protectEscapes(text)))
        // <br> is a line break inside the cell (after inline parsing, so formats can span it).
        for pattern in ["<br>", "<br/>", "<br />"] {
            var range = (cell.string as NSString).range(of: pattern, options: .caseInsensitive)
            while range.location != NSNotFound {
                cell.replaceCharacters(in: range, with: TableStyle.lineBreak)
                range = (cell.string as NSString).range(of: pattern, options: .caseInsensitive)
            }
        }
        return cell
    }

    /// A table's Markdown lines.
    static func serializeTable(_ span: TableSpan, in text: NSAttributedString) -> [String] {
        let grid = TableText.grid(of: span, in: text)
        func row(_ cells: [String]) -> String { "| " + cells.joined(separator: " | ") + " |" }
        let rows = grid.map { cells in
            cells.map {
                serializeInline($0)
                    .replacingOccurrences(of: "|", with: "\\|")
                    .replacingOccurrences(of: TableStyle.lineBreak, with: "<br>")
            }
        }
        let delimiter = span.table.alignments.map { alignment -> String in
            switch alignment {
            case .none: "---"
            case .left: ":---"
            case .center: ":---:"
            case .right: "---:"
            }
        }
        var lines = [row(rows.first ?? [])]
        lines.append(span.table.fitsContent ? "|" + delimiter.joined(separator: "|") + "|" : row(delimiter))
        lines += rows.dropFirst().map(row)
        return lines
    }
}

// MARK: - Appearance

extension RichStyle {
    /// Sizes the columns of tables that fit their content: each as wide as its longest line
    /// (at least `minimumColumnWidth`), scaled down together if the table would be wider than
    /// the text.
    static func fitTableColumns(in storage: NSTextStorage) {
        let available = storage.layoutManagers.first?.textContainers.first?.size.width ?? 0
        let maxWidth = available > 1 ? available : 600
        let s = storage.string as NSString
        let font = font(block: .text, bold: true, italic: false, code: false)
        for span in TableText.spans(in: storage, touching: NSRange(location: 0, length: storage.length))
        where span.table.fitsContent {
            var widths = Array(repeating: TableStyle.minimumColumnWidth, count: span.table.columns)
            for cell in span.cells.indices {
                let lines = s.substring(with: span.content(cell, in: s)).components(separatedBy: TableStyle.lineBreak)
                let text = lines.map { ($0 as NSString).size(withAttributes: [.font: font]).width }.max() ?? 0
                let column = span.column(of: cell)
                widths[column] = max(widths[column], ceil(text) + 2 * TableStyle.paddingX + 2)
            }
            let total = widths.reduce(0, +)
            if total > maxWidth { widths = widths.map { floor($0 * maxWidth / total) } }
            span.table.setColumnWidths(widths)
        }
    }

    static func cellParagraphStyle(_ table: JotTable, row: Int, column: Int) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = Tokens.bodyLineSpacing
        style.textBlocks = [table.block(row: row, column: column)]
        switch table.alignments[min(column, table.alignments.count - 1)] {
        case .center: style.alignment = .center
        case .right: style.alignment = .right
        default: style.alignment = .natural
        }
        return style
    }
}

extension NoteLayoutManager {
    /// Cell and table frames in container coordinates (rows share one height).
    struct TableFrame {
        let span: TableSpan
        let columnEdges: [CGFloat]   // x of each column's left edge, then the table's right edge
        let rowEdges: [CGFloat]      // y of each row's top edge, then the table's bottom edge
        var rect: NSRect {
            let left: CGFloat = columnEdges.first ?? 0, right: CGFloat = columnEdges.last ?? 0
            let top: CGFloat = rowEdges.first ?? 0, bottom: CGFloat = rowEdges.last ?? 0
            return NSRect(x: left, y: top, width: right - left, height: bottom - top)
        }
        func rowRect(_ row: Int) -> NSRect {
            NSRect(x: rect.minX, y: rowEdges[row], width: rect.width, height: rowEdges[row + 1] - rowEdges[row])
        }
        func columnRect(_ column: Int) -> NSRect {
            NSRect(x: columnEdges[column], y: rect.minY, width: columnEdges[column + 1] - columnEdges[column], height: rect.height)
        }
    }

    func tableFrame(_ span: TableSpan) -> TableFrame? {
        guard let storage = textStorage, !span.cells.isEmpty else { return nil }
        ensureLayout(forCharacterRange: span.range)
        let columns = span.table.columns
        var minX = Array(repeating: CGFloat.greatestFiniteMagnitude, count: columns)
        var maxX = Array(repeating: -CGFloat.greatestFiniteMagnitude, count: columns)
        var top = Array(repeating: CGFloat.greatestFiniteMagnitude, count: span.rows)
        var bottom = Array(repeating: -CGFloat.greatestFiniteMagnitude, count: span.rows)
        for (i, cell) in span.cells.enumerated() {
            guard cell.location < storage.length,
                  let style = storage.attribute(.paragraphStyle, at: cell.location, effectiveRange: nil) as? NSParagraphStyle,
                  let block = style.textBlocks.first else { continue }
            let glyphs = glyphRange(forCharacterRange: cell, actualCharacterRange: nil)
            let bounds = boundsRect(for: block, glyphRange: glyphs)
            guard !bounds.isEmpty else { continue }
            let r = span.row(of: i), c = span.column(of: i)
            minX[c] = min(minX[c], bounds.minX); maxX[c] = max(maxX[c], bounds.maxX)
            top[r] = min(top[r], bounds.minY); bottom[r] = max(bottom[r], bounds.maxY)
        }
        guard minX.allSatisfy({ $0 < .greatestFiniteMagnitude }), top.allSatisfy({ $0 < .greatestFiniteMagnitude }) else { return nil }
        let columnEdges: [CGFloat] = minX + [maxX[columns - 1]]
        let rowEdges: [CGFloat] = top + [bottom[span.rows - 1]]
        return TableFrame(span: span, columnEdges: columnEdges, rowEdges: rowEdges)
    }

    /// Header fill, 1pt lines between cells, and a rounded 1pt outline.
    func drawTables(forCharacterRange characters: NSRange, at origin: NSPoint) {
        guard let storage = textStorage else { return }
        for span in TableText.spans(in: storage, touching: characters) {
            guard let frame = tableFrame(span) else { continue }
            let outer = frame.rect.offsetBy(dx: origin.x, dy: origin.y)
            let shape = NSBezierPath(roundedRect: outer.insetBy(dx: 0.5, dy: 0.5), xRadius: TableStyle.radius, yRadius: TableStyle.radius)
            NSGraphicsContext.saveGraphicsState()
            shape.addClip()
            NSTokens.tableHeader.setFill()
            frame.rowRect(0).offsetBy(dx: origin.x, dy: origin.y).fill()
            NSTokens.border.setFill()
            for x in frame.columnEdges.dropFirst().dropLast() {
                NSRect(x: origin.x + x - 0.5, y: outer.minY, width: 1, height: outer.height).fill()
            }
            for y in frame.rowEdges.dropFirst().dropLast() {
                NSRect(x: outer.minX, y: origin.y + y - 0.5, width: outer.width, height: 1).fill()
            }
            NSGraphicsContext.restoreGraphicsState()
            NSTokens.border.setStroke()
            shape.lineWidth = 1
            shape.stroke()
        }
    }
}

// MARK: - Editing

@MainActor
enum TableEditing {
    /// Set while Jot itself rebuilds a table, so the change guard lets it through.
    private(set) static var restructuring = false

    static func context(in textView: NSTextView) -> (span: TableSpan, cell: Int)? {
        guard let storage = textView.textStorage else { return nil }
        let location = textView.selectedRange().location
        guard let span = TableText.span(at: location, in: storage), let cell = span.cellIndex(containing: location) else { return nil }
        return (span, cell)
    }

    static func moveTo(cell: Int, of table: JotTable, in textView: NSTextView, selectAll: Bool = false) {
        guard let storage = textView.textStorage, let span = TableText.span(of: table, in: storage),
              span.cells.indices.contains(cell) else { return }
        let content = span.content(cell, in: storage.string as NSString)
        textView.setSelectedRange(selectAll ? content : NSRange(location: NSMaxRange(content), length: 0))
        textView.scrollRangeToVisible(content)
    }

    /// Replaces a table's text (undoably) with a rebuilt one, then puts the cursor in `cell`.
    @discardableResult
    static func replace(_ span: TableSpan, with text: NSAttributedString, in textView: NSTextView,
                        action: String, cell: Int?) -> JotTable? {
        guard let storage = textView.textStorage else { return nil }
        restructuring = true
        defer { restructuring = false }
        guard textView.shouldChangeText(in: span.range, replacementString: text.string) else { return nil }
        storage.replaceCharacters(in: span.range, with: text)
        textView.didChangeText()
        textView.undoManager?.setActionName(action)
        let table = text.length > 0 ? TableText.table(at: 0, in: text) : nil
        if let table, let cell { moveTo(cell: cell, of: table, in: textView) }
        return table
    }

    static func rebuild(_ span: TableSpan, in textView: NSTextView, action: String,
                        alignments: [JotTable.Alignment]? = nil, fitsContent: Bool? = nil,
                        cell: (_ rows: Int, _ columns: Int) -> Int?,
                        _ change: (inout [[NSAttributedString]]) -> Void) {
        guard let storage = textView.textStorage else { return }
        var grid = TableText.grid(of: span, in: storage)
        change(&grid)
        let text = TableText.build(grid, alignments: alignments ?? span.table.alignments,
                                   fitsContent: fitsContent ?? span.table.fitsContent)
        let columns = max(grid.map(\.count).max() ?? 1, 1)
        replace(span, with: text, in: textView, action: action, cell: cell(grid.count, columns))
    }

    // MARK: Insert / delete

    /// Inserts a 3×3 table (header row first) in place of an empty paragraph, or after the
    /// current one, with a paragraph after it to carry on writing in.
    static func insertTable(in textView: NSTextView, rows: Int = 3, columns: Int = 3) {
        guard let storage = textView.textStorage, context(in: textView) == nil else { NSSound.beep(); return }
        let s = storage.string as NSString
        let selection = textView.selectedRange()
        let paragraph = RichDocument.paragraphs(in: s, touching: NSRange(location: selection.location, length: 0)).first
            ?? NSRange(location: s.length, length: 0)
        let table = TableText.empty(rows: rows, columns: columns)
        let text = NSMutableAttributedString()
        var range: NSRange
        let paragraphIsEmpty = paragraph.length == 0
        if paragraphIsEmpty {
            range = paragraph   // replaces the empty line (its newline, if any, stays after the table)
            text.append(table)
            if NSMaxRange(paragraph) >= s.length {   // nothing after: add a line to write in
                text.append(NSAttributedString(string: "", attributes: RichStyle.typingAttributes(for: .text)))
            }
        } else {
            let end = NSMaxRange(paragraph)
            range = NSRange(location: end, length: 0)
            text.append(NSAttributedString(string: "\n", attributes: storage.attributes(at: paragraph.location, effectiveRange: nil)))
            text.append(table)
            if end < s.length {
                // The newline that ended the paragraph now ends the table's last cell: drop it.
                range.length = 1
            }
        }
        restructuring = true
        defer { restructuring = false }
        guard textView.shouldChangeText(in: range, replacementString: text.string) else { return }
        storage.replaceCharacters(in: range, with: text)
        textView.didChangeText()
        textView.undoManager?.setActionName("Insert Table")
        if let span = TableText.span(at: range.location + (paragraphIsEmpty ? 0 : 1), in: storage) {
            moveTo(cell: 0, of: span.table, in: textView)
        }
    }

    static func deleteTable(_ span: TableSpan, in textView: NSTextView) {
        guard let storage = textView.textStorage else { return }
        restructuring = true
        defer { restructuring = false }
        guard textView.shouldChangeText(in: span.range, replacementString: "") else { return }
        storage.replaceCharacters(in: span.range, with: "")
        textView.didChangeText()
        textView.undoManager?.setActionName("Delete Table")
        textView.setSelectedRange(NSRange(location: min(span.range.location, storage.length), length: 0))
    }

    static func insertRow(_ span: TableSpan, at row: Int, in textView: NSTextView) {
        let columns = span.table.columns
        rebuild(span, in: textView, action: "Insert Row", cell: { _, _ in row * columns }) {
            $0.insert(Array(repeating: NSAttributedString(), count: columns), at: min(row, $0.count))
        }
    }

    static func deleteRow(_ span: TableSpan, _ row: Int, in textView: NSTextView) {
        guard span.rows > 1 else { return deleteTable(span, in: textView) }
        rebuild(span, in: textView, action: "Delete Row", cell: { rows, columns in min(row, rows - 1) * columns }) {
            $0.remove(at: row)
        }
    }

    static func moveRow(_ span: TableSpan, from: Int, to: Int, in textView: NSTextView) {
        guard from != to, (0..<span.rows).contains(from) else { return }
        let target = min(max(to, 0), span.rows - 1)
        rebuild(span, in: textView, action: "Move Row", cell: { _, columns in target * columns }) {
            let moved = $0.remove(at: from)
            $0.insert(moved, at: target)
        }
    }

    static func insertColumn(_ span: TableSpan, at column: Int, in textView: NSTextView) {
        var alignments = span.table.alignments
        alignments.insert(.none, at: min(column, alignments.count))
        rebuild(span, in: textView, action: "Insert Column", alignments: alignments, cell: { _, _ in column }) {
            for r in $0.indices { $0[r].insert(NSAttributedString(), at: min(column, $0[r].count)) }
        }
    }

    static func deleteColumn(_ span: TableSpan, _ column: Int, in textView: NSTextView) {
        guard span.table.columns > 1 else { return deleteTable(span, in: textView) }
        var alignments = span.table.alignments
        alignments.remove(at: column)
        rebuild(span, in: textView, action: "Delete Column", alignments: alignments,
                cell: { _, columns in min(column, columns - 1) }) {
            for r in $0.indices { $0[r].remove(at: column) }
        }
    }

    static func moveColumn(_ span: TableSpan, from: Int, to: Int, in textView: NSTextView) {
        guard from != to, (0..<span.table.columns).contains(from), (0..<span.table.columns).contains(to) else { return }
        var alignments = span.table.alignments
        alignments.insert(alignments.remove(at: from), at: to)
        rebuild(span, in: textView, action: "Move Column", alignments: alignments, cell: { _, _ in to }) {
            for r in $0.indices { $0[r].insert($0[r].remove(at: from), at: to) }
        }
    }

    static func align(_ span: TableSpan, column: Int, _ alignment: JotTable.Alignment, in textView: NSTextView) {
        var alignments = span.table.alignments
        alignments[column] = alignment
        rebuild(span, in: textView, action: "Align Column", alignments: alignments, cell: { _, _ in column }) { _ in }
    }

    /// The ↔ control: columns as wide as their text, or sharing the full width.
    static func setFitsContent(_ span: TableSpan, _ fits: Bool, in textView: NSTextView) {
        guard span.table.fitsContent != fits else { return }
        let cell = context(in: textView).map(\.cell)
        rebuild(span, in: textView, action: fits ? "Fit Table to Content" : "Full-Width Table", fitsContent: fits,
                cell: { _, _ in cell }) { _ in }
    }

    // MARK: Keys

    /// Tab / Shift-Tab between cells (Tab in the last cell adds a row), Return as a line break
    /// in the cell, and Backspace / Delete that stop at the cell's edges. Nil when the cursor
    /// isn't in a table.
    static func command(_ selector: Selector, in textView: NSTextView) -> Bool? {
        guard let storage = textView.textStorage, let (span, cell) = context(in: textView) else { return nil }
        let s = storage.string as NSString
        let selection = textView.selectedRange()
        let content = span.content(cell, in: s)
        switch selector {
        case #selector(NSResponder.insertTab(_:)):
            if cell + 1 < span.cells.count {
                moveTo(cell: cell + 1, of: span.table, in: textView)
            } else {
                insertRow(span, at: span.rows, in: textView)
            }
            return true
        case #selector(NSResponder.insertBacktab(_:)):
            if cell > 0 { moveTo(cell: cell - 1, of: span.table, in: textView) }
            return true
        case #selector(NSResponder.insertNewline(_:)), #selector(NSResponder.insertLineBreak(_:)),
             #selector(NSResponder.insertParagraphSeparator(_:)):
            // At the very start of a table that opens the note there's no line above to click
            // into: Return there makes one.
            if cell == 0, span.range.location == 0, selection == NSRange(location: 0, length: 0) {
                restructuring = true
                defer { restructuring = false }
                let line = NSAttributedString(string: "\n", attributes: RichStyle.typingAttributes(for: .text))
                if textView.shouldChangeText(in: selection, replacementString: line.string) {
                    storage.replaceCharacters(in: selection, with: line)
                    textView.didChangeText()
                    textView.setSelectedRange(NSRange(location: 0, length: 0))
                    textView.typingAttributes = RichStyle.typingAttributes(for: .text)
                }
                return true
            }
            textView.insertText(TableStyle.lineBreak, replacementRange: selection)
            return true
        case #selector(NSResponder.deleteBackward(_:)):
            guard selection.length == 0, selection.location == content.location else { return false }
            let allEmpty = span.cells.indices.allSatisfy { span.content($0, in: s).length == 0 }
            if allEmpty { deleteTable(span, in: textView) }
            return true   // never merge into the previous cell or line
        case #selector(NSResponder.deleteForward(_:)):
            guard selection.length == 0, selection.location == NSMaxRange(content) else { return false }
            return true
        default:
            return nil
        }
    }

    // MARK: Change guard

    /// Keeps edits from breaking a table's cells apart or merging text into them. Runs for every
    /// change the text view makes; returns false when it did the change itself (or refused it).
    static func allowChange(in range: NSRange, replacement: String?, textView: NSTextView) -> Bool {
        guard !restructuring, let replacement, let storage = textView.textStorage else { return true }
        let s = storage.string as NSString
        let end = NSMaxRange(range)
        let touched = TableText.spans(in: storage, touching: range)
        let containing = range.length == 0 ? TableText.span(at: range.location, in: storage) : nil

        // Typing or pasting inside one cell: newlines become line breaks.
        if let span = containing ?? touched.first, touched.count <= 1,
           let first = span.cellIndex(containing: range.location),
           NSMaxRange(range) <= NSMaxRange(span.content(first, in: s)) {
            let mapped = mapNewlines(replacement)
            guard mapped != replacement else { return true }
            perform(in: textView) { textView.insertText(mapped, replacementRange: range) }
            return false
        }
        guard range.length > 0 else { return true }

        // A selection inside one table across cells: clear what's selected in each cell.
        if touched.count == 1, let span = touched.first, range.location >= span.range.location, end <= NSMaxRange(span.range),
           !(range.location == span.range.location && end == NSMaxRange(span.range)) {
            perform(in: textView) {
                restructuring = true
                defer { restructuring = false }
                textView.undoManager?.beginUndoGrouping()
                for cell in span.cells.indices.reversed() {
                    let part = NSIntersectionRange(span.content(cell, in: s), range)
                    guard part.length > 0, textView.shouldChangeText(in: part, replacementString: "") else { continue }
                    storage.replaceCharacters(in: part, with: "")
                    textView.didChangeText()
                }
                textView.undoManager?.endUndoGrouping()
                restructuring = false
                textView.setSelectedRange(NSRange(location: range.location, length: 0))
                if !replacement.isEmpty { textView.insertText(mapNewlines(replacement), replacementRange: textView.selectedRange()) }
            }
            return false
        }

        // Anything else may only take whole tables with it.
        guard touched.allSatisfy({ $0.range.location >= range.location && NSMaxRange($0.range) <= end }) else {
            NSSound.beep()
            return false
        }
        // …and mustn't leave text running into the table that follows.
        if end < s.length, TableText.table(at: end, in: storage) != nil, !replacement.hasSuffix("\n"),
           !(replacement.isEmpty && (range.location == 0 || s.character(at: range.location - 1) == 10)) {
            perform(in: textView) {
                restructuring = true
                defer { restructuring = false }
                let attributes = range.location > 0 ? storage.attributes(at: range.location - 1, effectiveRange: nil)
                    : RichStyle.typingAttributes(for: .text)
                let text = NSAttributedString(string: replacement + "\n", attributes: attributes.filter { $0.key != .qnTableCell })
                guard textView.shouldChangeText(in: range, replacementString: text.string) else { return }
                storage.replaceCharacters(in: range, with: text)
                textView.didChangeText()
                textView.setSelectedRange(NSRange(location: range.location + (replacement as NSString).length, length: 0))
            }
            return false
        }
        return true
    }

    private static func mapNewlines(_ text: String) -> String {
        text.replacingOccurrences(of: "\r\n", with: TableStyle.lineBreak)
            .replacingOccurrences(of: "\n", with: TableStyle.lineBreak)
            .replacingOccurrences(of: "\r", with: TableStyle.lineBreak)
            .replacingOccurrences(of: "\u{2029}", with: TableStyle.lineBreak)
    }

    /// Runs an edit after the text view has finished asking about the one it was making.
    private static func perform(in textView: NSTextView, _ edit: @escaping @MainActor () -> Void) {
        DispatchQueue.main.async { [weak textView] in
            guard textView != nil else { return }
            edit()
        }
    }

    /// Typing attributes that match where the cursor is: a cell's outside a table never leak
    /// into the text after it, and an empty cell types as a cell.
    static func fixTypingAttributes(in textView: NSTextView) {
        guard let storage = textView.textStorage else { return }
        let selection = textView.selectedRange()
        let here = TableText.table(at: selection.location, in: storage)
        let typing = textView.typingAttributes[.qnTableCell] as? JotTable
        if let here, typing !== here {
            var attributes = storage.attributes(at: selection.location, effectiveRange: nil)
            attributes.removeValue(forKey: .attachment)
            textView.typingAttributes = attributes
        } else if here == nil, typing != nil {
            textView.typingAttributes = RichStyle.typingAttributes(for: .text)
        }
    }
}

// MARK: - Hover handles

/// The row grip, column pill and table "⋯" button that appear over a table under the pointer.
@MainActor
final class TableHandles {
    private weak var textView: NSTextView?
    private let rowGrip = TableHandleView(kind: .row)
    private let columnPill = TableHandleView(kind: .column)
    private let more = TableHandleView(kind: .more)
    private let resize = TableHandleView(kind: .resize)
    private let dropIndicator = NSView()
    private var table: JotTable?
    private var row = 0, column = 0

    init(textView: NSTextView) {
        self.textView = textView
        for handle in [rowGrip, columnPill, more, resize] {
            handle.isHidden = true
            textView.addSubview(handle)
        }
        rowGrip.toolTip = "Click for row options · drag to move"
        columnPill.toolTip = "Click for column options"
        more.toolTip = "Table options"
        rowGrip.onClick = { [weak self] in self?.openRowMenu() }
        columnPill.onClick = { [weak self] in self?.openColumnMenu() }
        more.onClick = { [weak self] in self?.openTableMenu() }
        resize.onClick = { [weak self] in
            guard let self, let textView = self.textView, let span = self.currentSpan() else { return }
            TableEditing.setFitsContent(span, !span.table.fitsContent, in: textView)
            self.table = TableText.span(at: span.range.location, in: textView.textStorage!)?.table
            self.refresh()
        }
        rowGrip.onDrag = { [weak self] point, phase in self?.dragRow(to: point, phase) }
        dropIndicator.wantsLayer = true
        dropIndicator.layer?.cornerRadius = 1
        dropIndicator.isHidden = true
        textView.addSubview(dropIndicator)
    }

    private var menuOpen: Bool { OverlayCenter.shared.dropdown?.id.hasPrefix("table-") == true }

    /// Shows the handles for the cell under `point` (text view coordinates), or hides them.
    func update(at point: NSPoint?) {
        guard !menuOpen, !rowGrip.dragging else { return }
        guard let textView, let layout = textView.layoutManager as? NoteLayoutManager, let storage = textView.textStorage,
              let point else { return hide() }
        let origin = textView.textContainerOrigin
        let p = NSPoint(x: point.x - origin.x, y: point.y - origin.y)
        for span in TableText.spans(in: storage, touching: NSRange(location: 0, length: storage.length)) {
            guard let frame = layout.tableFrame(span), frame.rect.insetBy(dx: -4, dy: -10).contains(p) else { continue }
            let column = (0..<span.table.columns).last { frame.columnEdges[$0] <= p.x } ?? 0
            let row = (0..<span.rows).last { frame.rowEdges[$0] <= p.y } ?? 0
            show(span.table, frame: frame, row: row, column: column)
            return
        }
        hide()
    }

    func hide() {
        guard !menuOpen, !rowGrip.dragging else { return }
        table = nil
        for handle in [rowGrip, columnPill, more, resize] { handle.isHidden = true }
    }

    /// Re-places the handles after the text changed (or hides them if their table is gone).
    func refresh() {
        guard let table, let textView, let storage = textView.textStorage,
              let layout = textView.layoutManager as? NoteLayoutManager,
              let span = TableText.span(of: table, in: storage), let frame = layout.tableFrame(span),
              row < span.rows, column < table.columns else { return hide() }
        show(table, frame: frame, row: row, column: column)
    }

    private func show(_ table: JotTable, frame: NoteLayoutManager.TableFrame, row: Int, column: Int) {
        guard let textView else { return }
        self.table = table
        self.row = row
        self.column = column
        let origin = textView.textContainerOrigin
        let rowRect = frame.rowRect(row).offsetBy(dx: origin.x, dy: origin.y)
        let columnRect = frame.columnRect(column).offsetBy(dx: origin.x, dy: origin.y)
        let outer = frame.rect.offsetBy(dx: origin.x, dy: origin.y)
        rowGrip.frame = NSRect(x: outer.minX + 1, y: rowRect.midY - 10, width: 9, height: 20).integral
        columnPill.frame = NSRect(x: columnRect.midX - 12, y: outer.minY - 5, width: 24, height: 10).integral
        more.frame = NSRect(x: outer.maxX - 30, y: outer.minY - 8, width: 24, height: 16).integral
        resize.frame = NSRect(x: outer.maxX - 30, y: outer.maxY - 8, width: 24, height: 16).integral
        resize.toolTip = table.fitsContent ? "Make full width" : "Fit to content"
        for handle in [rowGrip, columnPill, more, resize] { handle.isHidden = false }
    }

    private func currentSpan() -> TableSpan? {
        guard let table, let storage = textView?.textStorage else { return nil }
        return TableText.span(of: table, in: storage)
    }

    // MARK: Menus

    private func open(_ id: String, from handle: TableHandleView, entries: [DropdownEntry]) {
        guard let window = handle.window, let content = window.contentView else { return }
        let inWindow = handle.convert(handle.bounds, to: nil)
        let anchor = CGRect(x: inWindow.minX, y: content.bounds.height - inWindow.maxY,
                            width: inWindow.width, height: inWindow.height)
        handle.isOpen = true
        withAnimation(Motion.easeOut(0.16)) {
            OverlayCenter.shared.toggle(DropdownRequest(id: id, anchor: anchor, minWidth: 190, entries: entries))
        }
        watchMenuClose(handle)
    }

    /// Clears the handle's pressed look once its dropdown closes.
    private func watchMenuClose(_ handle: TableHandleView) {
        withObservationTracking {
            _ = OverlayCenter.shared.dropdown?.id
        } onChange: { [weak self, weak handle] in
            DispatchQueue.main.async {
                guard let self, let handle else { return }
                if self.menuOpen { self.watchMenuClose(handle); return }
                handle.isOpen = false
                self.refresh()
            }
        }
    }

    private func item(_ title: String, _ icon: String, destructive: Bool = false, checked: Bool = false,
                      _ action: @escaping @MainActor (TableSpan, NSTextView) -> Void) -> DropdownEntry {
        .item(DropdownItem(title: title, icon: icon, checked: checked, destructive: destructive) { [weak self] in
            guard let self, let textView = self.textView, let span = self.currentSpan() else { return }
            textView.window?.makeFirstResponder(textView)
            action(span, textView)
            self.hide()
        })
    }

    private func openRowMenu() {
        guard let span = currentSpan() else { return }
        let row = self.row
        open("table-row", from: rowGrip, entries: [
            item("Insert Row Above", "arrow.up.to.line") { TableEditing.insertRow($0, at: row, in: $1) },
            item("Insert Row Below", "arrow.down.to.line") { TableEditing.insertRow($0, at: row + 1, in: $1) },
        ] + (row > 0 ? [item("Move Row Up", "arrow.up") { TableEditing.moveRow($0, from: row, to: row - 1, in: $1) }] : [])
          + (row < span.rows - 1 ? [item("Move Row Down", "arrow.down") { TableEditing.moveRow($0, from: row, to: row + 1, in: $1) }] : [])
          + [.divider, item("Delete Row", "trash", destructive: true) { TableEditing.deleteRow($0, row, in: $1) }])
    }

    private func openColumnMenu() {
        guard let span = currentSpan() else { return }
        let column = self.column
        let alignment = span.table.alignments[column]
        open("table-column", from: columnPill, entries: [
            item("Insert Column Left", "arrow.left.to.line") { TableEditing.insertColumn($0, at: column, in: $1) },
            item("Insert Column Right", "arrow.right.to.line") { TableEditing.insertColumn($0, at: column + 1, in: $1) },
        ] + (column > 0 ? [item("Move Column Left", "arrow.left") { TableEditing.moveColumn($0, from: column, to: column - 1, in: $1) }] : [])
          + (column < span.table.columns - 1 ? [item("Move Column Right", "arrow.right") { TableEditing.moveColumn($0, from: column, to: column + 1, in: $1) }] : [])
          + [.divider,
             item("Align Left", "text.alignleft", checked: alignment == .none || alignment == .left) { TableEditing.align($0, column: column, .none, in: $1) },
             item("Align Center", "text.aligncenter", checked: alignment == .center) { TableEditing.align($0, column: column, .center, in: $1) },
             item("Align Right", "text.alignright", checked: alignment == .right) { TableEditing.align($0, column: column, .right, in: $1) },
             .divider,
             item("Delete Column", "trash", destructive: true) { TableEditing.deleteColumn($0, column, in: $1) }])
    }

    private func openTableMenu() {
        open("table-more", from: more, entries: [
            item("Add Row", "plus") { TableEditing.insertRow($0, at: $0.rows, in: $1) },
            item("Add Column", "plus") { TableEditing.insertColumn($0, at: $0.table.columns, in: $1) },
            .divider,
            item("Full Width", "arrow.left.and.right", checked: table?.fitsContent == false) { TableEditing.setFitsContent($0, false, in: $1) },
            item("Fit to Content", "arrow.right.and.line.vertical.and.arrow.left", checked: table?.fitsContent == true) {
                TableEditing.setFitsContent($0, true, in: $1)
            },
            .divider,
            item("Delete Table", "trash", destructive: true) { span, textView in TableEditing.deleteTable(span, in: textView) },
        ])
    }

    // MARK: Row drag

    private var dropRow: Int?

    private func dragRow(to point: NSPoint, _ phase: TableHandleView.DragPhase) {
        guard let textView, let span = currentSpan(), let layout = textView.layoutManager as? NoteLayoutManager,
              let frame = layout.tableFrame(span) else { return }
        let origin = textView.textContainerOrigin
        let y = point.y - origin.y
        // The gap nearest the pointer (0 = above the first row … rows = below the last).
        let gap = (0...span.rows).min { abs(frame.rowEdges[$0] - y) < abs(frame.rowEdges[$1] - y) } ?? row
        switch phase {
        case .moved:
            dropRow = gap
            let outer = frame.rect.offsetBy(dx: origin.x, dy: origin.y)
            dropIndicator.layer?.backgroundColor = NSTokens.text.cgColor
            dropIndicator.frame = NSRect(x: outer.minX, y: origin.y + frame.rowEdges[gap] - 1, width: outer.width, height: 2)
            dropIndicator.isHidden = gap == row || gap == row + 1
        case .ended:
            dropIndicator.isHidden = true
            if let target = dropRow, target != row, target != row + 1 {
                TableEditing.moveRow(span, from: row, to: target > row ? target - 1 : target, in: textView)
            }
            dropRow = nil
            hide()
        }
    }
}

/// One table handle: a small bordered pill with dots, darker on hover and while its menu is open.
final class TableHandleView: NSView {
    enum Kind { case row, column, more, resize }
    enum DragPhase { case moved, ended }

    let kind: Kind
    var onClick: (() -> Void)?
    var onDrag: ((NSPoint, DragPhase) -> Void)?
    var isOpen = false { didSet { needsDisplay = true } }
    private(set) var dragging = false
    private var hovering = false { didSet { needsDisplay = true } }

    init(kind: Kind) {
        self.kind = kind
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .cursorUpdate, .activeInKeyWindow, .inVisibleRect],
                                       owner: self))
    }

    override func mouseEntered(with event: NSEvent) {
        hovering = true
        NSCursor.pointingHand.set()
    }
    override func mouseExited(with event: NSEvent) { hovering = false }
    /// A pointing hand: the handles are buttons.
    override func cursorUpdate(with event: NSEvent) { NSCursor.pointingHand.set() }

    override func draw(_ dirtyRect: NSRect) {
        let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: min(bounds.width, bounds.height) / 2,
                                 yRadius: min(bounds.width, bounds.height) / 2)
        (hovering || isOpen || dragging ? NSTokens.handleActive : NSTokens.bg).setFill()
        shape.fill()
        NSTokens.border.setStroke()
        shape.lineWidth = 1
        shape.stroke()
        NSTokens.textSecondary.setFill()
        if kind == .resize {
            NSBezierPath.defaultLineWidth = 1
            let path = NSBezierPath()
            let y = bounds.midY, left = bounds.midX - 6, right = bounds.midX + 6
            path.move(to: NSPoint(x: left, y: y)); path.line(to: NSPoint(x: right, y: y))
            path.move(to: NSPoint(x: left + 3, y: y - 3)); path.line(to: NSPoint(x: left, y: y)); path.line(to: NSPoint(x: left + 3, y: y + 3))
            path.move(to: NSPoint(x: right - 3, y: y - 3)); path.line(to: NSPoint(x: right, y: y)); path.line(to: NSPoint(x: right - 3, y: y + 3))
            path.lineWidth = 1.25
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            NSTokens.textSecondary.setStroke()
            path.stroke()
            return
        }
        let dot: CGFloat = 2
        let points: [NSPoint] = switch kind {
        case .row: [-1, 0, 1].flatMap { dy in [-1.5, 1.5].map { NSPoint(x: bounds.midX + $0, y: bounds.midY + dy * 4) } }
        case .column: [-1, 0, 1].flatMap { dx in [-1.5, 1.5].map { NSPoint(x: bounds.midX + dx * 4, y: bounds.midY + $0) } }
        case .more: [-1, 0, 1].map { NSPoint(x: bounds.midX + $0 * 5, y: bounds.midY) }
        case .resize: []
        }
        for p in points {
            NSBezierPath(ovalIn: NSRect(x: p.x - dot / 2, y: p.y - dot / 2, width: dot, height: dot)).fill()
        }
    }

    override func mouseDown(with event: NSEvent) {
        guard let window, let superview else { return }
        let start = event.locationInWindow
        var dragged = false
        // Track until mouse-up: a drag (grip only) moves the row, anything else is a click.
        while let next = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            let point = superview.convert(next.locationInWindow, from: nil)
            if next.type == .leftMouseUp {
                if dragged {
                    dragging = false
                    onDrag?(point, .ended)
                }
                break
            }
            guard onDrag != nil else { continue }
            if !dragged, hypot(next.locationInWindow.x - start.x, next.locationInWindow.y - start.y) > 3 {
                dragged = true
                dragging = true
                NSCursor.closedHand.set()
            }
            if dragged { onDrag?(point, .moved) }
        }
        needsDisplay = true
        if !dragged { onClick?() } else { NSCursor.arrow.set() }
    }
}
