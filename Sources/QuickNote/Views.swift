import SwiftUI

// MARK: - Main window

/// Window layout: a quiet sidebar on the window background, and the editor as an inset card.
/// Proportions follow the Search browser (searchbrowser.app): a narrow sidebar of single-line
/// rows, controls beside the traffic lights, and a content card a few points in from the edges.
enum Layout {
    /// Sidebar width: user-resizable by dragging its right edge (remembered between launches).
    static let sidebarWidth: CGFloat = 240
    static let sidebarWidthRange: ClosedRange<CGFloat> = 200...420
    /// Row highlights sit 8pt in from the sidebar edges; text sits 8pt inside them (16pt line).
    static let sidebarInset: CGFloat = 8
    static let rowPadding: CGFloat = 8
    static let rowHeight: CGFloat = 28
    static let rowRadius: CGFloat = 7
    /// Gap between the editor card and the window edges, and its corner radius.
    static let cardInset: CGFloat = 8
    static let cardRadius: CGFloat = 10
    /// Padding inside the editor card.
    static let cardPadding: CGFloat = 32
    /// Top inset when there's no title bar (full screen).
    static let windowMargin: CGFloat = 20
    /// Below the title bar (which holds the native traffic lights).
    static let belowTitleBar: CGFloat = 8
    /// Every icon button in the app: one compact size, glyph size and hover shape.
    static let iconButton: CGFloat = 24
    static let iconGlyph: CGFloat = 13
    static let iconRadius: CGFloat = 6
    static let iconSpacing: CGFloat = 2
    /// Reading width for the note text; only matters on wide or full-screen windows.
    static let editorMaxWidth: CGFloat = 680
}

struct ContentView: View {
    @Environment(NoteStore.self) private var store
    @AppStorage(AppearanceMode.storageKey) private var appearance: AppearanceMode = .light
    @AppStorage("sidebarWidth") private var storedSidebarWidth: Double = Layout.sidebarWidth
    @State private var groupName = ""

    private var sidebarWidth: CGFloat {
        min(max(storedSidebarWidth, Layout.sidebarWidthRange.lowerBound), Layout.sidebarWidthRange.upperBound)
    }

    var body: some View {
        GeometryReader { proxy in
            // The top safe area is the native title bar; it's 0 in full screen.
            let titleBar = proxy.safeAreaInsets.top
            HStack(spacing: 0) {
                SidebarView()
                    .padding(.top, titleBar + (titleBar > 0 ? Layout.belowTitleBar : Layout.windowMargin))
                    .frame(width: sidebarWidth)
                    .overlay(alignment: .bottomLeading) {
                        // +2 puts the icon glyphs on the same column as the search magnifier.
                        SidebarToolbar()
                            .padding(.leading, Layout.sidebarInset + 2)
                            .padding(.bottom, Layout.sidebarInset)
                    }

                EditorCard()
                    .padding([.top, .trailing, .bottom], Layout.cardInset)
            }
            .overlay(alignment: .topLeading) {
                SidebarResizeHandle(width: $storedSidebarWidth)
                    .offset(x: sidebarWidth - SidebarResizeHandle.hitWidth / 2 - 2)
                    .padding(.vertical, Layout.cardInset)
            }
            .ignoresSafeArea()
        }
        .background {
            // Clicking empty space ends text editing, as in native apps (AppKit keeps a text field
            // focused through clicks on non-focusable areas otherwise).
            SidebarMaterial()
                .overlay(Color.clear.contentShape(Rectangle()).onTapGesture {
                    NSApp.keyWindow?.makeFirstResponder(nil)
                })
                .ignoresSafeArea()
        }
        .tint(Tokens.text)
        .frame(minWidth: 700, minHeight: 460)
        .onChange(of: appearance, initial: true) { appearance.apply() }
        .alert("New Group", isPresented: Binding(
            get: { store.pendingGroupNoteIDs != nil },
            set: { if !$0 { store.pendingGroupNoteIDs = nil } }
        )) {
            TextField("Group name", text: $groupName)
            Button("Create") {
                if let ids = store.pendingGroupNoteIDs {
                    withAnimation(.snappy) { store.createGroup(named: groupName, with: ids) }
                }
                store.pendingGroupNoteIDs = nil
            }
            .keyboardShortcut(.defaultAction)
            Button("Cancel", role: .cancel) { store.pendingGroupNoteIDs = nil }
        } message: {
            let n = store.pendingGroupNoteIDs?.count ?? 0
            Text(n == 1 ? "Name a group for this note." : "Name a group for these \(n) notes.")
        }
        .alert("Rename Group", isPresented: Binding(
            get: { store.pendingRenameGroupID != nil },
            set: { if !$0 { store.pendingRenameGroupID = nil } }
        )) {
            TextField("Group name", text: $groupName)
            Button("Rename") {
                if let id = store.pendingRenameGroupID { store.renameGroup(id, to: groupName) }
                store.pendingRenameGroupID = nil
            }
            .keyboardShortcut(.defaultAction)
            Button("Cancel", role: .cancel) { store.pendingRenameGroupID = nil }
        }
        .onChange(of: store.pendingGroupNoteIDs) { groupName = "" }
        .onChange(of: store.pendingRenameGroupID) { groupName = store.group(store.pendingRenameGroupID)?.name ?? "" }
        .confirmationDialog(
            "Delete “\(store.note(store.pendingDeleteID)?.displayTitle ?? "")”?",
            isPresented: Binding(
                get: { store.pendingDeleteID != nil },
                set: { if !$0 { store.pendingDeleteID = nil } }
            )
        ) {
            Button("Delete Note", role: .destructive) {
                if let id = store.pendingDeleteID {
                    withAnimation(.snappy) { store.delete(id) }
                }
                store.pendingDeleteID = nil
            }
        } message: {
            Text("This can’t be undone.")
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
            .animation(.easeOut(duration: 0.12), value: active)
            .help("Drag to resize the sidebar. Double-click to reset.")
    }
}

/// Settings, new note and sort in one row at the bottom of the sidebar. Its left edge lines up
/// with the note rows' highlight, so icons and rows share one column.
struct SidebarToolbar: View {
    @Environment(NoteStore.self) private var store

