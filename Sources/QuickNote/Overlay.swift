import AppKit
import Observation
import SwiftUI

// MARK: - Overlay state

/// Jot's own dropdowns and modals, drawn above the main window's content (see `OverlayHost`) so
/// they match the rest of the UI instead of using system menus and alerts.
@MainActor
@Observable
final class OverlayCenter {
    static let shared = OverlayCenter()
    /// Coordinate space shared by triggers and the host, so anchors line up exactly.
    static let space = "jot.overlay"

    var dropdown: DropdownRequest?
    /// The entry index under the pointer or chosen with ↑/↓.
    var highlighted: Int?
    /// Set by the host while a modal is up.
    var modalOpen = false

    var isActive: Bool { dropdown != nil || modalOpen }

    /// Opens the dropdown, or closes it when that same dropdown is already open.
    func toggle(_ request: DropdownRequest) {
        if dropdown?.id == request.id { close(); return }
        highlighted = nil
        dropdown = request
    }

    func close() {
        dropdown = nil
        highlighted = nil
    }

    /// Runs the entry's action, then closes.
    func activate(_ index: Int) {
        guard let entries = dropdown?.entries, entries.indices.contains(index),
              case .item(let item) = entries[index] else { return }
        item.action()
        close()
    }

    /// Moves the highlight to the next (or previous) item, skipping headers and dividers.
    func moveHighlight(by step: Int) {
        guard let entries = dropdown?.entries else { return }
        let items = entries.indices.filter { entries[$0].isItem }
        guard !items.isEmpty else { return }
        guard let current = highlighted, let pos = items.firstIndex(of: current) else {
            highlighted = step > 0 ? items.first : items.last
            return
        }
        highlighted = items[(pos + step + items.count) % items.count]
    }
}

struct DropdownItem {
    var title: String
    var icon: String?
    var shortcut: String?
    var checked = false
    var destructive = false
    /// Colours the icon (a colour swatch, for example).
    var tint: Color? = nil
    var action: () -> Void
}

enum DropdownEntry {
    case item(DropdownItem)
    case header(String)
    case divider

    var isItem: Bool { if case .item = self { true } else { false } }
}

struct DropdownRequest {
    enum Alignment { case leading, trailing }

    var id: String
    /// The trigger's frame in `OverlayCenter.space`.
    var anchor: CGRect
    var alignment: Alignment = .leading
    var minWidth: CGFloat = 180
    var entries: [DropdownEntry]

    static let rowHeight: CGFloat = 26
    static let padding: CGFloat = 4

    /// Close enough to decide up or down before the panel is measured (the panel itself is
    /// placed from its real size).
    var estimatedHeight: CGFloat {
        entries.reduce(Self.padding * 2) { total, entry in
            switch entry {
            case .item: total + Self.rowHeight
            case .header: total + 22
            case .divider: total + 9
            }
        }
    }
}

// MARK: - Trigger

/// A button that opens a dropdown below (or above) itself. `label` receives whether it is open,
/// so it can keep its pressed look while the dropdown shows.
struct DropdownTrigger<Label: View, Style: ButtonStyle>: View {
    let id: String
    var alignment: DropdownRequest.Alignment = .leading
    var minWidth: CGFloat = 180
    let style: (_ open: Bool) -> Style
    let entries: () -> [DropdownEntry]
    @ViewBuilder let label: (_ open: Bool) -> Label

    @State private var frame: CGRect = .zero
    private var center: OverlayCenter { .shared }

    var body: some View {
        let open = center.dropdown?.id == id
        Button {
            withAnimation(Motion.easeOut(0.16)) {
                center.toggle(DropdownRequest(id: id, anchor: frame, alignment: alignment,
                                              minWidth: minWidth, entries: entries()))
            }
        } label: {
            label(open)
        }
        .buttonStyle(style(open))
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(OverlayCenter.space)) } action: { frame = $0 }
    }
}

// MARK: - Host

/// Sits over the whole main window: dims behind modals, catches clicks outside a dropdown, and
/// draws whichever dropdown or modal is up.
struct OverlayHost: View {
    @Environment(NoteStore.self) private var store
    @Environment(\.undoManager) private var undoManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// A copy of what the modal shows, kept while it animates out after the store clears it.
    @State private var presented: ModalKind?

