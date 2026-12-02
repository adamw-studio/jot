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
    /// The colour of the key chip the selection starts in (nil when it isn't in one).
    private(set) var keyColor: KeyColor?

    func refresh() {
        guard let textView, let storage = textView.textStorage else { return }
        let selection = textView.selectedRange()
        block = storage.length == 0 ? .text
            : RichDocument.block(at: min(selection.location, storage.length - 1), in: storage)
        if selection.length == 0 {
            active = Set(InlineStyle.allCases.filter { textView.typingAttributes[$0.key] != nil })
            keyColor = (textView.typingAttributes[.qnKey] as? String).flatMap(KeyColor.init)
        } else {
            active = Set(InlineStyle.allCases.filter { covers($0, selection, in: storage) })
            keyColor = active.contains(.key)
                ? (storage.attribute(.qnKey, at: selection.location, effectiveRange: nil) as? String).flatMap(KeyColor.init)
                : nil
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
            if typing[style.key] != nil { typing.removeValue(forKey: style.key) } else { typing[style.key] = style.onValue }
            textView.typingAttributes = typing
            refresh()
            return
        }
        let on = !covers(style, selection, in: storage)
        guard textView.shouldChangeText(in: selection, replacementString: nil) else { return }
        if on {
            storage.addAttribute(style.key, value: style.onValue, range: selection)
        } else {
            storage.removeAttribute(style.key, range: selection)
        }
        textView.didChangeText()
        textView.undoManager?.setActionName(on ? "Format" : "Remove Format")
        refresh()
    }

    /// Makes the selection a key chip in `color` (or recolours the chip it's in). With nothing
    /// selected, what's typed next becomes one.
    func setKeyColor(_ color: KeyColor) {
        guard let textView, let storage = textView.textStorage else { return }
        let selection = textView.selectedRange()
        if selection.length == 0 {
            textView.typingAttributes[.qnKey] = color.rawValue
            refresh()
            return
        }
        guard textView.shouldChangeText(in: selection, replacementString: nil) else { return }
        storage.addAttribute(.qnKey, value: color.rawValue, range: selection)
        textView.didChangeText()
        textView.undoManager?.setActionName("Key Colour")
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

/// Floats above selected text. Two soft wells: the paragraph's type as a dropdown, then the
/// inline formats. A format that's on is a raised pill, so what's applied reads at a glance.
struct FormatBar: View {
    let formatter: RichFormatter

    static let blockMenuWidth: CGFloat = 156
    /// Inside a well, controls sit 2pt from its edge and 2pt apart.
    static let wellInset: CGFloat = 2
    static let padding: CGFloat = 4
    static let gap: CGFloat = 4
    private static let inlineWellWidth = 5 * Layout.iconButton + 4 * wellInset + 2 * wellInset
    static let size = CGSize(
        width: padding * 2 + blockMenuWidth + gap + inlineWellWidth,
        height: padding * 2 + Layout.iconButton + wellInset * 2
    )

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        HStack(spacing: Self.gap) {
            FormatWell {
                BlockMenu(formatter: formatter)
                    .frame(width: Self.blockMenuWidth - Self.wellInset * 2)
            }
            FormatWell {
                button("bold", "Bold (⌘B)", .bold)
                button("italic", "Italic (⌘I)", .italic)
                button("strikethrough", "Strikethrough (⇧⌘X)", .strikethrough)
                button("chevron.left.forwardslash.chevron.right", "Code (⌘E)", .code)
                KeyMenu(formatter: formatter)
            }
        }
        .padding(Self.padding)
        .frame(width: Self.size.width, height: Self.size.height)
        .background(shape.fill(Tokens.bg))
        .overlay(shape.strokeBorder(Tokens.border, lineWidth: 1))
        // A tight shadow for the edge plus a soft one for lift.
        .shadow(color: .black.opacity(0.06), radius: 1, y: 1)
        .shadow(color: .black.opacity(0.12), radius: 12, y: 6)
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

/// A recessed group of controls inside the format bar.
private struct FormatWell<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        HStack(spacing: FormatBar.wellInset) { content }
            .padding(FormatBar.wellInset)
            .background(
                RoundedRectangle(cornerRadius: Layout.iconRadius + FormatBar.wellInset, style: .continuous)
                    .fill(Tokens.tile)
            )
    }
}

