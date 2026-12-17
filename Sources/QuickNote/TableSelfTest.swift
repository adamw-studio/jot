import AppKit
import SwiftUI

// MARK: - Table self-test (dev aid)

/// `QuickNote --table-check out.png [--dark]` checks tables offscreen: Markdown round trips
/// (samples, plus every saved note, read-only), editing in a real body editor, and a picture of
/// a table with a selection and its hover handles. Prints PASS/FAIL lines; exits 1 on a failure.
@MainActor
enum TableSelfTest {
    private static var failures = 0

    private static func check(_ ok: Bool, _ name: String, _ detail: @autoclosure () -> String = "") {
        if !ok { failures += 1 }
        print(ok ? "PASS" : "FAIL", name, ok ? "" : detail())
    }

    static func run(snapshot path: String, mode: AppearanceMode) {
        _ = NSApplication.shared
        mode.apply()
        // With tables switched off (the app today), every saved note, tables included, must
        // come back exactly as it was, and no table is drawn.
        RichMarkdown.tablesEnabled = false
        tablesOff()
        RichMarkdown.tablesEnabled = true
        defer { RichMarkdown.tablesEnabled = false }
        roundTrips()
        savedNotes()
        editing(snapshot: path, mode: mode)
        print(failures == 0 ? "ALL PASSED" : "\(failures) FAILED")
        exit(failures == 0 ? 0 : 1)
    }

    private static func roundTrip(_ markdown: String) -> String {
        let storage = NSTextStorage(attributedString: RichMarkdown.parse(markdown))
        RichStyle.render(storage)
        return RichMarkdown.serialize(storage)
    }

    private static func roundTrips() {
        let samples = [
            "Plain\n# Heading\n- a\n- [x] done\n1. one\n> quote\n**bold** *it* ~~s~~ `c`\n",
            "| App | What | Where |\n| --- | --- | --- |\n| Keep | Nothing | Back |\n| Bear | Tags | None |\n",
            "Intro\n| a | b |\n| :--- | ---: |\n| **x** | `y` |\nAfter\n",
            "| h |\n| :---: |\n| one<br>two |\n| a \\| b |\n",
            "| a | b |\n| --- | --- |\n|  | x |\n\n\nend",
            "| fit | b |\n|:---|---:|\n| x | y |\n",
            "| a |\n| --- |\n| x |\nnot \\| a row\n",
        ]
        for (i, sample) in samples.enumerated() {
            let out = roundTrip(sample)
            check(out == sample, "round trip sample \(i)", "\n--- in\n\(sample)\n--- out\n\(out)")
        }
        // Rows with a missing cell are padded; a table at the very end gains its newline.
        check(roundTrip("a|b\n-|-\n1|") == "| a | b |\n|---|---|\n| 1 |  |\n", "normalises a loose table (compact = fit)",
              roundTrip("a|b\n-|-\n1|"))
        // A table that ends the note gains a trailing newline (its last cell always has one).
        check(roundTrip("| a |\n| --- |") == "| a |\n| --- |\n", "table at the very end")
        // Plain text that looks like a table header + delimiter is escaped so it stays text.
        let lookalike = NSTextStorage(string: "a | b\n|---|---|\nc")
        lookalike.addAttribute(.qnBlock, value: BlockKind.text.rawValue, range: NSRange(location: 0, length: lookalike.length))
        let escaped = RichMarkdown.serialize(lookalike)
        check(TableText.spans(in: RichMarkdown.parse(escaped), touching: NSRange(location: 0, length: 30)).isEmpty
              && RichMarkdown.parse(escaped).string == lookalike.string, "table-like text stays text", escaped)
        let parsed = RichMarkdown.parse("| a | b |\n| --- | --- |\n| c | d |\nx")
        check(TableText.span(at: 0, in: parsed)?.cells.count == 4, "parses 4 cells")
        check(TableText.table(at: parsed.length - 1, in: parsed) == nil, "text after table is not a cell")
        // Pipes in plain text that aren't a table stay text.
        check(TableText.table(at: 0, in: RichMarkdown.parse("a | b\nnext")) == nil, "pipe line without delimiter is text")
    }

