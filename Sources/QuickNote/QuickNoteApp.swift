import SwiftUI

@main
enum Entry {
    @MainActor
    static func main() {
        let args = CommandLine.arguments
        // `QuickNote --render-layer in.svg out.png` renders an SVG edge to edge (Icon Composer layers).
        if let i = args.firstIndex(of: "--render-layer"), args.indices.contains(i + 2) {
            IconRenderer.renderLayer(svg: args[i + 1], to: args[i + 2])
            return
        }
        // `QuickNote --snapshot-capture out.png [--dark]` renders the quick-capture view.
        if let i = args.firstIndex(of: "--snapshot-capture"), args.indices.contains(i + 1) {
            Snapshot.renderCapture(to: args[i + 1], mode: args.contains("--dark") ? .dark : .light)
            return
        }
        // `QuickNote --snapshot-mini out.png [--dark] [--text "…"]` renders the Mini Jot card (⌥J).
        if let i = args.firstIndex(of: "--snapshot-mini"), args.indices.contains(i + 1) {
            let text = args.firstIndex(of: "--text").flatMap { args.indices.contains($0 + 1) ? args[$0 + 1] : nil } ?? ""
            Snapshot.renderMiniJot(to: args[i + 1], mode: args.contains("--dark") ? .dark : .light, text: text)
            return
        }
        // `QuickNote --snapshot-tab out.png [--left] [--dark]` renders Mini Jot's edge tab, out and tucked away.
        if let i = args.firstIndex(of: "--snapshot-tab"), args.indices.contains(i + 1) {
            Snapshot.renderTab(to: args[i + 1], side: args.contains("--left") ? .left : .right, dark: args.contains("--dark"))
            return
        }
        // `QuickNote --snapshot out.png [--dark] [--delete-first] [--trash]` renders the main window
        // offscreen (for checking the UI); --delete-first deletes the top note, --trash opens Recently Deleted,
        // --shortcut-modal opens the quick capture shortcut recorder.
        if let i = args.firstIndex(of: "--snapshot"), args.indices.contains(i + 1) {
            let mode = args.contains("--dark") ? AppearanceMode.dark : .light
            Snapshot.render(to: args[i + 1], mode: mode, fullScreen: args.contains("--fullscreen"), focusSearch: args.contains("--focus-search"),
                            deleteFirst: args.contains("--delete-first"), showTrash: args.contains("--trash"),
                            shortcutModal: args.contains("--shortcut-modal"))
            return
        }
        // `QuickNote --markdown-roundtrip < note.md` loads Markdown into the editor's text, styles
        // it and saves it again, printing the result (it should match the input).
        if args.contains("--markdown-roundtrip") {
            _ = NSApplication.shared
            let input = String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self)
            let storage = NSTextStorage(attributedString: RichMarkdown.parse(input))
            RichStyle.render(storage)
            print(RichMarkdown.serialize(storage), terminator: "")
            return
        }
        // `QuickNote --table-check out.png [--dark]` tests tables offscreen (see TableSelfTest).
        if let i = args.firstIndex(of: "--table-check"), args.indices.contains(i + 1) {
            TableSelfTest.run(snapshot: args[i + 1], mode: args.contains("--dark") ? .dark : .light)
            return
        }
        if args.contains("--bench-switch") { SwitchBench.run(); return }
        QuickNoteApp.main()
    }
}

struct QuickNoteApp: App {
    @State private var store: NoteStore

    init() {
        let store = NoteStore()
        _store = State(initialValue: store)
        TextSelectionStyle.install()
        FieldEditingDismissal.install()
        // ⌥J opens the Mini Jot card from anywhere, with or without a window open.
        CapturePanel.shared.store = store
        GlobalHotKey.action = { CapturePanel.shared.toggle() }
        let enabled = UserDefaults.standard.object(forKey: GlobalHotKey.storageKey) as? Bool ?? true
        GlobalHotKey.setEnabled(enabled)
        // The Mini Jot bubble on the screen edge (can be turned off in Settings).
        MiniJotBubble.shared.setVisible(UserDefaults.standard.object(forKey: MiniJotBubble.visibleKey) as? Bool ?? true)
    }

    var body: some Scene {
        Window("Jot", id: "main") {
            MainWindowRoot()
                .environment(store)
        }
        .windowStyle(.hiddenTitleBar)
        .windowBackgroundDragBehavior(.enabled)
        .defaultSize(width: 1024, height: 690)
        .commands { NoteCommands(store: store) }

        MenuBarExtra {
            QuickCaptureView()
                .environment(store)
        } label: {
            Image(nsImage: MenuBarIcon.image)
        }
        .menuBarExtraStyle(.window)

    }
}

struct NoteCommands: Commands {
    let store: NoteStore
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Note") {
                openWindow(id: "main")
                withAnimation(.snappy) { _ = store.createNote() }
            }
            .keyboardShortcut("n")
        }

        CommandGroup(replacing: .textEditing) {
            Button("Search Notes") {
                openWindow(id: "main")
                store.searchRequest &+= 1
            }
            .keyboardShortcut("f")
        }

        CommandMenu("Note") {
            Button(store.note(store.selectedID)?.pinned == true ? "Unpin" : "Pin") {
                if let id = store.selectedID { withAnimation(.snappy) { store.togglePin(id) } }
            }
            .keyboardShortcut("p", modifiers: [.command, .shift])
            .disabled(store.selectedID == nil || store.showingTrash)

            Button("Duplicate") {
                if let id = store.selectedID { withAnimation(.snappy) { store.duplicate(id) } }
            }
            .keyboardShortcut("d")
            .disabled(store.selectedID == nil || store.showingTrash)

            Button("Copy Note Text") {
                if let id = store.selectedID { store.copyToPasteboard(id) }
            }
            .keyboardShortcut("c", modifiers: [.command, .shift])
            .disabled(store.selectedID == nil || store.showingTrash)

            Divider()

            let targets = store.deletionTargets
            Button(targets.count > 1 ? "Delete \(targets.count) Notes…" : "Delete Note…") { store.pendingDeleteIDs = targets }
                .keyboardShortcut(.delete, modifiers: [.command, .option])
                .disabled(targets.isEmpty)

            Divider()

            Picker("Sort By", selection: Binding(get: { store.sort }, set: { store.sort = $0 })) {
                ForEach(SortOrder.allCases) { Text($0.label).tag($0) }
            }
        }
    }
}
