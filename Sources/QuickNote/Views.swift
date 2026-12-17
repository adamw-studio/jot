import SwiftUI

// MARK: - Main window

/// Window layout from the Quick Notes Figma frame "Note Modal" (node 11-624): everything sits on
/// a 12pt margin, the sidebar holds 254pt of content, and the editor is a bordered card.
enum Layout {
    /// The window's outer margin: sidebar content, editor card and bottom toolbar all sit 12pt in.
    static let margin: CGFloat = 12
    /// Sidebar width including its 12pt margins on both sides (254pt of content by default).
    /// User-resizable by dragging its right edge; remembered between launches.
    static let sidebarWidth: CGFloat = 278
    static let sidebarWidthRange: ClosedRange<CGFloat> = 220...440
    /// Sidebar content starts 47pt from the window top (below the traffic lights).
    static let sidebarTop: CGFloat = 47
    /// Search field to list.
    static let searchGap: CGFloat = 12
    /// List rows: 30pt tall, 8/4 padding, 8pt corners, 5pt apart.
    static let rowHeight: CGFloat = 30
    static let rowPadding: CGFloat = 8
    static let rowRadius: CGFloat = 8
    static let rowSpacing: CGFloat = 5
    /// Editor card: 10pt corners; content 16pt from the top (15pt + its 1pt border) and 24pt
    /// from each side (Figma "Quick Notes" 23-1482: 23pt + the border).
    static let cardRadius: CGFloat = 10
    static let cardPadding: CGFloat = 16
    static let cardSidePadding: CGFloat = 24
    /// Editor: header row → 16 → title → 8 → body.
    static let headerToTitle: CGFloat = 16
    static let titleToBody: CGFloat = 8
    /// Every icon button: 24pt, 16pt icon (4pt padding), 8pt corners, 8pt apart.
    static let iconButton: CGFloat = 24
    static let iconGlyph: CGFloat = 14
    static let iconRadius: CGFloat = 8
    static let iconSpacing: CGFloat = 8
    /// Reading width for the editor column; the design's column is 718pt, so this only caps
    /// very wide and full-screen windows.
    static let editorMaxWidth: CGFloat = 760
}

struct ContentView: View {
    @Environment(NoteStore.self) private var store
    @AppStorage(AppearanceMode.storageKey) private var appearance: AppearanceMode = .light
    @AppStorage("sidebarWidth") private var storedSidebarWidth: Double = Layout.sidebarWidth

    private var sidebarWidth: CGFloat {
        min(max(storedSidebarWidth, Layout.sidebarWidthRange.lowerBound), Layout.sidebarWidthRange.upperBound)
    }

    var body: some View {
        GeometryReader { proxy in
            // The top safe area is the native title bar; it's 0 in full screen.
            let titleBar = proxy.safeAreaInsets.top
            HStack(spacing: 0) {
                VStack(spacing: 0) {
                    SidebarView()
                    SidebarToolbar()
                }
                .padding(.top, titleBar > 0 ? Layout.sidebarTop : Layout.margin)
                .padding([.horizontal, .bottom], Layout.margin)
                .frame(width: sidebarWidth)

                EditorCard()
                    .padding([.top, .trailing, .bottom], Layout.margin)
            }
            .overlay(alignment: .topLeading) {
                SidebarResizeHandle(width: $storedSidebarWidth)
                    .offset(x: sidebarWidth - SidebarResizeHandle.hitWidth / 2 - Layout.margin / 2)
                    .padding(.vertical, Layout.margin)
            }
            .coordinateSpace(.named(OverlayCenter.space))
            .overlay { OverlayHost() }
            .ignoresSafeArea()
        }
        .background(FocusGuard())
        .background(WindowChrome())
        .background {
            // Clicking empty space ends text editing, as in native apps (AppKit keeps a text field
            // focused through clicks on non-focusable areas otherwise).
            Tokens.bgSecondary
                .overlay(Color.clear.contentShape(Rectangle()).onTapGesture {
                    NSApp.keyWindow?.makeFirstResponder(nil)
                })
                .ignoresSafeArea()
        }
        .tint(Tokens.text)
        .frame(minWidth: 700, minHeight: 460)
        .onChange(of: appearance, initial: true) { appearance.apply() }
        .modifier(ProvideOpenWindow())
        .background(NoteListKeys())
    }
}

/// Puts the traffic lights on the window's 12pt grid, as in Figma (Jot 72-294): 12pt from the
/// left edge, centred 20pt from the top, level with the editor card's top edge. An empty toolbar
/// in the compact unified style gives exactly that with the native buttons (the plain hidden
/// title bar leaves them 9pt in, centred at 16pt). Full screen has no traffic lights, so the
/// toolbar comes off there and leaves no empty band.
struct WindowChrome: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { Attacher() }
    func updateNSView(_ nsView: NSView, context: Context) {}

    final class Attacher: NSView {
        private var observers: [NSObjectProtocol] = []

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            observers.forEach(NotificationCenter.default.removeObserver)
            observers = []
            guard let window, window.styleMask.contains(.titled) else { return }
            Self.attach(to: window)
            let center = NotificationCenter.default
            observers.append(center.addObserver(forName: NSWindow.willEnterFullScreenNotification, object: window, queue: .main) { _ in
                MainActor.assumeIsolated { window.toolbar = nil }
            })
            observers.append(center.addObserver(forName: NSWindow.didExitFullScreenNotification, object: window, queue: .main) { _ in
                MainActor.assumeIsolated { Self.attach(to: window) }
            })
        }

        private static func attach(to window: NSWindow) {
            guard !window.styleMask.contains(.fullScreen) else { return }
            if window.toolbar == nil { window.toolbar = NSToolbar(identifier: "JotWindowChrome") }
            window.toolbarStyle = .unifiedCompact
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
        }
    }
}

