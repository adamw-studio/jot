import AppKit
import Observation
import SwiftUI

/// Applies formatting to the body editor's selection, and tracks what's applied there so the
/// format bar can show it. Every inline format toggles; with nothing selected it switches the
/// style on or off for what's typed next. All edits are undoable.
@MainActor
@Observable
final class RichFormatter {
    @ObservationIgnored weak var textView: NSTextView?

    /// The block type of the paragraph the selection starts in.
    private(set) var block: BlockKind = .text
    /// Inline formats applied to the whole selection (or to typing, with nothing selected).
    private(set) var active: Set<InlineStyle> = []

    func refresh() {
        guard let textView, let storage = textView.textStorage else { return }
        let selection = textView.selectedRange()
        block = storage.length == 0 ? .text
            : RichDocument.block(at: min(selection.location, storage.length - 1), in: storage)
        if selection.length == 0 {
            active = Set(InlineStyle.allCases.filter { textView.typingAttributes[$0.key] != nil })
        } else {
            active = Set(InlineStyle.allCases.filter { covers($0, selection, in: storage) })
        }
    }

    private func covers(_ style: InlineStyle, _ range: NSRange, in storage: NSTextStorage) -> Bool {
        var all = true
        storage.enumerateAttribute(style.key, in: range) { value, sub, stop in
            // List markers and spaces don't count either way.
            let text = (storage.string as NSString).substring(with: sub)
            if value == nil, !text.trimmingCharacters(in: CharacterSet(charactersIn: "• \n\u{FFFC}")).isEmpty {
                all = false
                stop.pointee = true
            }
        }
        return all
    }

    func toggle(_ style: InlineStyle) {
        guard let textView, let storage = textView.textStorage else { return }
        let selection = textView.selectedRange()
        if selection.length == 0 {
            var typing = textView.typingAttributes
            if typing[style.key] != nil { typing.removeValue(forKey: style.key) } else { typing[style.key] = true }
            textView.typingAttributes = typing
            refresh()
            return
        }
        let on = !covers(style, selection, in: storage)
        guard textView.shouldChangeText(in: selection, replacementString: nil) else { return }
        if on {
            storage.addAttribute(style.key, value: true, range: selection)
        } else {
            storage.removeAttribute(style.key, range: selection)
        }
        textView.didChangeText()
        textView.undoManager?.setActionName(on ? "Format" : "Remove Format")
        refresh()
    }

    func setBlock(_ kind: BlockKind) {
        guard let textView else { return }
        if kind == .table {
            TableEditing.insertTable(in: textView)
            refresh()
            return
        }
        let s = textView.string as NSString
        var selection = textView.selectedRange()
        // Table cells keep their type (a list marker in a cell would end up in the table's text).
        if let storage = textView.textStorage, !TableText.spans(in: storage, touching: selection).isEmpty
            || TableText.table(at: selection.location, in: storage) != nil {
            NSSound.beep()
            return
        }
        // A selection that starts on the previous line's newline doesn't include that line.
        if selection.length > 0, selection.location < s.length, s.character(at: selection.location) == 10 {
            selection = NSRange(location: selection.location + 1, length: selection.length - 1)
        }
        RichEditing.setBlock(kind, paragraphs: RichDocument.paragraphs(in: s, touching: selection), in: textView)
        refresh()
    }
}

/// Floats above selected text: inline formats, then the paragraph's type as a dropdown.
struct FormatBar: View {
    let formatter: RichFormatter

    static let blockMenuWidth: CGFloat = 132
    static let size = CGSize(width: 4 * Layout.iconButton + 3 * 2 + 9 + blockMenuWidth + 8, height: Layout.iconButton + 8)

    var body: some View {
        HStack(spacing: 2) {
            button("bold", "Bold (⌘B)", .bold)
            button("italic", "Italic (⌘I)", .italic)
            button("strikethrough", "Strikethrough (⇧⌘X)", .strikethrough)
            button("chevron.left.forwardslash.chevron.right", "Code (⌘E)", .code)
            Tokens.border.frame(width: 1, height: 14).padding(.horizontal, 4)
            BlockMenu(formatter: formatter)
                .frame(width: Self.blockMenuWidth)
        }
        .padding(4)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Tokens.bg))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Tokens.border, lineWidth: 1))
        .shadow(color: .black.opacity(0.12), radius: 8, y: 2)
        // Clicking the bar must not end editing (which would drop the selection).
        .onHover { FieldEditingDismissal.pointerOverFormatBar = $0 }
        .onDisappear { FieldEditingDismissal.pointerOverFormatBar = false }
    }

    private func button(_ symbol: String, _ help: String, _ style: InlineStyle) -> some View {
        Button { formatter.toggle(style) } label: { Image(systemName: symbol) }
            .buttonStyle(FormatToggleStyle(isOn: formatter.active.contains(style)))
            .help(help)
    }
}

/// "Text ⌄" / "Heading 2 ⌄": the paragraph's type, with the options to change it.
private struct BlockMenu: View {
    let formatter: RichFormatter
    @State private var hovering = false

    private static let shortcuts: [BlockKind: String] = [
        .text: "⌥⌘0", .heading1: "⌥⌘1", .heading2: "⌥⌘2", .heading3: "⌥⌘3",
        .numbered: "⇧⌘7", .bullet: "⇧⌘8", .checklist: "⇧⌘9", .table: "⌥⌘T",
    ]

    var body: some View {
        DropdownTrigger(id: "block", minWidth: 200, style: { _ in PressableButtonStyle(scale: 0.97) }) {
            BlockKind.allCases.map { kind in
                .item(DropdownItem(title: kind.label, icon: kind.symbol, shortcut: Self.shortcuts[kind],
                                   checked: formatter.block == kind) {
                    formatter.setBlock(kind)
                })
            }
        } label: { open in
            HStack(spacing: 4) {
                Text(formatter.block.label)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Tokens.text)
                    .lineLimit(1)
                Spacer(minLength: 2)
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Tokens.textSecondary)
                    .rotationEffect(.degrees(open ? 180 : 0))
            }
            .padding(.horizontal, 8)
            .frame(height: Layout.iconButton)
            .background(
                RoundedRectangle(cornerRadius: Layout.iconRadius, style: .continuous)
                    .fill(open ? Tokens.rowSelected : (hovering ? Tokens.rowHover : .clear))
            )
            .contentShape(Rectangle())
            .animation(Motion.hover, value: hovering)
        }
        .onHover { hovering = $0 }
        .help("Turn into…")
    }
}

/// Icon button that shows whether its format is on.
private struct FormatToggleStyle: ButtonStyle {
    let isOn: Bool

    func makeBody(configuration: Configuration) -> some View {
        ToggleBody(configuration: configuration, isOn: isOn)
    }

    private struct ToggleBody: View {
        let configuration: ButtonStyleConfiguration
        let isOn: Bool
        @State private var hovering = false

        var body: some View {
            configuration.label
                .font(.system(size: Layout.iconGlyph, weight: isOn ? .semibold : .regular))
                .foregroundStyle(isOn ? Tokens.text : (hovering ? Tokens.textSecondary : Tokens.textTertiary))
                .frame(width: Layout.iconButton, height: Layout.iconButton)
                .background(
                    RoundedRectangle(cornerRadius: Layout.iconRadius, style: .continuous)
                        .fill(configuration.isPressed || isOn ? Tokens.rowSelected : (hovering ? Tokens.rowHover : .clear))
                )
                .contentShape(Rectangle())
                .pressFeedback(configuration.isPressed, scale: 0.94)
                .animation(Motion.hover, value: hovering)
                .onHover { hovering = $0 }
        }
    }
}
