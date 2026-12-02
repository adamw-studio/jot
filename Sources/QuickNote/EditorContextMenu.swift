import AppKit
import SwiftUI

/// The body editor's right-click menu, in Jot's own dropdown: Cut / Copy / Paste, the inline
/// formats, and "Turn into…" (or, in a table, the table's row and column options). The format
/// bar stays hidden while it's open, so one thing shows at a time.
@MainActor
enum EditorContextMenu {
    private static let idPrefix = "editor-context"
    private static var count = 0

    static var isOpen: Bool { OverlayCenter.shared.dropdown?.id.hasPrefix(idPrefix) == true }

    static func open(for event: NSEvent, in textView: RichTextView) {
        guard let window = textView.window, let content = window.contentView, let formatter = textView.formatter else { return }
        window.makeFirstResponder(textView)
        // Clicking inside the selection keeps it; elsewhere the cursor moves to the click
        // (no word gets selected, so the format bar has nothing to show for).
        let point = textView.convert(event.locationInWindow, from: nil)
        let index = textView.characterIndexForInsertion(at: point)
        let selection = textView.selectedRange()
        if !(selection.length > 0 && index >= selection.location && index <= NSMaxRange(selection)) {
            textView.setSelectedRange(NSRange(location: index, length: 0))
        }
        formatter.refresh()

        let anchor = CGRect(x: event.locationInWindow.x, y: content.bounds.height - event.locationInWindow.y, width: 0, height: 0)
        count += 1
        let center = OverlayCenter.shared
        center.close()
        withAnimation(Motion.easeOut(0.16)) {
            center.toggle(DropdownRequest(id: "\(idPrefix)-\(count)", anchor: anchor, minWidth: 220,
                                          entries: entries(textView, formatter)))
        }
        reportWhenClosed(textView)
        (textView.delegate as? RichTextEditor.Coordinator)?.reportSelection()
    }

    /// Brings the format bar back (for a selection) once the menu closes.
    private static func reportWhenClosed(_ textView: RichTextView) {
        withObservationTracking { _ = OverlayCenter.shared.dropdown?.id } onChange: { [weak textView] in
            DispatchQueue.main.async {
                guard let textView else { return }
                if isOpen { return reportWhenClosed(textView) }
                (textView.delegate as? RichTextEditor.Coordinator)?.reportSelection()
            }
        }
    }

    private static func entries(_ textView: RichTextView, _ formatter: RichFormatter) -> [DropdownEntry] {
        let hasSelection = textView.selectedRange().length > 0
        func item(_ title: String, _ icon: String, _ shortcut: String?, checked: Bool = false, destructive: Bool = false,
                  _ action: @escaping @MainActor () -> Void) -> DropdownEntry {
            .item(DropdownItem(title: title, icon: icon, shortcut: shortcut, checked: checked, destructive: destructive) { [weak textView] in
                textView?.window?.makeFirstResponder(textView)
                action()
            })
        }
        var entries: [DropdownEntry] = []
        if hasSelection {
            entries.append(item("Cut", "scissors", "⌘X") { textView.cut(nil) })
            entries.append(item("Copy", "doc.on.doc", "⌘C") { textView.copy(nil) })
        }
        if NSPasteboard.general.canReadItem(withDataConformingToTypes: [NSPasteboard.PasteboardType.string.rawValue]) {
            entries.append(item("Paste", "doc.on.clipboard", "⌘V") { textView.paste(nil) })
        }
        if !entries.isEmpty { entries.append(.divider) }

        let styles: [(InlineStyle, String, String, String)] = [
            (.bold, "Bold", "bold", "⌘B"), (.italic, "Italic", "italic", "⌘I"),
            (.strikethrough, "Strikethrough", "strikethrough", "⇧⌘X"),
            (.code, "Code", "chevron.left.forwardslash.chevron.right", "⌘E"),
            (.key, "Key", "keyboard", "⇧⌘K"),
        ]
        for (style, title, icon, shortcut) in styles {
            entries.append(item(title, icon, shortcut, checked: formatter.active.contains(style)) { formatter.toggle(style) })
        }
        entries.append(.divider)

        if let (span, cell) = TableEditing.context(in: textView) {
            let row = span.row(of: cell), column = span.column(of: cell)
            entries.append(.header("Table"))
            entries.append(item("Insert Row Above", "arrow.up.to.line", nil) { TableEditing.insertRow(span, at: row, in: textView) })
            entries.append(item("Insert Row Below", "arrow.down.to.line", nil) { TableEditing.insertRow(span, at: row + 1, in: textView) })
            entries.append(item("Insert Column Left", "arrow.left.to.line", nil) { TableEditing.insertColumn(span, at: column, in: textView) })
            entries.append(item("Insert Column Right", "arrow.right.to.line", nil) { TableEditing.insertColumn(span, at: column + 1, in: textView) })
            entries.append(.divider)
            entries.append(item("Delete Row", "trash", nil, destructive: true) { TableEditing.deleteRow(span, row, in: textView) })
            entries.append(item("Delete Column", "trash", nil, destructive: true) { TableEditing.deleteColumn(span, column, in: textView) })
            entries.append(item("Delete Table", "trash", nil, destructive: true) { TableEditing.deleteTable(span, in: textView) })
        } else {
            entries.append(.header("Turn into"))
            for kind in BlockKind.allCases {
                entries.append(item(kind.label, kind.symbol, kind.shortcut, checked: formatter.block == kind) { formatter.setBlock(kind) })
            }
        }
        return entries
    }
}