/// The sidebar's draggable right edge. Hovering shows the column-resize cursor and a thin grey
/// line; dragging changes the width within `Layout.sidebarWidthRange`; double-click resets it.
struct SidebarResizeHandle: View {
    static let hitWidth: CGFloat = 10

    @Binding var width: Double
    @State private var hovering = false
    @State private var dragStartWidth: Double?

    var body: some View {
        let active = hovering || dragStartWidth != nil
        Capsule()
            .fill(dragStartWidth != nil ? Tokens.textSecondary : Tokens.textTertiary)
            .frame(width: 2)
            .opacity(active ? 1 : 0)
            .frame(width: Self.hitWidth)
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .pointerStyle(.columnResize)
            .onHover { hovering = $0 }
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { value in
                        let start = dragStartWidth ?? width
                        dragStartWidth = start
                        let range = Layout.sidebarWidthRange
                        width = min(max(start + value.translation.width, range.lowerBound), range.upperBound)
                    }
                    .onEnded { _ in dragStartWidth = nil }
            )
            .onTapGesture(count: 2) {
                withAnimation(.snappy) { width = Layout.sidebarWidth }
            }
            .animation(Motion.hover, value: active)
            .help("Drag to resize the sidebar. Double-click to reset.")
    }
}

/// The sidebar's bottom row, on the same 12pt margins as everything else.
struct SidebarToolbar: View {
    @Environment(NoteStore.self) private var store