    var body: some View {
        HStack(spacing: Layout.iconSpacing) {
            SettingsButton()

            Button {
                withAnimation(.snappy) { _ = store.createNote() }
            } label: {
                Image(systemName: "square.and.pencil")
            }
            .buttonStyle(GhostIconButtonStyle())
            .help("New Note (⌘N)")

            SortMenu()
        }
    }
}

/// The editor surface: an opaque rounded card resting on the sidebar background.
struct EditorCard: View {
    @Environment(NoteStore.self) private var store

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Layout.cardRadius, style: .continuous)
        Group {
            if store.selection.count > 1 {
                MultiSelectionView(count: store.selection.count)
            } else if let id = store.selectedID, store.note(id) != nil {
                EditorView(id: id).id(id)
            } else {
                Text(store.notes.isEmpty ? "Press ⌘N to start a note" : "No note selected")
                    .font(.bodyRegular)
                    .foregroundStyle(Tokens.textTertiary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(shape.fill(Tokens.bg))
        .clipShape(shape)
        .overlay(shape.strokeBorder(Tokens.cardBorder, lineWidth: 1))
        .shadow(color: .black.opacity(0.04), radius: 2, y: 0.5)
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
            Button("Group Notes…") { store.pendingGroupNoteIDs = store.multiSelection }
                .buttonStyle(OutlineButtonStyle(shape: .capsule))
            Text("⇧-click selects a range · ⌘-click adds or removes a note")
                .font(.listMeta)
                .foregroundStyle(Tokens.textTertiary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Settings

/// Gear icon that opens the appearance menu.
struct SettingsButton: View {
    @AppStorage(AppearanceMode.storageKey) private var appearance: AppearanceMode = .light

    var body: some View {
        Menu {
            Picker("Appearance", selection: $appearance) {
                ForEach(AppearanceMode.allCases) { mode in
                    Label(mode.label, systemImage: mode.icon).tag(mode)
                }
            }
            .pickerStyle(.inline)
        } label: {
            Image(systemName: "gearshape")
        }
        .menuStyle(.button)
        .buttonStyle(GhostIconButtonStyle())
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Settings")
    }
}

/// The app's single icon-button style: borderless, 24pt, 13pt glyph, rounded hover fill.
/// Used everywhere (sidebar toolbar, menus, editor actions) so every icon button matches.
struct GhostIconButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        GhostIconBody(configuration: configuration)
    }
}

private struct GhostIconBody: View {
    let configuration: ButtonStyleConfiguration
    @State private var hovering = false

    var body: some View {
        configuration.label
            .font(.system(size: Layout.iconGlyph, weight: .regular))
            .foregroundStyle(hovering ? Tokens.textSecondary : Tokens.textTertiary)
            .frame(width: Layout.iconButton, height: Layout.iconButton)
            .background(
                RoundedRectangle(cornerRadius: Layout.iconRadius, style: .continuous)
                    .fill(configuration.isPressed ? Tokens.rowSelected : (hovering ? Tokens.rowHover : .clear))
            )
            .contentShape(Rectangle())
            .animation(.easeOut(duration: 0.12), value: hovering)
            .onHover { hovering = $0 }
    }
}

// MARK: - Sidebar

struct SidebarView: View {
    @Environment(NoteStore.self) private var store
    @FocusState private var searchFocused: Bool

    var body: some View {
        @Bindable var store = store
        let notes = store.visibleNotes

        VStack(alignment: .leading, spacing: 6) {
            SearchField(text: $store.query, focused: $searchFocused)

            ScrollView {
                if !store.groups.isEmpty {
                    GroupGrid()
                        .padding(.bottom, 10)
                }
                if let group = store.group(store.activeGroupID) {
                    ActiveGroupHeader(group: group, count: notes.count)
                }
                LazyVStack(spacing: 2) {
                    ForEach(notes) { note in
                        NoteRow(note: note, selected: store.selection.contains(note.id))
                            .onTapGesture {
                                searchFocused = false
                                let flags = NSEvent.modifierFlags
                                store.click(note.id, extend: flags.contains(.shift), toggle: flags.contains(.command))
                            }
                            .contextMenu { NoteContextMenu(note: note) }
                    }
                }
                .padding(.bottom, 40) // last row can scroll clear of the bottom toolbar
                .animation(.snappy, value: notes.map(\.id))
            }
            .scrollIndicators(.never)
            .overlay(alignment: .topLeading) {
                if notes.isEmpty {
                    Text(store.isSearching ? "No matches" : "No notes yet")
                        .font(.listTitle)
                        .foregroundStyle(Tokens.textTertiary)
                        .padding(.horizontal, Layout.rowPadding)
                        .padding(.top, 4)
                }
            }
        }
        .padding(.horizontal, Layout.sidebarInset)
        .onChange(of: store.searchRequest) { searchFocused = true }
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
            Divider()
            Button("Delete…", role: .destructive) { store.pendingDeleteID = note.id }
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

    var body: some View {
        Button {
            withAnimation(.snappy) { store.toggleGroup(group.id) }
        } label: {
            GroupBadge(group: group, size: 22)
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(active ? Tokens.tileActive : (hovering ? Tokens.tileHover : Tokens.tile))
                )
                .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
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
                .font(.listTitle.weight(.medium))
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
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12, weight: .regular))
                .foregroundStyle(Tokens.textTertiary)
            TextField("", text: $text, prompt: Text("Search").foregroundStyle(Tokens.textTertiary))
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
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, Layout.rowPadding)
        .frame(height: Layout.rowHeight)
        .background(
            Capsule(style: .circular)
                .fill(focused.wrappedValue ? Tokens.rowSelected : (hovering ? Tokens.rowHover : .clear))
        )
        .contentShape(Capsule(style: .circular))
        .onHover { hovering = $0 }
        .onTapGesture { focused.wrappedValue = true } // whole pill is clickable, not just the text
        .animation(.easeOut(duration: 0.15), value: focused.wrappedValue)
        .animation(.easeOut(duration: 0.12), value: hovering)
    }
}

struct SortMenu: View {
    @Environment(NoteStore.self) private var store