    private var center: OverlayCenter { .shared }

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .topLeading) {
                // Always there and full-size, so a dropdown's alignment guides place it in the
                // window (also while it fades out, after the click-catcher below is gone).
                Color.clear
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .allowsHitTesting(false)
                if center.dropdown != nil {
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture { withAnimation(.easeOut(duration: 0.1)) { center.close() } }
                }
                if let request = center.dropdown {
                    dropdown(request, in: proxy.size)
                }

                if presented != nil {
                    Color.black.opacity(0.15)
                        .contentShape(Rectangle())
                        .onTapGesture { cancelModal() }
                        .transition(.opacity.animation(Motion.easeOut(0.2)))
                }
                if let presented {
                    Group {
                        if presented == .shortcut {
                            ShortcutModal(close: cancelModal)
                        } else {
                            ModalView(kind: presented, confirm: confirmModal, cancel: cancelModal)
                        }
                    }
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .id(presented.id)
                        .transition(.asymmetric(
                            insertion: reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.96)),
                            removal: .opacity
                        ))
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
        }
        .background(OverlayKeys())
        .onChange(of: ModalKind.current(in: store), initial: true) { _, kind in
            withAnimation(kind == nil ? Motion.easeOut(0.14) : Motion.easeOut(0.2)) {
                presented = kind
                center.modalOpen = kind != nil
            }
            if kind != nil, center.dropdown != nil { center.close() }
        }
    }

    // MARK: Dropdown

    private func dropdown(_ request: DropdownRequest, in size: CGSize) -> some View {
        let gap: CGFloat = 4, inset: CGFloat = 8
        let opensUp = request.anchor.maxY + gap + request.estimatedHeight > size.height - inset
        let unitAnchor: UnitPoint = switch (opensUp, request.alignment) {
        case (false, .leading): .topLeading
        case (false, .trailing): .topTrailing
        case (true, .leading): .bottomLeading
        case (true, .trailing): .bottomTrailing
        }
        return DropdownPanel(request: request)
            .alignmentGuide(.leading) { d in
                let x = request.alignment == .leading ? request.anchor.minX : request.anchor.maxX - d.width
                return -min(max(x, inset), max(size.width - d.width - inset, inset))
            }
            .alignmentGuide(.top) { d in
                opensUp ? d.height - (request.anchor.minY - gap) : -(request.anchor.maxY + gap)
            }
            .transition(.asymmetric(
                insertion: reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.97, anchor: unitAnchor)),
                removal: .opacity.animation(.easeOut(duration: 0.1))
            ))
    }

    // MARK: Modal

    private func cancelModal() {
        store.pendingGroupNoteIDs = nil
        store.pendingRenameGroupID = nil
        store.pendingDeleteIDs = nil
        store.storageProblem = nil
        store.pendingPermanentDeleteIDs = nil
        store.editingShortcut = false
    }

    private func confirmModal(_ text: String) {
        switch presented {
        case .newGroup(let ids):
            withAnimation(.snappy) { store.createGroup(named: text, with: ids) }
        case .rename(let id, _):
            store.renameGroup(id, to: text)
        case .delete(let ids, _):
            withAnimation(.snappy) { store.delete(ids, undoManager: undoManager) }
        case .deleteForever(let ids, _):
            withAnimation(.snappy) { store.deletePermanently(ids) }
        case .storage, .shortcut, nil:
            break
        }
        cancelModal()
    }
}

// MARK: - Dropdown panel

/// The dropdown card: the format bar's look (white card, 1pt border, soft shadow) holding
/// 26pt rows on the sidebar's hover shade.
private struct DropdownPanel: View {
    let request: DropdownRequest
    private var center: OverlayCenter { .shared }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(request.entries.enumerated()), id: \.offset) { index, entry in
                switch entry {
                case .item(let item):
                    DropdownRow(item: item, highlighted: center.highlighted == index)
                        .onHover { if $0 { center.highlighted = index } else if center.highlighted == index { center.highlighted = nil } }
                        .onTapGesture { center.activate(index) }
                case .header(let title):
                    Text(title)
                        .font(.listMeta)
                        .foregroundStyle(Tokens.textTertiary)
                        .padding(.horizontal, 8)
                        .frame(height: 22, alignment: .center)
                case .divider:
                    Tokens.separator
                        .frame(height: 1)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 4)
                }
            }
        }
        .padding(DropdownRequest.padding)
        .frame(minWidth: request.minWidth, alignment: .leading)
        .fixedSize()
        .background(shape.fill(Tokens.bg))
        .overlay(shape.strokeBorder(Tokens.border, lineWidth: 1))
        .shadow(color: .black.opacity(0.12), radius: 8, y: 2)
        .contentShape(shape)
    }
}