    var body: some View {
        // Figma: settings on the left; sort and new note on the right.
        HStack(spacing: Layout.iconSpacing) {
            SettingsButton()
            Button {
                withAnimation(.snappy) { store.toggleTrash() }
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(GhostIconButtonStyle(active: store.showingTrash))
            .help(store.showingTrash ? "Back to notes" : "Recently Deleted")
            Spacer(minLength: 0)
            SortMenu()
            Button {
                withAnimation(.snappy) { _ = store.createNote() }
            } label: {
                Image(systemName: "plus")
            }
            .buttonStyle(GhostIconButtonStyle())
            .help("New Note (⌘N)")
        }
    }
}

/// The editor surface: an opaque rounded card resting on the sidebar background.
struct EditorCard: View {
    @Environment(NoteStore.self) private var store

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Layout.cardRadius, style: .continuous)
        Group {
            if store.showingTrash {
                if let item = store.trashItem(store.trashSelectedID) {
                    DeletedNoteView(item: item).id(item.id)
                } else {
                    Text(store.trash.isEmpty ? "Notes you delete stay here for \(DeletedNote.keepDays) days" : "No note selected")
                        .font(.bodyRegular)
                        .foregroundStyle(Tokens.textTertiary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else if store.selection.count > 1 {
                MultiSelectionView(count: store.selection.count)
            } else if let id = store.selectedID, store.note(id) != nil {
                EditorView(id: id).id(id)
            } else {
                Group {
                    if store.notes.isEmpty {
                        HStack(spacing: 6) {
                            Text("Press")
                            ShortcutKeys("⌘N")
                            Text("to start a note")
                        }
                    } else {
                        Text("No note selected")
                    }
                }
                .font(.bodyRegular)
                .foregroundStyle(Tokens.textTertiary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(shape.fill(Tokens.bg))
        .clipShape(shape)
        .overlay(shape.strokeBorder(Tokens.border, lineWidth: 1))
    }
}

/// Shown in the editor card while several notes are selected.
struct MultiSelectionView: View {
    let count: Int
    @Environment(NoteStore.self) private var store

    var body: some View {
        VStack(spacing: 14) {
            Text("\(count) notes selected")
                .font(.headingLarge)
                .tracking(-0.72)
                .foregroundStyle(Tokens.text)
            HStack(spacing: Layout.iconSpacing) {
                Button("Group Notes…") { store.pendingGroupNoteIDs = store.multiSelection }
                    .buttonStyle(CompactButtonStyle(prominent: true))
                Button("Delete…") { store.pendingDeleteIDs = store.multiSelection }
                    .buttonStyle(CompactButtonStyle())
            }
            HStack(spacing: 6) {
                ShortcutKeys("⇧ Click")
                Text("or")
                ShortcutKeys("⇧↑↓")
                Text("selects a range ·")
                ShortcutKeys("⌘ Click")
                Text("adds or removes a note")
            }
            .font(.listMeta)
            .foregroundStyle(Tokens.textTertiary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Hands this scene's `openWindow` to `MainWindow`, for reopening the main window from the panel.
private struct ProvideOpenWindow: ViewModifier {
    @Environment(\.openWindow) private var openWindow
    func body(content: Content) -> some View {
        content.onAppear { MainWindow.openAction = openWindow }
    }
}

/// Keyboard control of the note list while no text is being edited: ↑/↓ move between notes
/// (⇧ extends the selection), Delete / ⌦ asks to delete the selected note(s).
struct NoteListKeys: NSViewRepresentable {
    @Environment(NoteStore.self) private var store

    func makeNSView(context: Context) -> Monitor {
        let view = Monitor()
        view.store = store
        return view
    }

    func updateNSView(_ nsView: Monitor, context: Context) { nsView.store = store }

    final class Monitor: NSView {
        weak var store: NoteStore?
        private var monitor: Any?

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
            guard let store, let window, event.window === window,
                  !OverlayCenter.shared.isActive, // a dropdown or modal has the keys
                  !(window.firstResponder is NSTextView) // typing in a field or the note: leave keys alone
            else { return false }
            let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
                .subtracting([.numericPad, .function, .capsLock])
            if store.showingTrash {
                switch event.keyCode {
                case 125, 126 where mods.isEmpty:
                    store.moveTrashSelection(by: event.keyCode == 125 ? 1 : -1)
                    return true
                case 51, 117 where mods.isEmpty:
                    guard let id = store.trashSelectedID else { return false }
                    store.pendingPermanentDeleteIDs = [id]
                    return true
                default:
                    return false
                }
            }
            switch event.keyCode {
            case 125, 126: // ↓ ↑
                guard mods.isEmpty || mods == .shift else { return false }
                // No animation: arrow keys are pressed constantly, and motion would make them lag.
                store.moveSelection(by: event.keyCode == 125 ? 1 : -1, extend: mods == .shift)
                return true
            case 51, 117: // Delete, ⌦
                guard mods.isEmpty else { return false }
                let targets = store.deletionTargets
                guard !targets.isEmpty else { return false }
                store.pendingDeleteIDs = targets
                return true
            default:
                return false
            }
        }
    }
}

// MARK: - Settings

/// Gear icon that opens the appearance menu.
struct SettingsButton: View {
    @AppStorage(AppearanceMode.storageKey) private var appearance: AppearanceMode = .light
    @Environment(NoteStore.self) private var store
    @AppStorage(GlobalHotKey.storageKey) private var shortcutEnabled = true
    @AppStorage(MiniJotBubble.visibleKey) private var bubbleVisible = true
    @State private var launchAtLogin = LaunchAtLogin.isEnabled

    var body: some View {
        DropdownTrigger(id: "settings", style: { GhostIconButtonStyle(active: $0) }) {
            var entries: [DropdownEntry] = [.header("Appearance")]
            for mode in AppearanceMode.allCases {
                entries.append(.item(DropdownItem(title: mode.label, icon: mode.icon, checked: appearance == mode) {
                    appearance = mode
                }))
            }
            entries.append(.divider)
            entries.append(.item(DropdownItem(title: "Quick Capture Shortcut", icon: "keyboard",
                                              shortcut: GlobalHotKey.display, checked: shortcutEnabled) {
                shortcutEnabled.toggle()
            }))
            if shortcutEnabled && GlobalHotKey.status.unavailable {
                // macOS refused the shortcut: say so, and let them retry once it's free.
                entries.append(.item(DropdownItem(title: "\(GlobalHotKey.display) is used by another app · Retry",
                                                  icon: "exclamationmark.triangle.fill",
                                                  tint: Color(nsColor: .systemOrange)) {
                    GlobalHotKey.setEnabled(true)
                }))
            }
            entries.append(.item(DropdownItem(title: "Change Shortcut…", icon: "command") {
                store.editingShortcut = true
            }))
            entries.append(.item(DropdownItem(title: "Mini Jot on Screen Edge", icon: "circle.circle",
                                              checked: bubbleVisible) {
                bubbleVisible.toggle()
            }))
            entries.append(.item(DropdownItem(title: "Launch at Login", icon: "power", checked: launchAtLogin) {
                launchAtLogin = LaunchAtLogin.set(!launchAtLogin)
            }))
            return entries
        } label: { _ in
            Image(systemName: "gearshape")
                .overlay(alignment: .topTrailing) {
                    if shortcutEnabled && GlobalHotKey.status.unavailable {
                        Circle()
                            .fill(Color(nsColor: .systemOrange))
                            .frame(width: 6, height: 6)
                            .offset(x: 2, y: -1)
                    }
                }
        }
        .help(shortcutEnabled && GlobalHotKey.status.unavailable
              ? "Settings · \(GlobalHotKey.display) is used by another app" : "Settings")
        .onChange(of: shortcutEnabled) { GlobalHotKey.setEnabled(shortcutEnabled) }
        .onChange(of: bubbleVisible) { MiniJotBubble.shared.setVisible(bubbleVisible) }
        .onAppear { launchAtLogin = LaunchAtLogin.isEnabled }
    }
}

/// The app's single icon-button style: borderless, 24pt, 13pt glyph, rounded hover fill.
/// Used everywhere (sidebar toolbar, menus, editor actions) so every icon button matches.
/// `active` keeps the pressed fill while the button's dropdown is open.
struct GhostIconButtonStyle: ButtonStyle {
    var active = false

    func makeBody(configuration: Configuration) -> some View {
        GhostIconBody(configuration: configuration, active: active)
    }
}

private struct GhostIconBody: View {
    let configuration: ButtonStyleConfiguration
    let active: Bool
    @State private var hovering = false

    var body: some View {
        configuration.label
            .font(.system(size: Layout.iconGlyph, weight: .regular))
            .foregroundStyle(hovering || active ? Tokens.textSecondary : Tokens.textTertiary)
            .frame(width: Layout.iconButton, height: Layout.iconButton)
            .background(
                RoundedRectangle(cornerRadius: Layout.iconRadius, style: .continuous)
                    .fill(configuration.isPressed || active ? Tokens.rowSelected : (hovering ? Tokens.rowHover : .clear))
            )
            .contentShape(Rectangle())
            .pressFeedback(configuration.isPressed, scale: 0.94)
            .animation(Motion.hover, value: hovering)
            .onHover { hovering = $0 }
    }
}

// MARK: - Sidebar

struct SidebarView: View {
    @Environment(NoteStore.self) private var store
    @FocusState private var searchFocused: Bool
    /// Where a note being dragged over the list would land.
    @State private var dropSpot: NoteDropSpot?

    var body: some View {
        @Bindable var store = store
        let notes = store.visibleNotes

        VStack(alignment: .leading, spacing: Layout.searchGap) {
            SearchField(text: $store.query, focused: $searchFocused)

            ScrollView {
                if store.showingTrash {
                    TrashList()
                } else {
                    if !store.groups.isEmpty {
                        GroupGrid()
                            .padding(.bottom, Layout.searchGap)
                    }
                    if let group = store.group(store.activeGroupID) {
                        ActiveGroupHeader(group: group, count: notes.count)
                    }
                    LazyVStack(spacing: Layout.rowSpacing) {
                        ForEach(notes) { note in
                            NoteRow(note: note, selected: store.selection.contains(note.id))
                                .onTapGesture {
                                    searchFocused = false
                                    let flags = NSEvent.modifierFlags
                                    store.click(note.id, extend: flags.contains(.shift), toggle: flags.contains(.command))
                                }
                                .contextMenu { NoteContextMenu(note: note) }
                                // Drag to reorder (the whole selection when the note is part of it),
                                // or onto a group tile to file it there.
                                .onDrag {
                                    NoteDragSession.provider(for: store.targets(for: note.id))
                                } preview: {
                                    NoteDragPreview(title: note.displayTitle, count: store.targets(for: note.id).count)
                                }
                                .onDrop(of: [.jotNotes], delegate: NoteRowDrop(noteID: note.id, store: store, spot: $dropSpot))
                                .overlay(alignment: dropSpot?.below == true ? .bottom : .top) {
                                    if dropSpot?.noteID == note.id {
                                        // Centred in the gap between rows.
                                        DropIndicator()
                                            .offset(y: (dropSpot?.below == true ? 1 : -1) * (Layout.rowSpacing / 2 + 0.5))
                                    }
                                }
                        }
                    }
                    .padding(.bottom, Layout.margin)
                    .animation(.snappy, value: notes.map(\.id))
                }
            }
            .scrollIndicators(.never)
            .overlay(alignment: .topLeading) {
                if !store.showingTrash, notes.isEmpty {
                    Text(store.isSearching ? "No matches" : "No notes yet")
                        .font(.listTitle)
                        .foregroundStyle(Tokens.textTertiary)
                        .padding(.horizontal, Layout.rowPadding)
                        .padding(.top, 4)
                }
            }
        }
        .onChange(of: store.searchRequest) {
            FieldEditingDismissal.allowFocus()
            searchFocused = true
        }
    }
}

/// Right-click menu for a note row. Acts on the whole selection when the clicked note is part of
/// a multi-selection, otherwise on that note alone.
struct NoteContextMenu: View {
    let note: Note
    @Environment(NoteStore.self) private var store

    var body: some View {
        let targets = store.targets(for: note.id)
        let multiple = targets.count > 1

        Button(multiple ? "Group \(targets.count) Notes…" : "New Group from Note…") {
            store.pendingGroupNoteIDs = targets
        }
        if !store.groups.isEmpty {
            Menu("Add to Group") {
                ForEach(store.groups) { group in
                    Button(group.name) { withAnimation(.snappy) { store.move(targets, to: group.id) } }
                }
            }
        }
        if targets.contains(where: { store.note($0)?.groupID != nil }) {
            Button(multiple ? "Remove \(targets.count) Notes from Group" : "Remove from Group") {
                withAnimation(.snappy) { store.move(targets, to: nil) }
            }
        }

        if !multiple {
            Divider()
            Button(note.pinned ? "Unpin" : "Pin") { withAnimation(.snappy) { store.togglePin(note.id) } }
            Button("Duplicate") { withAnimation(.snappy) { store.duplicate(note.id) } }
            Button("Copy Text") { store.copyToPasteboard(note.id) }
        }
        Divider()
        Button(multiple ? "Delete \(targets.count) Notes…" : "Delete…", role: .destructive) {
            store.pendingDeleteIDs = targets
        }
    }
}

// MARK: - Groups

/// Groups as a three-column grid of rounded tiles, each holding a coloured letter badge.
struct GroupGrid: View {
    @Environment(NoteStore.self) private var store
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 3)

    var body: some View {
        LazyVGrid(columns: columns, spacing: 6) {
            ForEach(store.groups) { group in
                GroupTile(group: group, active: store.activeGroupID == group.id)
            }
        }
        .animation(.snappy, value: store.groups.map(\.id))
    }
}

struct GroupTile: View {
    let group: NoteGroup
    let active: Bool
    @Environment(NoteStore.self) private var store
    @State private var hovering = false
    /// A note is being dragged over the tile.
    @State private var dropTargeted = false

    var body: some View {
        Button {
            withAnimation(.snappy) { store.toggleGroup(group.id) }
        } label: {
            GroupBadge(group: group, size: 22)
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(active || dropTargeted ? Tokens.tileActive : (hovering ? Tokens.tileHover : Tokens.tile))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Tokens.textTertiary, lineWidth: 1)
                        .opacity(dropTargeted ? 1 : 0)
                )
                .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                // On the label, not the Button: a Button doesn't take drops on macOS.
                .onDrop(of: [.jotNotes], delegate: GroupTileDrop(groupID: group.id, store: store, targeted: $dropTargeted))
        }
        .buttonStyle(PressableButtonStyle(scale: 0.96))
        // Grows slightly while a note hovers over it, so it reads as "drop here".
        .scaleEffect(dropTargeted ? 1.04 : 1)
        .onHover { hovering = $0 }
        .animation(Motion.hover, value: hovering)
        .animation(Motion.easeOut(0.18), value: dropTargeted)
        .help("\(group.name) · \(store.noteCount(in: group.id)) notes")
        .contextMenu {
            Button("Rename…") { store.pendingRenameGroupID = group.id }
            Divider()
            Button("Delete Group", role: .destructive) { withAnimation(.snappy) { store.deleteGroup(group.id) } }
        }
    }
}

/// A group's mark: its colour with the first letter of its name.
struct GroupBadge: View {
    let group: NoteGroup
    var size: CGFloat = 22

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
            .fill(GroupPalette.color(group.color))
            .overlay(
                // Faint rim keeps the badge distinct from the tile, notably graphite in dark mode.
                RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                    .strokeBorder(.white.opacity(0.14), lineWidth: 1)
            )
            .frame(width: size, height: size)
            .overlay(
                Text(group.initial)
                    .font(.system(size: size * 0.5, weight: .semibold))
                    .foregroundStyle(.white)
            )
    }
}

/// Above the list while a group is open: its badge, name and note count, with a button back to all notes.
struct ActiveGroupHeader: View {
    let group: NoteGroup
    let count: Int
    @Environment(NoteStore.self) private var store

    var body: some View {
        HStack(spacing: 8) {
            GroupBadge(group: group, size: 16)
            Text(group.name)
                .font(.listTitleStrong)
                .foregroundStyle(Tokens.text)
                .lineLimit(1)
            Text("\(count)")
                .font(.listMeta)
                .foregroundStyle(Tokens.textTertiary)
            Spacer(minLength: 4)
            Button {
                withAnimation(.snappy) { store.toggleGroup(group.id) }
            } label: {
                Image(systemName: "xmark")
            }
            .buttonStyle(GhostIconButtonStyle())
            .help("Show all notes")
        }
        .padding(.leading, Layout.rowPadding)
        .frame(height: Layout.rowHeight)
        .padding(.bottom, 2)
    }
}

/// Borderless search, sized like a row. A light pill appears on hover (same shade as row hover)
/// and a stronger one while focused (same as the selected row).
struct SearchField: View {
    @Binding var text: String
    var focused: FocusState<Bool>.Binding
    @State private var hovering = false

    var body: some View {
        HStack(spacing: Tokens.spacer2) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13, weight: .regular))
                .foregroundStyle(Tokens.textSecondary)
                .frame(width: 16, height: 16)
            TextField("", text: $text, prompt: Text("Search").foregroundStyle(Tokens.textSecondary))
                .textFieldStyle(.plain)
                .font(.listTitle)
                .foregroundStyle(Tokens.text)
                .focusEffectDisabled()
                .focused(focused)
                .onExitCommand {
                    text = ""
                    focused.wrappedValue = false
                }
            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(Tokens.textTertiary)
                }
                .buttonStyle(PressableButtonStyle(scale: 0.9))
                .transition(.opacity.combined(with: .scale(0.8)))
            }
        }
        .animation(Motion.easeOut(0.15), value: text.isEmpty)
        .padding(.horizontal, Layout.rowPadding)
        .frame(height: Layout.rowHeight)
        .background(
            RoundedRectangle(cornerRadius: Layout.rowRadius, style: .continuous)
                .fill(focused.wrappedValue ? Tokens.rowSelected : (hovering ? Tokens.rowHover : .clear))
        )
        .contentShape(RoundedRectangle(cornerRadius: Layout.rowRadius, style: .continuous))
        .onHover { hovering = $0 }
        .onTapGesture { focused.wrappedValue = true } // whole pill is clickable, not just the text
        .animation(.easeOut(duration: 0.15), value: focused.wrappedValue)
        .animation(Motion.hover, value: hovering)
    }
}

