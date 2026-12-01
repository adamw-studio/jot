import SwiftUI

// MARK: - Main window

struct ContentView: View {
    @Environment(NoteStore.self) private var store

    var body: some View {
        ZStack {
            AuroraBackground().ignoresSafeArea()

            VStack(spacing: 0) {
                // Clear strip at the top: the "sky" of the reference, and room for the traffic lights.
                Color.clear
                    .frame(height: 46)
                    .contentShape(Rectangle())
                    .gesture(WindowDragGesture())

                HeaderBand()

                HStack(spacing: 0) {
                    SidebarView()
                        .frame(width: 310)
                    Theme.hairline.frame(width: 1)
                    Group {
                        if let id = store.selectedID, store.note(id) != nil {
                            EditorView(id: id).id(id)
                        } else {
                            EmptyStateView()
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .background(Color.white.opacity(0.035))
            }
            .ignoresSafeArea()
        }
        .tint(.white)
        .preferredColorScheme(.dark)
        .frame(minWidth: 780, minHeight: 540)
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

struct HeaderBand: View {
    @Environment(NoteStore.self) private var store

    var body: some View {
        VStack(spacing: 3) {
            Text("Quick Notes")
                .font(.system(size: 21, weight: .semibold))
                .foregroundStyle(Theme.ink)
            Text(subtitle)
                .font(.system(size: 15))
                .foregroundStyle(Theme.inkSecondary)
                .contentTransition(.numericText())
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 15)
        .background(Color.white.opacity(0.07))
        .hairline(.top)
        .hairline(.bottom)
        .contentShape(Rectangle())
        .gesture(WindowDragGesture())
    }

    private var subtitle: String {
        if store.isSearching {
            let n = store.visibleNotes.count
            return n == 1 ? "1 match" : "\(n) matches"
        }
        let n = store.notes.count
        return (n == 1 ? "1 note" : "\(n) notes") + " · sorted by \(store.sort.label.lowercased())"
    }
}

// MARK: - Sidebar

struct SidebarView: View {
    @Environment(NoteStore.self) private var store
    @FocusState private var searchFocused: Bool

    var body: some View {
        @Bindable var store = store
        let notes = store.visibleNotes

        VStack(spacing: 12) {
            HStack(spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(Theme.inkSecondary)
                    TextField("Search", text: $store.query)
                        .textFieldStyle(.plain)
                        .font(.system(size: 14))
                        .focused($searchFocused)
                        .onExitCommand {
                            store.query = ""
                            searchFocused = false
                        }
                    if !store.query.isEmpty {
                        Button {
                            store.query = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(Theme.inkSecondary)
                    }
                }
                .padding(.horizontal, 13)
                .frame(height: 36)
                .glass(Capsule(), fill: searchFocused ? 0.2 : 0.12)
                .animation(.easeOut(duration: 0.15), value: searchFocused)

                SortMenu()

                Button {
                    withAnimation(.snappy) { _ = store.createNote() }
                } label: {
                    Image(systemName: "plus")
                }
                .buttonStyle(GlassButtonStyle(shape: .circle, size: 36))
                .help("New Note (⌘N)")
            }
            .padding(.horizontal, 14)
            .padding(.top, 14)

            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(notes) { note in
                        NoteRow(note: note, selected: note.id == store.selectedID)
                            .onTapGesture { store.selectedID = note.id }
                            .contextMenu {
                                Button(note.pinned ? "Unpin" : "Pin") { withAnimation(.snappy) { store.togglePin(note.id) } }
                                Button("Duplicate") { withAnimation(.snappy) { store.duplicate(note.id) } }
                                Button("Copy Text") { store.copyToPasteboard(note.id) }
                                Divider()
                                Button("Delete…", role: .destructive) { store.pendingDeleteID = note.id }
                            }
                    }
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 14)
                .animation(.snappy, value: notes.map(\.id))
            }
            .scrollIndicators(.never)
            .overlay {
                if notes.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: store.isSearching ? "text.magnifyingglass" : "square.and.pencil")
                            .font(.system(size: 26, weight: .light))
                        Text(store.isSearching ? "No notes match “\(store.query)”" : "No notes yet")
                            .font(.system(size: 14))
                            .multilineTextAlignment(.center)
                    }
                    .foregroundStyle(Theme.inkSecondary)
                    .padding(24)
                }
            }
        }
        .onChange(of: store.searchRequest) { searchFocused = true }
    }
}