    var body: some View {
        @Bindable var store = store
        Menu {
            Picker("Sort By", selection: $store.sort) {
                ForEach(SortOrder.allCases) { order in
                    Label(order.label, systemImage: order.icon).tag(order)
                }
            }
            .pickerStyle(.inline)
        } label: {
            Image(systemName: "arrow.up.arrow.down")
        }
        .menuStyle(.button)
        .buttonStyle(GhostIconButtonStyle())
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Sort by \(store.sort.label.lowercased())")
    }
}

/// Single-line row: title in secondary grey (primary when selected) with the date small and
/// right-aligned; a soft rounded highlight marks the selection. No dividers.
struct NoteRow: View {
    let note: Note
    let selected: Bool
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 6) {
            Text(note.displayTitle)
                .font(.listTitle)
                .foregroundStyle(selected ? Tokens.text : Tokens.textSecondary)
                .lineLimit(1)
            Spacer(minLength: 8)
            if note.pinned {
                Image(systemName: "pin.fill")
                    .font(.system(size: 8))
                    .foregroundStyle(Tokens.textTertiary)
                    .rotationEffect(.degrees(35))
                    .help("Pinned")
            }
            Text(note.modified.listStamp)
                .font(.listMeta)
                .foregroundStyle(Tokens.textTertiary)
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

// MARK: - Editor

struct EditorView: View {
    let id: UUID
    @Environment(NoteStore.self) private var store
    @FocusState private var focus: Field?
    @State private var copied = false

    enum Field { case title, body }

    var body: some View {
        if let note = store.note(id) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center, spacing: Layout.iconSpacing) {
                    // heading/large: 24 / 32
                    TextField("", text: binding(\.title))
                        .textFieldStyle(.plain)
                        .font(.headingLarge)
                        .tracking(-0.72)
                        .foregroundStyle(Tokens.text)
                        .focused($focus, equals: .title)
                        .onSubmit { focus = .body }
                        .frame(height: 32)
                        .overlay(alignment: .leading) {
                            if note.title.isEmpty {
                                Text("Untitled")
                                    .font(.headingLarge)
                                    .tracking(-0.72)
                                    .foregroundStyle(Tokens.textTertiary)
                                    .allowsHitTesting(false)
                            }
                        }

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
                        store.pendingDeleteID = id
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(GhostIconButtonStyle())
                    .help("Delete note (⌥⌘⌫)")
                }

                Text(note.modified.formatted(date: .long, time: .shortened))
                    .font(.listTitle)
                    .foregroundStyle(Tokens.textTertiary)
                    .padding(.top, 4)

                Tokens.separator
                    .frame(height: 1)
                    .padding(.top, 20)

                // body/large/regular: 13 / 22
                TextEditor(text: binding(\.body))
                    .font(.bodyRegular)
                    .lineSpacing(Tokens.bodyLineSpacing)
                    .foregroundStyle(Tokens.text)
                    .scrollContentBackground(.hidden)
                    .scrollIndicators(.never)
                    .focused($focus, equals: .body)
                    .padding(.horizontal, -5) // cancel NSTextView's line-fragment padding so text aligns with the title
                    .overlay(alignment: .topLeading) {
                        if note.body.isEmpty {
                            Text("Start writing...")
                                .font(.bodyRegular)
                                .foregroundStyle(Tokens.textTertiary)
                                .allowsHitTesting(false)
                        }
                    }
                    .padding(.top, 20)
            }
            .frame(maxWidth: Layout.editorMaxWidth, maxHeight: .infinity, alignment: .topLeading)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .padding(.horizontal, Layout.cardPadding)
            .padding(.top, 28)
            .padding(.bottom, 12)
            .onAppear {
                if note.title.isEmpty && note.body.isEmpty { focus = .title }
            }
        }
    }

    private func binding(_ key: WritableKeyPath<Note, String>) -> Binding<String> {
        Binding(
            get: { store.note(id)?[keyPath: key] ?? "" },
            set: { value in store.edit(id) { $0[keyPath: key] = value } }
        )
    }
}