struct SortMenu: View {
    @Environment(NoteStore.self) private var store

    var body: some View {
        DropdownTrigger(id: "sort", alignment: .trailing, style: { GhostIconButtonStyle(active: $0) }) {
            [.header("Sort By")] + SortOrder.allCases.map { order in
                .item(DropdownItem(title: order.label, icon: order.icon, checked: store.sort == order) {
                    withAnimation(.snappy) { store.sort = order }
                })
            }
        } label: { _ in
            Image(systemName: "arrow.up.arrow.down")
        }
        .help("Sort by \(store.sort.label.lowercased())")
    }
}

/// Single-line row (Figma list item): 30pt, 8pt padding and corners. Title and date in secondary
/// grey; the selected row has a bg/tertiary fill and a medium-weight title in the default colour.
struct NoteRow: View {
    let note: Note
    let selected: Bool
    /// Replaces the edited date on the right (Recently Deleted shows the days left).
    var stamp: String?
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 6) {
            Text(note.displayTitle)
                .font(selected ? .bodyStrong : .listTitle)
                .foregroundStyle(selected ? Tokens.text : Tokens.textSecondary)
                .lineLimit(1)
            Spacer(minLength: 8)
            if note.pinned, stamp == nil {
                Image(systemName: "pin.fill")
                    .font(.system(size: 8))
                    .foregroundStyle(Tokens.textTertiary)
                    .rotationEffect(.degrees(35))
                    .help("Pinned")
            }
            Text(stamp ?? note.modified.listStamp)
                .font(.listTitle)
                .foregroundStyle(Tokens.textSecondary)
                .lineLimit(1)
                .fixedSize()
        }
        .padding(.horizontal, Layout.rowPadding)
        .frame(height: Layout.rowHeight)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: Layout.rowRadius, style: .continuous)
                .fill(selected ? Tokens.rowSelected : (hovering ? Tokens.rowHover : .clear))
        )
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
    }
}