    private static func tablesOff() {
        let sample = "Intro\n\n| Key | What it does |\n| --- | --- |\n| Tab | Next cell |\n\nAfter"
        let parsed = RichMarkdown.parse(sample)
        var cells = 0
        parsed.enumerateAttribute(.qnTableCell, in: NSRange(location: 0, length: parsed.length)) { v, _, _ in if v != nil { cells += 1 } }
        check(cells == 0, "tables off: a pipe table shows as plain lines", "\(cells) table cells")
        check(roundTrip(sample) == sample, "tables off: a pipe table saves back unchanged", roundTrip(sample))
        var changed = 0
        let bodies = savedBodies()
        for body in bodies where roundTrip(body) != body { changed += 1 }
        check(changed == 0, "tables off: every saved note loads unchanged (\(bodies.count) notes)", "\(changed) notes changed")
    }

    private static func savedBodies() -> [String] {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("QuickNote", isDirectory: true)
        var bodies: [String] = []
        for name in ["notes.json", "trash.json"] {
            guard let data = try? Data(contentsOf: dir.appendingPathComponent(name)),
                  let array = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { continue }
            for entry in array {
                if let body = entry["body"] as? String { bodies.append(body) }
                if let note = entry["note"] as? [String: Any], let body = note["body"] as? String { bodies.append(body) }
            }
        }
        return bodies
    }

    /// Every saved note (and deleted note) must come back exactly as it was, unless it already
    /// holds a pipe table (which now loads as a table and may be re-spaced).
    private static func savedNotes() {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("QuickNote", isDirectory: true)
        var bodies: [String] = []
        for name in ["notes.json", "trash.json"] {
            guard let data = try? Data(contentsOf: dir.appendingPathComponent(name)),
                  let array = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { continue }
            for entry in array {
                if let body = entry["body"] as? String { bodies.append(body) }
                if let note = entry["note"] as? [String: Any], let body = note["body"] as? String { bodies.append(body) }
            }
        }
        var changed = 0, withTables = 0
        for body in bodies {
            let lines = body.components(separatedBy: "\n")
            if lines.indices.contains(where: { $0 + 1 < lines.count && RichMarkdown.parseTable(lines, at: $0) != nil }) {
                withTables += 1
                continue
            }
            if roundTrip(body) != body { changed += 1 }
        }
        check(changed == 0, "saved notes load unchanged (\(bodies.count) notes, \(withTables) with pipe tables skipped)",
              "\(changed) notes changed")
    }

    // MARK: Editing

