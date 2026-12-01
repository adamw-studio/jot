import AppKit
import Foundation
import Observation

struct Note: Identifiable, Codable, Hashable {
    var id = UUID()
    var title: String
    var body: String
    var created = Date()
    var modified = Date()
    var pinned = false
    /// The group this note belongs to, if any. Absent in notes saved before groups existed.
    var groupID: UUID?

    var displayTitle: String {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.isEmpty { return t }
        return firstLines(1).first ?? "Untitled"
    }

    var preview: String {
        let lines = firstLines(8)
        let rest = title.trimmingCharacters(in: .whitespaces).isEmpty ? Array(lines.dropFirst()) : lines
        return rest.joined(separator: " ")
    }

    var wordCount: Int {
        (title + " " + body).split { $0.isWhitespace || $0.isNewline }.count
    }

    func matches(_ query: String) -> Bool {
        let haystack = title + "\n" + body
        return query.split(separator: " ").allSatisfy { haystack.localizedStandardContains($0) }
    }

    private func firstLines(_ n: Int) -> [String] {
        let lines: [String] = body.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        return Array(lines.prefix(n))
    }
}

/// A named set of notes, shown as a tile in the sidebar's group grid.
struct NoteGroup: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String
    /// Index into `GroupPalette.colors`.
    var color: Int
    var created = Date()

    var initial: String {
        name.trimmingCharacters(in: .whitespaces).first.map { String($0).uppercased() } ?? "•"
    }
}

enum SortOrder: String, CaseIterable, Identifiable {
    case modified, created, title
    var id: String { rawValue }
    var label: String {
        switch self {
        case .modified: "Date Edited"
        case .created: "Date Created"
        case .title: "Title"
        }
    }
    var icon: String {
        switch self {
        case .modified: "pencil.line"
        case .created: "calendar"
        case .title: "textformat"
        }
    }
}

@MainActor
@Observable
final class NoteStore {
    var notes: [Note] = []
    var groups: [NoteGroup] = []
    /// The note shown in the editor. Setting it from anywhere other than `click` resets the
    /// multi-selection to just this note.
    var selectedID: UUID? {
        didSet {
            if let id = selectedID {
                if !selection.contains(id) { selection = [id] }
            } else {
                selection = []
            }
        }
    }
    /// Notes highlighted in the sidebar (⇧-click for a range, ⌘-click to toggle).
    var selection: Set<UUID> = []
    /// When set, the list shows only this group's notes.
    var activeGroupID: UUID?
    /// Notes waiting to be put into a new group (drives the "name your group" prompt).
    var pendingGroupNoteIDs: [UUID]?
    /// Group waiting for a new name (drives the rename prompt).
    var pendingRenameGroupID: UUID?
    /// Set when a note is created from the main window: its editor puts the cursor in the title.
    var focusTitleRequest: UUID?
    var query = ""
    var pendingDeleteID: UUID?
    /// Bumped by ⌘F so the sidebar can focus its search field.
    var searchRequest = 0
    var sort: SortOrder = .modified {
        didSet { UserDefaults.standard.set(sort.rawValue, forKey: "sortOrder") }
    }

    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private let fileURL: URL
    @ObservationIgnored private let groupsURL: URL
    @ObservationIgnored private var selectionAnchor: UUID?