// MARK: - Recently Deleted

/// The sidebar while Recently Deleted is open: a header with Empty and close, then the deleted
/// notes, newest first, each with the days it has left.
struct TrashList: View {
    @Environment(NoteStore.self) private var store

    var body: some View {
        let items = store.visibleTrash
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text("Recently Deleted")
                    .font(.listTitleStrong)
                    .foregroundStyle(Tokens.text)
                    .lineLimit(1)
                Text("\(store.trash.count)")
                    .font(.listMeta)
                    .foregroundStyle(Tokens.textTertiary)
                Spacer(minLength: 4)
                if !store.trash.isEmpty {
                    Button("Empty") { store.pendingPermanentDeleteIDs = store.trash.map(\.id) }
                        .buttonStyle(CompactButtonStyle())
                        .help("Delete every note here permanently")
                }
                Button {
                    withAnimation(.snappy) { store.toggleTrash() }
                } label: {
                    Image(systemName: "xmark")
                }
                .buttonStyle(GhostIconButtonStyle())
                .help("Back to notes")
            }
            .padding(.leading, Layout.rowPadding)
            .frame(height: Layout.rowHeight)
            .padding(.bottom, 2)

            LazyVStack(spacing: Layout.rowSpacing) {
                ForEach(items) { item in
                    NoteRow(note: item.note, selected: store.trashSelectedID == item.id, stamp: item.daysLeftLabel)
                        .help("Deleted \(item.deleted.listStamp) · removed for good in \(item.daysLeftLabel)")
                        .onTapGesture { store.trashSelectedID = item.id }
                        .contextMenu {
                            Button("Restore") { withAnimation(.snappy) { store.restoreFromTrash([item.id]) } }
                            Divider()
                            Button("Delete Permanently…", role: .destructive) { store.pendingPermanentDeleteIDs = [item.id] }
                        }
                }
            }
            .padding(.bottom, Layout.margin)
            .animation(.snappy, value: items.map(\.id))