    private static func editing(snapshot path: String, mode: AppearanceMode) {
        let formatter = RichFormatter()
        var markdown = "Intro"
        let binding = Binding(get: { markdown }, set: { markdown = $0 })
        let host = NSHostingView(rootView: RichTextEditor(text: binding, focusRequest: 0, formatter: formatter,
                                                          selectionRect: .constant(nil))
            .frame(width: 560, height: 420)
            .background(Tokens.bg))
        host.frame = NSRect(x: 0, y: 0, width: 560, height: 420)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        window.appearance = mode.nsAppearance
        settle()
        guard let textView = find(RichTextView.self, in: host) else { return check(false, "editor found") }
        window.makeFirstResponder(textView)
        func command(_ s: Selector) { textView.doCommand(by: s); settle() }
        func type(_ s: String) { textView.insertText(s, replacementRange: textView.selectedRange()); settle() }

        textView.setSelectedRange(NSRange(location: 5, length: 0))
        formatter.setBlock(.table)
        settle()
        check(markdown == "Intro\n|  |  |  |\n| --- | --- | --- |\n|  |  |  |\n|  |  |  |\n", "inserts a 3×3 table after the line", markdown)
        check(formatter.block == .table, "format bar shows Table in a cell")

        type("App"); command(#selector(NSResponder.insertTab(_:)))
        type("What"); command(#selector(NSResponder.insertTab(_:)))
        type("Where"); command(#selector(NSResponder.insertTab(_:)))
        type("Keep"); command(#selector(NSResponder.insertNewline(_:))); type("Notes")
        command(#selector(NSResponder.insertBacktab(_:)))
        command(#selector(NSResponder.insertTab(_:)))
        command(#selector(NSResponder.insertTab(_:)))
        type("Waits")
        check(markdown.contains("| App | What | Where |") && markdown.contains("| Keep<br>Notes | Waits |  |"),
              "typing, Tab, Shift-Tab and Return in cells", markdown)

        // Backspace at a cell's start doesn't merge cells.
        guard let (span, _) = TableEditing.context(in: textView) else { return check(false, "cursor in table") }
        let before = markdown
        textView.setSelectedRange(NSRange(location: span.content(4, in: textView.string as NSString).location, length: 0))
        command(#selector(NSResponder.deleteBackward(_:)))
        check(markdown == before, "Backspace at a cell's start keeps the cells", markdown)

        // Tab in the last cell adds a row.
        TableEditing.moveTo(cell: 8, of: span.table, in: textView)
        command(#selector(NSResponder.insertTab(_:)))
        type("New")
        check(markdown.hasSuffix("|  |  |  |\n| New |  |  |\n"), "Tab in the last cell adds a row", markdown)

        // Pasting lines into a cell keeps them in the cell.
        type("\nline")
        check(markdown.contains("| New<br>line |"), "newlines typed into a cell become <br>", markdown)

        // Row and column options.
        func currentSpan() -> TableSpan? { TableEditing.context(in: textView)?.span }
        if let s = currentSpan() { TableEditing.insertColumn(s, at: 1, in: textView); settle() }
        check(markdown.contains("| App |  | What | Where |"), "insert column", markdown)
        if let s = currentSpan() { TableEditing.align(s, column: 3, .right, in: textView); settle() }
        check(markdown.contains("| --- | --- | --- | ---: |"), "align column right", markdown)
        if let s = currentSpan() { TableEditing.deleteColumn(s, 1, in: textView); settle() }
        check(markdown.contains("| App | What | Where |\n| --- | --- | ---: |"), "delete column", markdown)
        if let s = currentSpan() { TableEditing.insertRow(s, at: 1, in: textView); settle() }
        check(markdown.contains("| --- | --- | ---: |\n|  |  |  |\n| Keep"), "insert row", markdown)
        if let s = currentSpan() { TableEditing.deleteRow(s, 1, in: textView); settle() }
        if let s = currentSpan() { TableEditing.moveRow(s, from: 1, to: 2, in: textView); settle() }
        check(markdown.contains("| ---: |\n|  |  |  |\n| Keep<br>Notes |"), "delete row, move row", markdown)
        textView.undoManager?.undo(); settle()
        check(markdown.contains("| ---: |\n| Keep<br>Notes | Waits |  |\n|  |  |  |"), "undo move row", markdown)

        // A selection across cells clears them instead of merging.
        if let s = currentSpan() {
            let str = textView.string as NSString
            textView.setSelectedRange(NSRange(location: s.content(0, in: str).location + 1,
                                              length: NSMaxRange(s.content(1, in: str)) - s.content(0, in: str).location - 2))
            command(#selector(NSResponder.deleteBackward(_:)))
            check(markdown.contains("| A | t | Where |"), "deleting across cells clears them", markdown)
            textView.undoManager?.undo(); settle()
        }
        // Forward-delete at the end of the line above doesn't pull the table up into it.
        textView.setSelectedRange(NSRange(location: 5, length: 0))
        command(#selector(NSResponder.deleteForward(_:)))
        check(markdown.hasPrefix("Intro\n| App"), "Delete before a table keeps it apart", markdown)
        // Typing after the table is text, not a new cell.
        textView.setSelectedRange(NSRange(location: (textView.string as NSString).length, length: 0))
        type("After")
        check(markdown.hasSuffix("|\nAfter"), "text after a table stays text", markdown)

        // Right-click: Jot's menu opens and the cursor moves to the click (no word selected).
        if let layout = textView.layoutManager, let container = textView.textContainer {
            let word = layout.boundingRect(forGlyphRange: NSRange(location: 1, length: 1), in: container)
            let inWindow = textView.convert(NSPoint(x: word.midX, y: word.midY), to: nil)
            if let event = NSEvent.mouseEvent(with: .rightMouseDown, location: inWindow, modifierFlags: [], timestamp: 0,
                                              windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) {
                textView.rightMouseDown(with: event)
                settle()
                let titles = OverlayCenter.shared.dropdown?.entries.compactMap { entry -> String? in
                    if case .item(let item) = entry { return item.title } else { return nil }
                } ?? []
                check(EditorContextMenu.isOpen && titles.contains("Bold") && titles.contains("Heading 1")
                      && textView.selectedRange().length == 0, "right-click opens Jot's menu only", "\(titles)")
                OverlayCenter.shared.close()
                settle()
            }
        }

        // ↔: fit to content and back.
        if let s = TableText.spans(in: textView.textStorage!, touching: NSRange(location: 0, length: textView.textStorage!.length)).first,
           let layout = textView.layoutManager as? NoteLayoutManager, let wide = layout.tableFrame(s)?.rect.width {
            TableEditing.setFitsContent(s, true, in: textView); settle()
            let fitted = TableText.spans(in: textView.textStorage!, touching: NSRange(location: 0, length: textView.textStorage!.length)).first
            let narrow = fitted.flatMap { layout.tableFrame($0)?.rect.width } ?? 0
            check(markdown.contains("|---|---|---:|") && narrow < wide && narrow > 0, "fit to content (\(Int(wide)) → \(Int(narrow))pt)", markdown)
            fitSnapshot(host: host, path: path.replacingOccurrences(of: ".png", with: "-fit.png"))
            if let f = fitted { TableEditing.setFitsContent(f, false, in: textView); settle() }
            check(markdown.contains("| --- | --- | ---: |"), "back to full width", markdown)
        }

        snapshotPicture(textView: textView, host: host, path: path)

        // Backspace in an empty table removes it.
        textView.selectAll(nil)
        command(#selector(NSResponder.deleteBackward(_:)))
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        formatter.setBlock(.table)
        settle()
        command(#selector(NSResponder.deleteBackward(_:)))
        check(TableEditing.context(in: textView) == nil && !markdown.contains("|"), "Backspace in an empty table deletes it", markdown)
    }

    private static func snapshotPicture(textView: RichTextView, host: NSView, path: String) {
        guard let storage = textView.textStorage, let span = TableText.spans(in: storage, touching: NSRange(location: 0, length: storage.length)).first,
              let layout = textView.layoutManager as? NoteLayoutManager, let frame = layout.tableFrame(span) else {
            return check(false, "table frame for snapshot")
        }
        check(frame.rowEdges.count == span.rows + 1 && frame.rect.width > 400, "table spans the width (\(Int(frame.rect.width))pt)")
        // Select across the middle of the table, and hover the second row / second column.
        let s = storage.string as NSString
        let start = span.content(1, in: s).location + 2
        textView.setSelectedRange(NSRange(location: start, length: max(NSMaxRange(span.content(4, in: s)) - start, 0)))
        let origin = textView.textContainerOrigin
        let row = frame.rowRect(1), column = frame.columnRect(1)
        textView.tableHandles?.update(at: NSPoint(x: column.midX + origin.x, y: row.midY + origin.y))
        settle()
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        print("wrote", path)
    }

    private static func fitSnapshot(host: NSView, path: String) {
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }

    private static func settle() { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }

    private static func find<T: NSView>(_ type: T.Type, in view: NSView) -> T? {
        if let match = view as? T { return match }
        for sub in view.subviews { if let match = find(type, in: sub) { return match } }
        return nil
    }
}

// MARK: - Note switch timing (dev aid)

/// `QuickNote --bench-switch` times what opening each saved note costs (read-only).
@MainActor
enum SwitchBench {
    static func run() {
        _ = NSApplication.shared
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("QuickNote", isDirectory: true)
        guard let data = try? Data(contentsOf: dir.appendingPathComponent("notes.json")),
              let array = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return print("no notes") }
        let bodies = array.compactMap { $0["body"] as? String }
        func ms(_ start: CFAbsoluteTime) -> String { String(format: "%.1fms", (CFAbsoluteTimeGetCurrent() - start) * 1000) }
        let repeats = CommandLine.arguments.contains("--loop") ? 8 : 1
        for (i, body) in (Array(repeating: bodies, count: repeats).flatMap { $0 }).enumerated() {
            var t = CFAbsoluteTimeGetCurrent()
            let parsed = RichMarkdown.parse(body); let parse = ms(t)
            t = CFAbsoluteTimeGetCurrent()
            let storage = NSTextStorage(attributedString: parsed); RichStyle.render(storage); let render = ms(t)
            t = CFAbsoluteTimeGetCurrent()
            _ = RichMarkdown.serialize(storage); let serialize = ms(t)
            // The whole editor, as a note switch builds it.
            t = CFAbsoluteTimeGetCurrent()
            var text = body
            let host = NSHostingView(rootView: RichTextEditor(text: Binding(get: { text }, set: { text = $0 }), focusRequest: 0,
                                                              formatter: RichFormatter(), selectionRect: .constant(nil))
                .frame(width: 700, height: 700))
            host.frame = NSRect(x: 0, y: 0, width: 700, height: 700)
            let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            window.contentView = host
            host.layoutSubtreeIfNeeded()
            host.displayIfNeeded()
            let editor = ms(t)
            print("note \(i): \((body as NSString).length) chars  parse \(parse)  render \(render)  serialize \(serialize)  editor \(editor)")
        }
    }
}