private struct DropdownRow: View {
    let item: DropdownItem
    let highlighted: Bool

    var body: some View {
        HStack(spacing: 8) {
            if let icon = item.icon {
                Image(systemName: icon)
                    .font(.system(size: 12))
                    .foregroundStyle(item.tint ?? (item.destructive ? Color(nsColor: .systemRed) : Tokens.textSecondary))
                    .frame(width: 16)
            }
            Text(item.title)
                .font(.bodyRegular)
                .foregroundStyle(item.destructive ? Color(nsColor: .systemRed) : Tokens.text)
                .lineLimit(1)
            Spacer(minLength: 16)
            if let shortcut = item.shortcut {
                ShortcutKeys(shortcut)
            }
            Image(systemName: "checkmark")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Tokens.text)
                .frame(width: 12)
                .opacity(item.checked ? 1 : 0)
        }
        .padding(.horizontal, 8)
        .frame(height: DropdownRequest.rowHeight)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(highlighted ? Tokens.rowHover : .clear)
        )
        .contentShape(Rectangle())
    }
}

// MARK: - Modal

enum ModalKind: Equatable {
    case newGroup([UUID])
    case rename(UUID, String)
    case delete([UUID], String)
    case deleteForever([UUID], String)
    case storage(StorageProblem)
    case shortcut

    var id: String {
        switch self {
        case .newGroup: "newGroup"
        case .rename(let id, _): "rename-\(id)"
        case .delete: "delete"
        case .deleteForever: "deleteForever"
        case .storage: "storage"
        case .shortcut: "shortcut"
        }
    }

    @MainActor static func current(in store: NoteStore) -> ModalKind? {
        // A problem with the notes files comes before anything else.
        if let problem = store.storageProblem { return .storage(problem) }
        if let ids = store.pendingPermanentDeleteIDs, !ids.isEmpty {
            let title = if ids.count == 1 {
                "Delete “\(store.trashItem(ids[0])?.note.displayTitle ?? "")” permanently?"
            } else if ids.count == store.trash.count {
                "Empty Recently Deleted?"
            } else {
                "Delete \(ids.count) notes permanently?"
            }
            return .deleteForever(ids, title)
        }
        if let ids = store.pendingDeleteIDs {
            let title = ids.count == 1
                ? "Delete “\(store.note(ids[0])?.displayTitle ?? "")”?"
                : "Delete \(ids.count) notes?"
            return .delete(ids, title)
        }
        if let ids = store.pendingGroupNoteIDs { return .newGroup(ids) }
        if let id = store.pendingRenameGroupID, let group = store.group(id) { return .rename(id, group.name) }
        if store.editingShortcut { return .shortcut }
        return nil
    }
}

/// Jot's modal card: centred, white with a 1pt border, 13pt corners, title and message on the
/// app's type scale, and right-aligned compact buttons (Esc cancels, Return confirms).
private struct ModalView: View {
    let kind: ModalKind
    let confirm: (String) -> Void
    let cancel: () -> Void

    @State private var text = ""
    @FocusState private var fieldFocused: Bool

    private var title: String {
        switch kind {
        case .newGroup: "New Group"
        case .rename: "Rename Group"
        case .delete(_, let title), .deleteForever(_, let title): title
        case .storage(let problem): problem.title
        case .shortcut: ""
        }
    }