            if items.isEmpty {
                Text(store.isSearching ? "No matches" : "Nothing here")
                    .font(.listTitle)
                    .foregroundStyle(Tokens.textTertiary)
                    .padding(.horizontal, Layout.rowPadding)
                    .padding(.top, 4)
            }
        }
    }
}

/// A deleted note in the editor card: read-only, with Restore and Delete Permanently.
struct DeletedNoteView: View {
    let item: DeletedNote
    @Environment(NoteStore.self) private var store
    @State private var formatter = RichFormatter()

    var body: some View {
        ZStack(alignment: .top) {
            RichTextEditor(text: .constant(item.note.body), focusRequest: 0, formatter: formatter,
                           selectionRect: .constant(nil), topInset: EditorView.bodyTopInset,
                           bottomInset: EditorView.footerHeight, editable: false)
                .modifier(EditorColumn())

            EdgeBackdrop(edge: .top, solidFraction: (EditorView.headerHeight - 6) / EditorView.backdropHeight)
                .frame(height: EditorView.backdropHeight)
                .frame(maxWidth: .infinity)
            EdgeBackdrop(edge: .bottom, solidFraction: 0.25)
                .frame(height: EditorView.footerHeight)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)

            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: Layout.iconSpacing) {
                    Text("Deleted \(item.deleted.formatted(.dateTime.weekday(.wide).day().month(.wide))) · \(item.daysLeftLabel) left")
                        .font(.bodyRegular)
                        .foregroundStyle(Tokens.textTertiary)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    Button {
                        store.pendingPermanentDeleteIDs = [item.id]
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(GhostIconButtonStyle())
                    .help("Delete permanently")
                    Button("Restore") { withAnimation(.snappy) { store.restoreFromTrash([item.id]) } }
                        .buttonStyle(CompactButtonStyle(prominent: true))
                }
                .frame(height: Layout.iconButton)

                Text(item.note.title.isEmpty ? EditorView.defaultTitle : item.note.title)
                    .font(.headingLarge)   // same as the editable title
                    .tracking(TypeScale.headingLarge.kern)
                    .foregroundStyle(item.note.title.isEmpty ? Tokens.textTertiary : Tokens.text)
                    .lineLimit(1)
                    .frame(height: 32)
                    .padding(.top, Layout.headerToTitle)
            }
            .padding(.top, Layout.cardPadding)
            .modifier(EditorColumn())
        }
    }
}

// MARK: - Editor

struct EditorView: View {
    let id: UUID
    @Environment(NoteStore.self) private var store
    /// Bumped to move the cursor into the title / the body.
    @State private var titleFocusRequest = 0
    @State private var bodyFocusRequest = 0
    @State private var copied = false
    /// Where the body's selection is (drives the format bar).
    @State private var selectionRect: CGRect?
    @State private var formatter = RichFormatter()