struct SortMenu: View {
    @Environment(NoteStore.self) private var store
    @State private var hovering = false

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
                .font(.system(size: 13, weight: .medium))
        }
        .menuStyle(.button)
        .buttonStyle(GlassButtonStyle(shape: .circle, size: 36))
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Sort notes")
    }
}

struct NoteRow: View {
    let note: Note
    let selected: Bool
    @State private var hovering = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            NoteAvatar(note: note, size: 34)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(note.displayTitle)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if note.pinned {
                        Image(systemName: "pin.fill")
                            .font(.system(size: 10))
                            .foregroundStyle(Theme.inkSecondary)
                            .rotationEffect(.degrees(35))
                    }
                }
                Text(note.preview)
                    .font(.system(size: 13))
                    .foregroundStyle(Theme.inkSecondary)
                    .lineLimit(2)
                Text(note.modified.listStamp)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.inkTertiary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
        .background {
            if selected {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(.clear)
                    .glass(RoundedRectangle(cornerRadius: 16, style: .continuous), fill: 0.16)
            } else if hovering {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.white.opacity(0.07))
            }
        }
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
            VStack(spacing: 0) {
                VStack(spacing: 6) {
                    Text(note.modified, format: .dateTime.hour().minute())
                        .font(.system(size: 32, weight: .light))
                        .monospacedDigit()
                        .foregroundStyle(Theme.ink)
                        .contentTransition(.numericText())
                    Text("Edited " + note.modified.formatted(.dateTime.weekday(.wide).month(.wide).day()))
                        .font(.system(size: 13))
                        .foregroundStyle(Theme.inkSecondary)

                    HStack(spacing: 14) {
                        Button {
                            withAnimation(.snappy) { store.togglePin(id) }
                        } label: {
                            Image(systemName: note.pinned ? "pin.fill" : "pin")
                        }
                        .buttonStyle(GlassButtonStyle(shape: .circle))
                        .help(note.pinned ? "Unpin (⇧⌘P)" : "Pin (⇧⌘P)")

                        Button {
                            store.copyToPasteboard(id)
                            copied = true
                            Task {
                                try? await Task.sleep(for: .seconds(1.4))
                                copied = false
                            }
                        } label: {
                            Image(systemName: copied ? "checkmark" : "doc.on.doc")
                                .contentTransition(.symbolEffect(.replace))
                        }
                        .buttonStyle(GlassButtonStyle(shape: .circle))
                        .help("Copy note text")

                        Button("Delete Note") { store.pendingDeleteID = id }
                            .buttonStyle(GlassButtonStyle(shape: .capsule))
                    }
                    .padding(.top, 14)
                }
                .padding(.vertical, 22)
                .frame(maxWidth: .infinity)
                .hairline(.bottom)

                VStack(alignment: .leading, spacing: 8) {
                    TextField("Title", text: binding(\.title))
                        .textFieldStyle(.plain)
                        .font(.system(size: 26, weight: .semibold))
                        .foregroundStyle(Theme.ink)
                        .focused($focus, equals: .title)
                        .onSubmit { focus = .body }

                    TextEditor(text: binding(\.body))
                        .font(.system(size: 17))
                        .lineSpacing(6)
                        .foregroundStyle(Theme.ink)
                        .scrollContentBackground(.hidden)
                        .scrollIndicators(.never)
                        .focused($focus, equals: .body)
                        .padding(.horizontal, -5) // align NSTextView inset with the title
                        .overlay(alignment: .topLeading) {
                            if note.body.isEmpty {
                                Text("Start writing…")
                                    .font(.system(size: 17))
                                    .foregroundStyle(Theme.inkTertiary)
                                    .allowsHitTesting(false)
                            }
                        }
                }
                .frame(maxWidth: 720, maxHeight: .infinity, alignment: .top)
                .padding(.horizontal, 44)
                .padding(.top, 24)

                HStack {
                    Text(note.wordCount == 1 ? "1 word" : "\(note.wordCount) words")
                    Spacer()
                    Text("Created " + note.created.formatted(date: .abbreviated, time: .shortened))
                }
                .font(.system(size: 12))
                .foregroundStyle(Theme.inkTertiary)
                .padding(.horizontal, 24)
                .padding(.vertical, 11)
                .hairline(.top)
            }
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