    private var message: String {
        switch kind {
        case .newGroup(let ids): ids.count == 1 ? "Name a group for this note." : "Name a group for these \(ids.count) notes."
        case .rename: "Choose a new name for this group."
        case .delete(let ids, _): "\(ids.count == 1 ? "It" : "They")'ll stay in Recently Deleted for \(DeletedNote.keepDays) days."
        case .deleteForever(let ids, _): ids.count == 1 ? "This note will be deleted. This can't be undone." : "\(ids.count) notes will be deleted. This can't be undone."
        case .storage(let problem): problem.message
        case .shortcut: ""
        }
    }

    private var hasField: Bool {
        switch kind {
        case .newGroup, .rename: true
        case .delete, .deleteForever, .storage, .shortcut: false
        }
    }
    private var isDelete: Bool {
        switch kind {
        case .delete, .deleteForever: true
        default: false
        }
    }
    /// A storage problem only needs acknowledging: no Cancel, and "Show in Finder" when there's a file.
    private var storageProblem: StorageProblem? { if case .storage(let p) = kind { p } else { nil } }

    private var canConfirm: Bool {
        if case .rename = kind { return !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        return true
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Tokens.radiusL, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(.headingSmall)
                .foregroundStyle(Tokens.text)
                .lineLimit(2)
            Text(message)
                .font(.bodyRegular)
                .foregroundStyle(Tokens.textSecondary)
                .padding(.top, 4)
                .fixedSize(horizontal: false, vertical: true)

            if hasField {
                ModalTextField(text: $text, placeholder: "Group name", focused: $fieldFocused) {
                    if canConfirm { confirm(text) }
                }
                .padding(.top, 12)
            }

            HStack(spacing: Layout.iconSpacing) {
                Spacer()
                if let problem = storageProblem {
                    if let file = problem.file {
                        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([file]) }
                            .buttonStyle(CompactButtonStyle())
                    }
                } else {
                    Button("Cancel", action: cancel)
                        .buttonStyle(CompactButtonStyle())
                        .keyboardShortcut(.cancelAction)
                }
                Button(confirmLabel) { confirm(text) }
                    .buttonStyle(CompactButtonStyle(prominent: !isDelete, destructive: isDelete))
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canConfirm)
            }
            .padding(.top, 16)
        }
        .padding(16)
        .frame(width: 320)
        .background(shape.fill(Tokens.bg))
        .overlay(shape.strokeBorder(Tokens.border, lineWidth: 1))
        .shadow(color: .black.opacity(0.18), radius: 24, y: 8)
        .onAppear {
            if case .rename(_, let name) = kind { text = name }
            guard hasField else { return }
            FieldEditingDismissal.allowFocus()
            fieldFocused = true
        }
    }

    private var confirmLabel: String {
        switch kind {
        case .newGroup: "Create"
        case .rename: "Rename"
        case .delete(let ids, _): ids.count > 1 ? "Delete Notes" : "Delete"
        case .deleteForever: "Delete Permanently"
        case .storage, .shortcut: "OK"
        }
    }
}

/// Records a new system-wide shortcut: the modal card with a key well that shows whatever
/// combination is pressed. Esc cancels and Return saves (both untouched by the recorder); the
/// current shortcut is paused meanwhile so pressing it records it rather than opening the card.
private struct ShortcutModal: View {
    let close: () -> Void
    @State private var candidate: HotKeyShortcut?
    @State private var needsModifier = false
    @State private var monitor: Any?