    var body: some View {
        if let note = store.note(id) {
            ZStack(alignment: .top) {
                // body/large/regular: 13 / 22. The body runs the card's full height with its text
                // starting below the title, so it scrolls up under the header instead of being
                // cut off at the title's edge.
                RichTextEditor(text: binding(\.body), focusRequest: bodyFocusRequest,
                               formatter: formatter, selectionRect: $selectionRect,
                               topInset: Self.bodyTopInset, bottomInset: Self.footerHeight)
                    .overlay(alignment: .topLeading) {
                        if note.body.isEmpty {
                            Text("Start writing...")
                                .font(.bodyRegular)
                                .foregroundStyle(Tokens.textTertiary)
                                .padding(.top, Self.bodyTopInset)
                                .allowsHitTesting(false)
                        }
                    }
                    .modifier(EditorColumn())

                // Text passing under the header blurs and fades into the card colour.
                EdgeBackdrop(edge: .top, solidFraction: (Self.headerHeight - 6) / Self.backdropHeight)
                    .frame(height: Self.backdropHeight)
                    .frame(maxWidth: .infinity)

                // …and at the bottom, text fades out into the card's edge instead of being cut.
                EdgeBackdrop(edge: .bottom, solidFraction: 0.25)
                    .frame(height: Self.footerHeight)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)

                VStack(alignment: .leading, spacing: 0) {
                    // Header row (24pt): edited date on the left, note actions on the right.
                    HStack(spacing: Layout.iconSpacing) {
                        Text("Edited " + note.modified.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                            .font(.bodyRegular)
                            .foregroundStyle(Tokens.textTertiary)
                            .lineLimit(1)
                        Spacer(minLength: 8)

                        Button {
                            withAnimation(.snappy) { store.togglePin(id) }
                        } label: {
                            Image(systemName: note.pinned ? "pin.fill" : "pin")
                        }
                        .buttonStyle(GhostIconButtonStyle())
                        .help(note.pinned ? "Unpin (⇧⌘P)" : "Pin (⇧⌘P)")

                        Button {
                            store.copyToPasteboard(id)
                            copied = true
                            Task {
                                try? await Task.sleep(for: .seconds(1.4))
                                copied = false
                            }
                        } label: {
                            Image(systemName: copied ? "checkmark" : "square.on.square")
                                .contentTransition(.symbolEffect(.replace))
                        }
                        .buttonStyle(GhostIconButtonStyle())
                        .help("Copy note text (⇧⌘C)")

                        Button {
                            store.pendingDeleteIDs = [id]
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(GhostIconButtonStyle())
                        .help("Delete note (⌥⌘⌫)")
                    }
                    .frame(height: Layout.iconButton)

                    // heading/large: 24 / 32. An untitled note shows "Untitled" in grey as editable
                    // text with the cursor after it; typing replaces it (see `titleBinding`).
                    TitleEditor(text: titleBinding, isDefault: note.title.isEmpty, focusRequest: titleFocusRequest) {
                        bodyFocusRequest += 1
                    }
                    .frame(height: 32)
                        .padding(.top, Layout.headerToTitle)
                }
                .padding(.top, Layout.cardPadding)
                .modifier(EditorColumn())

                // Above the header too: the bar may rise over the title.
                GeometryReader { proxy in
                    ZStack(alignment: .topLeading) {
                        // Full-size, so the bar's alignment guides place it within the editor.
                        // Alone in the stack, the bar would always sit in the top-left corner.
                        Color.clear
                            .frame(width: proxy.size.width, height: proxy.size.height)
                            .allowsHitTesting(false)
                        if let rect = selectionRect {
                            let origin = Self.formatBarOffset(for: rect, in: proxy.size)
                            // Placed by alignment guides (not .offset) so the scale-in
                            // grows from the bar's own edge nearest the selection.
                            FormatBar(formatter: formatter)
                                .alignmentGuide(.leading) { _ in -origin.width }
                                .alignmentGuide(.top) { _ in -origin.height }
                                .transition(Self.formatBarTransition(above: origin.height < rect.minY))
                        }
                    }
                    .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
                }
                .animation(Motion.easeOut(0.16), value: selectionRect == nil)
                .modifier(EditorColumn())
            }
            .onAppear(perform: focusTitleIfRequested)
            .onChange(of: store.focusTitleRequest) { focusTitleIfRequested() }
        }
    }

    static let defaultTitle = "Untitled"

    /// Card top to the title's bottom: padding, header row, gap, 32pt title.
    static let headerHeight = Layout.cardPadding + Layout.iconButton + Layout.headerToTitle + 32
    /// Where the body's first line box starts (22pt lines put the first glyph line 3pt lower).
    static let bodyTopInset = headerHeight + Layout.titleToBody + Tokens.bodyLineSpacing / 2
    /// The frosted band ends where the first line's letters begin (a few points into its line
    /// box), so text at rest isn't dimmed but the fade has room to be gradual.
    static let backdropHeight = bodyTopInset + 4
    /// The bottom band (and the room below the last line, so scrolled to the end it's clear).
    static let footerHeight: CGFloat = 40

    /// The title as shown in the field. An empty title displays as "Untitled"; while it does,
    /// typing after it replaces it, deleting from it clears it, and replacing it outright (say,
    /// after select-all) keeps just what was typed. "Untitled" itself is never saved as a title.
    private var titleBinding: Binding<String> {
        Binding(
            get: {
                let title = store.note(id)?.title ?? ""
                return title.isEmpty ? Self.defaultTitle : title
            },
            set: { value in
                let isDefault = store.note(id)?.title.isEmpty ?? true
                let newTitle = isDefault ? Self.replacingDefaultTitle(with: value) : value
                store.edit(id) { $0.title = newTitle }
                // The title view re-reads the binding and shows the result ("Untitled" again when
                // cleared), cursor at the end.
            }
        )
    }

    /// Centred above the selection and kept within the editor's width. It may rise over the title
    /// (still inside the card); only near the very top of the card does it drop below the line.
    static func formatBarOffset(for rect: CGRect, in size: CGSize) -> CGSize {
        let bar = FormatBar.size
        let x = min(max(rect.midX - bar.width / 2, 0), max(size.width - bar.width, 0))
        // The editor's frame starts at the card's top edge, so "above" just has to stay in the card.
        let above = rect.minY - bar.height - 6
        let y = above >= 4 ? above : rect.maxY + 6
        return CGSize(width: x, height: y)
    }

    /// The format bar grows out of the selection (from its bottom edge when above it, top edge
    /// when below) and leaves faster than it arrives. Reduce Motion keeps just the fade.
    static func formatBarTransition(above: Bool) -> AnyTransition {
        let fadeOut = AnyTransition.opacity.animation(.easeOut(duration: 0.1))
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            return .asymmetric(insertion: .opacity, removal: fadeOut)
        }
        return .asymmetric(
            insertion: .opacity.combined(with: .scale(scale: 0.96, anchor: above ? .bottom : .top)),
            removal: fadeOut
        )
    }

    /// What an edit of the displayed "Untitled" means. Text inserted anywhere in it (wherever the
    /// cursor was) becomes the whole title; a single deleted character clears it; anything else
    /// (e.g. select-all then typing) is taken as typed.
    static func replacingDefaultTitle(with value: String) -> String {
        if value == defaultTitle { return "" }   // the field writing back what it shows: no change
        let d = Array(defaultTitle), v = Array(value)
        let maxShared = min(d.count, v.count)
        var prefix = 0
        while prefix < maxShared && v[prefix] == d[prefix] { prefix += 1 }
        var suffix = 0
        while suffix < maxShared - prefix && v[v.count - 1 - suffix] == d[d.count - 1 - suffix] { suffix += 1 }
        if v.count > d.count, prefix + suffix == d.count {
            return String(v[prefix..<(v.count - suffix)])   // inserted into "Untitled"
        }
        if v.count == d.count - 1, prefix + suffix == v.count {
            return ""                                        // one character deleted
        }
        return value
    }

    /// For a freshly created note: focus the title and put the cursor at the end of its text.
    private func focusTitleIfRequested() {
        guard store.focusTitleRequest == id else { return }
        store.focusTitleRequest = nil
        titleFocusRequest += 1
    }

    private func binding(_ key: WritableKeyPath<Note, String>) -> Binding<String> {
        Binding(
            get: { store.note(id)?[keyPath: key] ?? "" },
            set: { value in store.edit(id) { $0[keyPath: key] = value } }
        )
    }
}