// MARK: - Menu bar quick capture

struct QuickCaptureView: View {
    @Environment(NoteStore.self) private var store
    @Environment(\.openWindow) private var openWindow
    @State private var text = ""
    @State private var savedFlash = false
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Quick Note")
                    .font(.headingSmall)
                    .foregroundStyle(Tokens.text)
                Spacer()
                Text(savedFlash ? "Saved" : "")
                    .font(.bodyRegular)
                    .foregroundStyle(Tokens.textSecondary)
            }
            .frame(height: 22)

            TextEditor(text: $text)
                .font(.bodyRegular)
                .lineSpacing(Tokens.bodyLineSpacing)
                .foregroundStyle(Tokens.text)
                .scrollContentBackground(.hidden)
                .focused($focused)
                .padding(.horizontal, 7)
                .padding(.vertical, 8)
                .frame(height: 120)
                .background(RoundedRectangle(cornerRadius: Tokens.radiusL, style: .continuous).fill(Tokens.bg))
                .overlay(
                    RoundedRectangle(cornerRadius: Tokens.radiusL, style: .continuous)
                        .strokeBorder(Tokens.border, lineWidth: 1)
                )
                .overlay(alignment: .topLeading) {
                    if text.isEmpty {
                        Text("Start writing...")
                            .font(.bodyRegular)
                            .foregroundStyle(Tokens.textSecondary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .allowsHitTesting(false)
                    }
                }

            HStack(spacing: 8) {
                Button("Open Notes") { showMainWindow(select: nil) }
                    .buttonStyle(OutlineButtonStyle(shape: .capsule))
                Spacer()
                Button("Save  ⌘↩") { save() }
                    .buttonStyle(OutlineButtonStyle(shape: .capsule))
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            let recent = store.recent(3)
            if !recent.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(recent) { note in
                        Button { showMainWindow(select: note.id) } label: {
                            HStack {
                                Text(note.displayTitle)
                                    .font(.bodyStrong)
                                    .foregroundStyle(Tokens.text)
                                    .lineLimit(1)
                                Spacer()
                                Text(note.modified.listStamp)
                                    .font(.bodyRegular)
                                    .foregroundStyle(Tokens.textSecondary)
                            }
                            .frame(height: 22)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.top, 10)
                .hairline(.top)
            }
        }
        .padding(16)
        .frame(width: 320)
        .background(Tokens.bg)
        .tint(Tokens.text)
        .onAppear { focused = true }
    }

    private func save() {
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { return }
        store.createNote(body: body, select: false)
        text = ""
        withAnimation { savedFlash = true }
        Task {
            try? await Task.sleep(for: .seconds(1.6))
            withAnimation { savedFlash = false }
        }
    }

    private func showMainWindow(select id: UUID?) {
        if let id { store.reveal(id) }
        openWindow(id: "main")
        NSApp.activate()
    }
}