/// The "on" look inside a well: a lighter pill with a hairline shadow, as if raised.
private struct RaisedPill: View {
    var body: some View {
        RoundedRectangle(cornerRadius: Layout.iconRadius, style: .continuous)
            .fill(Tokens.raised)
            .shadow(color: .black.opacity(0.08), radius: 0.5, y: 0.5)
            .shadow(color: .black.opacity(0.08), radius: 3, y: 1)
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
            var entries: [DropdownEntry] = BlockKind.allCases.map { kind in
                .item(DropdownItem(title: kind.label, icon: kind.symbol, shortcut: Self.shortcuts[kind],
                                   checked: formatter.block == kind) {
                    formatter.setBlock(kind)
                })
            }
            // The Key chip is a text style, not a paragraph type, but people look for it here
            // too. Its colours are in the ⌨ button's menu.
            entries.append(.divider)
            entries.append(.header("Style"))
            entries.append(.item(DropdownItem(title: "Key", icon: "keyboard", shortcut: "⇧⌘K",
                                              checked: formatter.active.contains(.key)) {
                formatter.toggle(.key)
            }))
            return entries
        } label: { open in
            HStack(spacing: 6) {
                Image(systemName: formatter.block.symbol)
                    .font(.system(size: 12))
                    .foregroundStyle(Tokens.textSecondary)
                    .frame(width: 14)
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
            .background {
                if open {
                    RaisedPill()
                } else {
                    RoundedRectangle(cornerRadius: Layout.iconRadius, style: .continuous)
                        .fill(hovering ? Tokens.tileHover : .clear)
                }
            }
            .contentShape(Rectangle())
            .animation(Motion.hover, value: hovering)
            .animation(Motion.easeOut(0.15), value: open)
        }
        .onHover { hovering = $0 }
        .help("Turn into…")
    }
}

/// The Key style: turns the selection into a key chip, in grey or a colour. Raised while the
/// selection is a chip (its icon then takes the chip's colour) or while the menu is open.
private struct KeyMenu: View {
    let formatter: RichFormatter

    var body: some View {
        let isOn = formatter.active.contains(.key)
        let color = isOn ? formatter.keyColor : nil
        DropdownTrigger(id: "keyStyle", minWidth: 190, style: { open in FormatToggleStyle(isOn: isOn || open) }) {
            var entries: [DropdownEntry] = [
                .item(DropdownItem(title: "Key", icon: "keyboard", shortcut: "⇧⌘K", checked: isOn) {
                    formatter.toggle(.key)
                }),
                .divider,
                .header("Colour"),
            ]
            for option in KeyColor.allCases {
                entries.append(.item(DropdownItem(title: option.label, icon: "circle.fill",
                                                  checked: color == option, tint: option.swatch) {
                    formatter.setKeyColor(option)
                }))
            }
            return entries
        } label: { _ in
            if let tint = color, tint != .grey {
                Image(systemName: "keyboard").foregroundStyle(tint.swatch)
            } else {
                Image(systemName: "keyboard")   // the toggle style's own colours, hover included
            }
        }
        .help("Key (⇧⌘K)")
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
                .font(.system(size: 13, weight: isOn ? .semibold : .medium))
                .foregroundStyle(isOn ? Tokens.text : (hovering ? Tokens.text : Tokens.textSecondary))
                .frame(width: Layout.iconButton, height: Layout.iconButton)
                .background {
                    if isOn {
                        RaisedPill().transition(.opacity.combined(with: .scale(scale: 0.9)))
                    } else if hovering || configuration.isPressed {
                        RoundedRectangle(cornerRadius: Layout.iconRadius, style: .continuous)
                            .fill(Tokens.tileHover)
                    }
                }
                .contentShape(Rectangle())
                .pressFeedback(configuration.isPressed, scale: 0.94)
                .animation(Motion.hover, value: hovering)
                .animation(Motion.easeOut(0.15), value: isOn)
                .onHover { hovering = $0 }
        }
    }
}