struct EmptyStateView: View {
    @Environment(NoteStore.self) private var store

    var body: some View {
        VStack(spacing: 22) {
            OrbMark(lineWidth: 2)
                .frame(width: 150, height: 150)
            VStack(spacing: 4) {
                Text("Nothing selected")
                    .font(.system(size: 19, weight: .semibold))
                Text("Pick a note, or start a fresh one.")
                    .font(.system(size: 14))
                    .foregroundStyle(Theme.inkSecondary)
            }
            Button("New Note") { withAnimation(.snappy) { _ = store.createNote() } }
                .buttonStyle(GlassButtonStyle(shape: .capsule))
        }
        .foregroundStyle(Theme.ink)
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
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 11) {
                OrbMark(lineWidth: 1.2)
                    .frame(width: 30, height: 30)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Quick Note")
                        .font(.system(size: 15, weight: .semibold))
                    Text(savedFlash ? "Saved to your notes" : "Capture a thought")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.inkSecondary)
                        .contentTransition(.opacity)
                }
            }

            TextEditor(text: $text)
                .font(.system(size: 15))
                .scrollContentBackground(.hidden)
                .focused($focused)
                .padding(10)
                .frame(height: 120)
                .glass(RoundedRectangle(cornerRadius: 16, style: .continuous), fill: 0.1)
                .overlay(alignment: .topLeading) {
                    if text.isEmpty {
                        Text("Jot something down…")
                            .font(.system(size: 15))
                            .foregroundStyle(Theme.inkTertiary)
                            .padding(.horizontal, 15)
                            .padding(.vertical, 10)
                            .allowsHitTesting(false)
                    }
                }

            HStack(spacing: 10) {
                Button("Open Notes") { showMainWindow(select: nil) }
                    .buttonStyle(GlassButtonStyle(shape: .capsule, size: 34))
                Spacer()
                Button("Save  ⌘↩") { save() }
                    .buttonStyle(GlassButtonStyle(shape: .capsule, size: 34))
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            let recent = store.recent(3)
            if !recent.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Recent")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(Theme.inkTertiary)
                        .textCase(.uppercase)
                        .padding(.top, 4)
                    ForEach(recent) { note in
                        Button { showMainWindow(select: note.id) } label: {
                            HStack(spacing: 10) {
                                NoteAvatar(note: note, size: 24)
                                Text(note.displayTitle).lineLimit(1)
                                Spacer()
                                Text(note.modified.listStamp)
                                    .font(.system(size: 11))
                                    .foregroundStyle(Theme.inkTertiary)
                            }
                            .font(.system(size: 13))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .padding(.vertical, 3)
                    }
                }
                .hairline(.top)
            }
        }
        .foregroundStyle(Theme.ink)
        .padding(18)
        .frame(width: 340)
        .background(AuroraBackground())
        .preferredColorScheme(.dark)
        .tint(.white)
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
        if let id {
            store.query = ""
            store.selectedID = id
        }
        openWindow(id: "main")
        NSApp.activate()
    }
}