    private var current: HotKeyShortcut { GlobalHotKey.status.shortcut }
    private var canSave: Bool { candidate != nil && candidate != current }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Tokens.radiusL, style: .continuous)
        let well = RoundedRectangle(cornerRadius: Layout.rowRadius, style: .continuous)
        VStack(alignment: .leading, spacing: 0) {
            Text("Quick Capture Shortcut")
                .font(.headingSmall)
                .foregroundStyle(Tokens.text)
            Text("Press the keys that should open Mini Jot from any app.")
                .font(.bodyRegular)
                .foregroundStyle(Tokens.textSecondary)
                .padding(.top, 4)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                ShortcutKeys((candidate ?? current).display)
                    .opacity(candidate == nil ? 0.6 : 1)
                Text(needsModifier ? "Include ⌘, ⌥ or ⌃" : (candidate == nil ? "Type a shortcut" : ""))
                    .font(.listMeta)
                    .foregroundStyle(needsModifier ? Color(nsColor: .systemOrange) : Tokens.textTertiary)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Layout.rowPadding)
            .frame(height: 36)
            .background(well.fill(Tokens.bg))
            .overlay(well.strokeBorder(Tokens.textTertiary, lineWidth: 1))
            .padding(.top, 12)
            .animation(Motion.hover, value: candidate)
            .animation(Motion.hover, value: needsModifier)

            HStack(spacing: Layout.iconSpacing) {
                if (candidate ?? current) != .standard {
                    Button("Use \(HotKeyShortcut.standard.display)") { candidate = .standard; needsModifier = false }
                        .buttonStyle(CompactButtonStyle())
                }
                Spacer()
                Button("Cancel", action: close)
                    .buttonStyle(CompactButtonStyle())
                    .keyboardShortcut(.cancelAction)
                Button("Save") {
                    if let candidate { GlobalHotKey.setShortcut(candidate) }
                    close()
                }
                .buttonStyle(CompactButtonStyle(prominent: true))
                .keyboardShortcut(.defaultAction)
                .disabled(!canSave)
            }
            .padding(.top, 16)
        }
        .padding(16)
        .frame(width: 320)
        .background(shape.fill(Tokens.bg))
        .overlay(shape.strokeBorder(Tokens.border, lineWidth: 1))
        .shadow(color: .black.opacity(0.18), radius: 24, y: 8)
        .onAppear {
            GlobalHotKey.pause()
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                MainActor.assumeIsolated { record(event) } ? nil : event
            }
        }
        .onDisappear {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            GlobalHotKey.resume()
        }
    }

    /// Returns true when the key press was taken as (an attempt at) a shortcut.
    private func record(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        // Plain Esc and Return stay with the buttons.
        if flags.isEmpty, [53, 36, 76].contains(event.keyCode) { return false }
        if let shortcut = HotKeyShortcut(event: event) {
            candidate = shortcut
            needsModifier = false
        } else {
            needsModifier = true
        }
        return true
    }
}

/// 28pt bordered field; the border darkens while it is being typed in.
private struct ModalTextField: View {
    @Binding var text: String
    let placeholder: String
    var focused: FocusState<Bool>.Binding
    let submit: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Layout.rowRadius, style: .continuous)
        TextField("", text: $text, prompt: Text(placeholder).foregroundStyle(Tokens.textTertiary))
            .textFieldStyle(.plain)
            .font(.bodyRegular)
            .foregroundStyle(Tokens.text)
            .focusEffectDisabled()
            .focused(focused)
            .onSubmit(submit)
            .padding(.horizontal, Layout.rowPadding)
            .frame(height: 28)
            .background(shape.fill(Tokens.bg))
            .overlay(shape.strokeBorder(focused.wrappedValue ? Tokens.textTertiary : Tokens.border, lineWidth: 1))
            .animation(Motion.hover, value: focused.wrappedValue)
    }
}

// MARK: - Keys

/// While a dropdown is open: ↑/↓ move, Return chooses, Esc closes; any other key closes it and
/// goes through as usual.
private struct OverlayKeys: NSViewRepresentable {
    func makeNSView(context: Context) -> Monitor { Monitor() }
    func updateNSView(_ nsView: Monitor, context: Context) {}

    final class Monitor: NSView {
        private var monitor: Any?

        /// This view spans the whole window above the content (it backs the overlay host), so it
        /// must let every click through; it only listens for keys.
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                MainActor.assumeIsolated { self?.handle(event) ?? false } ? nil : event
            }
        }

        /// Returns true when the key was used.
        private func handle(_ event: NSEvent) -> Bool {
            let center = OverlayCenter.shared
            guard center.dropdown != nil, event.window === window else { return false }
            switch event.keyCode {
            case 53: // Esc
                withAnimation(.easeOut(duration: 0.1)) { center.close() }
            case 125: center.moveHighlight(by: 1)  // ↓
            case 126: center.moveHighlight(by: -1) // ↑
            case 36, 76: // Return, Enter
                if let index = center.highlighted {
                    withAnimation(.easeOut(duration: 0.1)) { center.activate(index) }
                }
            default:
                center.close()
                return false
            }
            return true
        }
    }
}