    init() {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("QuickNote", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        fileURL = dir.appendingPathComponent("notes.json")
        groupsURL = dir.appendingPathComponent("groups.json")

        if let raw = UserDefaults.standard.string(forKey: "sortOrder"), let s = SortOrder(rawValue: raw) {
            sort = s
        }
        load()
        selectedID = visibleNotes.first?.id

        NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.save() }
        }
    }

    // MARK: Queries

    var visibleNotes: [Note] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let inGroup = activeGroupID.map { id in notes.filter { $0.groupID == id } } ?? notes
        let filtered = q.isEmpty ? inGroup : inGroup.filter { $0.matches(q) }
        return filtered.sorted { a, b in
            if a.pinned != b.pinned { return a.pinned }
            switch sort {
            case .modified: return a.modified > b.modified
            case .created: return a.created > b.created
            case .title:
                return a.displayTitle.localizedStandardCompare(b.displayTitle) == .orderedAscending
            }
        }
    }

    var isSearching: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }

    func note(_ id: UUID?) -> Note? {
        guard let id else { return nil }
        return notes.first { $0.id == id }
    }

    func group(_ id: UUID?) -> NoteGroup? {
        guard let id else { return nil }
        return groups.first { $0.id == id }
    }

    func noteCount(in groupID: UUID) -> Int {
        notes.reduce(0) { $0 + ($1.groupID == groupID ? 1 : 0) }
    }

    /// The multi-selection in list order (empty unless more than one note is selected).
    var multiSelection: [UUID] {
        guard selection.count > 1 else { return [] }
        return visibleNotes.map(\.id).filter { selection.contains($0) }
    }

    /// The notes a context-menu action on `id` applies to: the whole selection when the
    /// right-clicked note is part of it, otherwise just that note.
    func targets(for id: UUID) -> [UUID] {
        selection.contains(id) && selection.count > 1 ? multiSelection : [id]
    }

    func recent(_ n: Int) -> [Note] {
        Array(notes.sorted { $0.modified > $1.modified }.prefix(n))
    }

    // MARK: Selection

    /// A click on a note row. ⇧ extends from the last clicked note to this one (a range, as in
    /// Finder); ⌘ adds or removes just this note; a plain click selects only this note.
    func click(_ id: UUID, extend: Bool, toggle: Bool) {
        let order = visibleNotes.map(\.id)
        if extend, let anchor = selectionAnchor ?? selectedID,
           let a = order.firstIndex(of: anchor), let b = order.firstIndex(of: id) {
            selection = Set(order[min(a, b)...max(a, b)])
            selectedID = id
        } else if toggle {
            if selection.contains(id), selection.count > 1 {
                selection.remove(id)
                if selectedID == id { selectedID = order.first { selection.contains($0) } }
            } else {
                selection.insert(id)
                selectedID = id
            }
            selectionAnchor = id
        } else {
            selection = [id]
            selectedID = id
            selectionAnchor = id
        }
    }

    /// Show a note in the main window, clearing any search or group filter that would hide it.
    func reveal(_ id: UUID) {
        query = ""
        if let n = note(id), activeGroupID != nil, n.groupID != activeGroupID { activeGroupID = nil }
        selectedID = id
    }

    // MARK: Groups

    /// Click on a group tile: show only its notes, or show all notes again if it's already active.
    func toggleGroup(_ id: UUID) {
        activeGroupID = activeGroupID == id ? nil : id
        if let current = selectedID, visibleNotes.contains(where: { $0.id == current }) {
            selection = [current]
        } else {
            selectedID = visibleNotes.first?.id
        }
    }

    func createGroup(named name: String, with noteIDs: [UUID]) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let group = NoteGroup(name: trimmed.isEmpty ? "Untitled Group" : trimmed, color: groups.count % GroupPalette.colors.count)
        groups.append(group)
        move(noteIDs, to: group.id)
        if let id = selectedID { selection = [id] }
    }

    func move(_ noteIDs: [UUID], to groupID: UUID?) {
        for id in noteIDs { edit(id) { $0.groupID = groupID } }
        scheduleSave()
    }

    func renameGroup(_ id: UUID, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let i = groups.firstIndex(where: { $0.id == id }) else { return }
        groups[i].name = trimmed
        scheduleSave()
    }

    /// Removes the group; its notes stay, just ungrouped.
    func deleteGroup(_ id: UUID) {
        for note in notes where note.groupID == id { edit(note.id) { $0.groupID = nil } }
        groups.removeAll { $0.id == id }
        if activeGroupID == id { activeGroupID = nil }
        scheduleSave()
    }

    // MARK: Mutations

    @discardableResult
    func createNote(title: String = "", body: String = "", select: Bool = true) -> UUID {
        var note = Note(title: title, body: body)
        if select { note.groupID = activeGroupID } // a note made inside a group joins it
        notes.append(note)
        if select {
            query = ""
            selectedID = note.id
            focusTitleRequest = note.id
        }
        scheduleSave()
        return note.id
    }

    func edit(_ id: UUID, _ change: (inout Note) -> Void) {
        guard let i = notes.firstIndex(where: { $0.id == id }) else { return }
        var note = notes[i]
        let before = note
        change(&note)
        guard note != before else { return }
        if note.title != before.title || note.body != before.body { note.modified = .now }
        notes[i] = note
        scheduleSave()
    }

    func togglePin(_ id: UUID) { edit(id) { $0.pinned.toggle() } }

    func duplicate(_ id: UUID) {
        guard let src = note(id) else { return }
        createNote(title: src.title.isEmpty ? "" : src.title + " copy", body: src.body)
    }

    func delete(_ id: UUID) {
        let visible = visibleNotes
        if selectedID == id, let i = visible.firstIndex(where: { $0.id == id }) {
            let next = visible.indices.contains(i + 1) ? visible[i + 1] : (i > 0 ? visible[i - 1] : nil)
            selectedID = next?.id
        }
        notes.removeAll { $0.id == id }
        selection.remove(id)
        scheduleSave()
    }

    func copyToPasteboard(_ id: UUID) {
        guard let n = note(id) else { return }
        let text = [n.title, n.body].filter { !$0.isEmpty }.joined(separator: "\n\n")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    // MARK: Persistence

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else {
            notes = Note.samples
            save()
            return
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        notes = (try? decoder.decode([Note].self, from: data)) ?? []
        if let groupData = try? Data(contentsOf: groupsURL) {
            groups = (try? decoder.decode([NoteGroup].self, from: groupData)) ?? []
        }
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
            self?.save()
        }
    }

    func save() {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(notes) {
            try? data.write(to: fileURL, options: .atomic)
        }
        if let data = try? encoder.encode(groups) {
            try? data.write(to: groupsURL, options: .atomic)
        }
    }
}

extension Note {
    static var samples: [Note] {
        let now = Date()
        return [
            Note(
                title: "Welcome to Quick Note",
                body: """
                A calm place for quick thoughts.

                ⌘N  new note
                ⌘F  search everything
                ⇧⌘P  pin the current note
                ⌥⌘⌫  delete the current note

                Use the menu bar icon to capture a note from anywhere without opening this window.
                """,
                created: now, modified: now, pinned: true
            ),
        ]
    }
}

extension Date {
    var listStamp: String {
        let cal = Calendar.current
        if cal.isDateInToday(self) { return formatted(date: .omitted, time: .shortened) }
        if cal.isDateInYesterday(self) { return "Yesterday" }
        if let d = cal.dateComponents([.day], from: self, to: .now).day, d < 7 {
            return formatted(.dateTime.weekday(.wide))
        }
        return formatted(.dateTime.month(.abbreviated).day().year())
    }
}
