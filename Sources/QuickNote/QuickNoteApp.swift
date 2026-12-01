import SwiftUI

@main
enum Entry {
    @MainActor
    static func main() {
        // `QuickNote --render-icon icon.svg out.png` renders the app icon (used by build.sh).
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--render-icon"), args.indices.contains(i + 2) {
            IconRenderer.render(svg: args[i + 1], to: args[i + 2])
            return
        }
        // `QuickNote --snapshot out.png` renders the main window offscreen (for checking the UI).
        if let i = args.firstIndex(of: "--snapshot"), args.indices.contains(i + 1) {
            let mode = args.contains("--dark") ? AppearanceMode.dark : .light
            Snapshot.render(to: args[i + 1], mode: mode, fullScreen: args.contains("--fullscreen"), focusSearch: args.contains("--focus-search"))
            return
        }
        QuickNoteApp.main()
    }
}

struct QuickNoteApp: App {
    @State private var store = NoteStore()

    init() {
        TextSelectionStyle.install()
        FieldEditingDismissal.install()
    }

    var body: some Scene {
        Window("Quick Notes", id: "main") {
            ContentView()
                .environment(store)
        }
        .windowStyle(.hiddenTitleBar)
        .windowBackgroundDragBehavior(.enabled)
        .defaultSize(width: 1024, height: 690)
        .commands { NoteCommands(store: store) }

        MenuBarExtra("Quick Note", systemImage: "circle.hexagongrid") {
            QuickCaptureView()
                .environment(store)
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
            .disabled(store.selectedID == nil)

            Button("Duplicate") {
                if let id = store.selectedID { withAnimation(.snappy) { store.duplicate(id) } }
            }
            .keyboardShortcut("d")
            .disabled(store.selectedID == nil)

            Button("Copy Note Text") {
                if let id = store.selectedID { store.copyToPasteboard(id) }
            }
            .keyboardShortcut("c", modifiers: [.command, .shift])
            .disabled(store.selectedID == nil)

            Divider()

            Button("Delete Note…") { store.pendingDeleteID = store.selectedID }
                .keyboardShortcut(.delete, modifiers: [.command, .option])
                .disabled(store.selectedID == nil)

            Divider()

            Picker("Sort By", selection: Binding(get: { store.sort }, set: { store.sort = $0 })) {
                ForEach(SortOrder.allCases) { Text($0.label).tag($0) }
            }
        }
    }
}