/// The editor's reading column: capped at `Layout.editorMaxWidth`, centred, on the card's side
/// padding. Top and bottom are handled per layer, so the body can run under both edges.
private struct EditorColumn: ViewModifier {
    func body(content: Content) -> some View {
        content
            .frame(maxWidth: Layout.editorMaxWidth, maxHeight: .infinity, alignment: .topLeading)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .padding(.horizontal, Layout.cardSidePadding)
    }
}

/// A frosted band at the card's top or bottom edge: text scrolling under it is blurred and
/// tinted with the card colour. Fully frosted at the edge for `solidFraction` of its height
/// (at the top: down to just under the title's letters), then fading out towards the text.
private struct EdgeBackdrop: View {
    let edge: VerticalEdge
    let solidFraction: CGFloat

    var body: some View {
        ZStack {
            WithinWindowBlur()
            Tokens.bg.opacity(0.88)
        }
        .mask(
            LinearGradient(stops: [
                .init(color: .black, location: 0),
                .init(color: .black, location: solidFraction),
                .init(color: .clear, location: 1),
            ], startPoint: edge == .top ? .top : .bottom, endPoint: edge == .top ? .bottom : .top)
        )
        .allowsHitTesting(false)
    }
}

/// Blurs the window content behind it (not the desktop). Lets every click and scroll through.
private struct WithinWindowBlur: NSViewRepresentable {
    final class BlurView: NSVisualEffectView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    func makeNSView(context: Context) -> BlurView {
        let view = BlurView()
        view.blendingMode = .withinWindow
        view.material = .headerView
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: BlurView, context: Context) {}
}

// MARK: - Quick capture (menu bar popover)

/// Capture a note without opening the main window. Same surfaces as the main window: the grey
/// window background, a bordered white card to write in, 24pt controls and 30pt recent rows.
struct QuickCaptureView: View {
    @Environment(NoteStore.self) private var store
    @Environment(\.openWindow) private var openWindow
    @State private var text = ""
    @State private var savedFlash = false
    @FocusState private var focused: Bool

    private var canSave: Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: Layout.margin) {
            HStack(spacing: Layout.iconSpacing) {
                Text(savedFlash ? "Saved to Jot" : "Jot")
                    .font(.bodyStrong)
                    .foregroundStyle(savedFlash ? Tokens.textSecondary : Tokens.text)
                    .contentTransition(.opacity)
                Spacer()
                Button { showMainWindow(select: nil) } label: {
                    Image(systemName: "macwindow")
                }
                .buttonStyle(GhostIconButtonStyle())
                .help("Open Jot")
            }
            .frame(height: Layout.iconButton)

            let card = RoundedRectangle(cornerRadius: Layout.cardRadius, style: .continuous)
            TextEditor(text: $text)
                .font(.bodyRegular)
                .lineSpacing(Tokens.bodyLineSpacing)
                .foregroundStyle(Tokens.text)
                .scrollContentBackground(.hidden)
                .scrollIndicators(.never)
                .focused($focused)
                .padding(.horizontal, -5) // line-fragment padding, so text sits on the card padding
                .overlay(alignment: .topLeading) {
                    if text.isEmpty {
                        Text("Start writing...")
                            .font(.bodyRegular)
                            .foregroundStyle(Tokens.textTertiary)
                            .allowsHitTesting(false)
                    }
                }
                .padding(Layout.margin)
                .frame(height: 132)
                .background(card.fill(Tokens.bg))
                .overlay(card.strokeBorder(Tokens.border, lineWidth: 1))

            HStack(spacing: Layout.iconSpacing) {
                HStack(spacing: 6) {
                    ShortcutKeys("⌘↩")
                    Text("to save")
                }
                .font(.listMeta)
                .foregroundStyle(Tokens.textTertiary)
                Spacer()
                Button("Save") { save() }
                    .buttonStyle(CompactButtonStyle(prominent: true))
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(!canSave)
            }

            let recent = store.recent(3)
            if !recent.isEmpty {
                VStack(alignment: .leading, spacing: Layout.rowSpacing) {
                    Text("Recent")
                        .font(.listMeta)
                        .foregroundStyle(Tokens.textTertiary)
                        .padding(.leading, Layout.rowPadding)
                    ForEach(recent) { note in
                        RecentNoteRow(note: note) { showMainWindow(select: note.id) }
                    }
                }
            }
        }
        .padding(Layout.margin)
        .frame(width: 340)
        .background(Tokens.bgSecondary)
        .tint(Tokens.text)
        .onAppear {
            MainWindow.openAction = openWindow
            FieldEditingDismissal.allowFocus()
            focused = true
        }
    }

    private func save() {
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { return }
        store.createNote(body: body, select: false)
        text = ""
        withAnimation(Motion.easeOut(0.2)) { savedFlash = true }
        Task {
            try? await Task.sleep(for: .seconds(1.6))
            withAnimation(Motion.easeOut(0.25)) { savedFlash = false }
        }
    }

    private func showMainWindow(select id: UUID?) {
        if let id { store.reveal(id) }
        openWindow(id: "main")
        NSApp.activate()
    }
}

/// A recent note in the capture view, styled like a sidebar row.
private struct RecentNoteRow: View {
    let note: Note
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(note.displayTitle)
                    .font(.listTitle)
                    .foregroundStyle(Tokens.textSecondary)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text(note.modified.listStamp)
                    .font(.listTitle)
                    .foregroundStyle(Tokens.textSecondary)
                    .fixedSize()
            }
            .padding(.horizontal, Layout.rowPadding)
            .frame(height: Layout.rowHeight)
            .background(
                RoundedRectangle(cornerRadius: Layout.rowRadius, style: .continuous)
                    .fill(hovering ? Tokens.rowHover : .clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableButtonStyle(scale: 0.98))
        .onHover { hovering = $0 }
        .animation(Motion.hover, value: hovering)
    }
}
