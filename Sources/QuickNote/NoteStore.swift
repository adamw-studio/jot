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
    /// Position in the Manual sort, set when notes are dragged into order. Absent until then.
    var order: Double?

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

    /// The body's first non-empty lines as plain text (the body is saved as Markdown).
    private func firstLines(_ n: Int) -> [String] {
        let lines: [String] = body.split(whereSeparator: \.isNewline)
            .map { Self.plain(String($0)).trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        return Array(lines.prefix(n))
    }

    /// A Markdown line without its formatting symbols. A table row reads as its cells' text
    /// (the `|---|` line under the header, and rows of empty cells, read as nothing).
    static func plain(_ line: String) -> String {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("|") {
            let cells = trimmed
                .replacingOccurrences(of: #"\|"#, with: "\u{1}")   // escaped pipes stay text
                .split(separator: "|", omittingEmptySubsequences: false)
                .map { $0.replacingOccurrences(of: "<br>", with: " ").trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty && $0.range(of: #"^:?-+:?$"#, options: .regularExpression) == nil }
            return cells.map { plain($0).replacingOccurrences(of: "\u{1}", with: "|") }.joined(separator: " · ")
        }
        var s = line.replacingOccurrences(of: #"^(#{1,3} |[-*+] \[[ xX]\] |[-*+] |\d+[.)] |> ?)"#, with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: #"</?kbd[^>]*>"#, with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: #"(\*\*|__|~~|`)"#, with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: #"(?<![\w\\])[*_](?=\S)|(?<=\S)[*_](?!\w)"#, with: "", options: .regularExpression)
        return s.replacingOccurrences(of: #"\\(.)"#, with: "$1", options: .regularExpression)
    }
}

/// A note in Recently Deleted: kept for `keepDays` after it was deleted, then removed for good.
struct DeletedNote: Codable, Identifiable, Hashable {
    var note: Note
    var deleted: Date

    static let keepDays = 30
    var id: UUID { note.id }
    var expires: Date { Calendar.current.date(byAdding: .day, value: Self.keepDays, to: deleted) ?? deleted }
    /// Whole days until it's removed (0 on its last day).
    var daysLeft: Int { max(0, Calendar.current.dateComponents([.day], from: .now, to: expires).day ?? 0) }
    var daysLeftLabel: String { daysLeft == 1 ? "1 day" : "\(daysLeft) days" }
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
    case modified, created, title, manual
    var id: String { rawValue }
    var label: String {
        switch self {
        case .modified: "Date Edited"
        case .created: "Date Created"
        case .title: "Title"
        case .manual: "Manual"
        }
    }
    var icon: String {
        switch self {
        case .modified: "pencil.line"
        case .created: "calendar"
        case .title: "textformat"
        case .manual: "hand.draw"
        }
    }
}

@MainActor
@Observable
final class NoteStore {
    var notes: [Note] = []
    var groups: [NoteGroup] = []
    /// Recently Deleted, newest first.
    var trash: [DeletedNote] = []
    /// The sidebar and editor show Recently Deleted instead of the notes.
    var showingTrash = false
    /// The deleted note shown in the editor while `showingTrash`.
    var trashSelectedID: UUID?
    /// Deleted notes waiting for confirmation before they're removed for good.
    var pendingPermanentDeleteIDs: [UUID]?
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
    /// Drives the "record a new quick capture shortcut" prompt.
    var editingShortcut = false
    /// Set when a note is created from the main window: its editor puts the cursor in the title.
    var focusTitleRequest: UUID?
    var query = ""
    /// Notes waiting for delete confirmation (drives the confirmation dialog).
    var pendingDeleteIDs: [UUID]?
    /// A problem reading or writing the notes files, waiting to be shown to the user.
    var storageProblem: StorageProblem?
    /// Bumped by ⌘F so the sidebar can focus its search field.
    var searchRequest = 0
    var sort: SortOrder = .modified {
        didSet { UserDefaults.standard.set(sort.rawValue, forKey: "sortOrder") }
    }

    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private let fileURL: URL
    @ObservationIgnored private let groupsURL: URL
    @ObservationIgnored private let trashURL: URL
    @ObservationIgnored private var selectionAnchor: UUID?
    /// Set when a notes file exists but couldn't be read or set aside: saving would write over
    /// it, so nothing is saved until the next launch.
    @ObservationIgnored private var savingBlocked = false
    /// The last save failed; the user has been told, and isn't told again until a save works.
    @ObservationIgnored private var saveFailing = false

    init() {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("QuickNote", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        fileURL = dir.appendingPathComponent("notes.json")
        groupsURL = dir.appendingPathComponent("groups.json")
        trashURL = dir.appendingPathComponent("trash.json")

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
            return Self.precedes(a, b, by: sort)
        }
    }

    /// Whether `a` comes before `b` in `order` (pinning aside).
    private static func precedes(_ a: Note, _ b: Note, by order: SortOrder) -> Bool {
        switch order {
        case .modified: return a.modified > b.modified
        case .created: return a.created > b.created
        case .title:
            return a.displayTitle.localizedStandardCompare(b.displayTitle) == .orderedAscending
        case .manual:
            // Notes never placed by hand (new ones) go first, newest first, like Date Created.
            switch (a.order, b.order) {
            case let (x?, y?): return x < y
            case (nil, _?): return true
            case (_?, nil): return false
            case (nil, nil): return a.created > b.created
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
        showingTrash = false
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
            showingTrash = false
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

    /// Drag to reorder: puts `ids` just before `targetID` (or after the last visible note when
    /// nil), keeping their relative order, and switches the list to the Manual sort, starting
    /// from the order it was showing. Notes keep their pinned state, so pinned ones stay on top.
    /// Works within a group or a search too: only the dragged notes move.
    func reorder(_ ids: [UUID], before targetID: UUID?) {
        let moving = Set(ids)
        guard !moving.isEmpty, targetID.map({ !moving.contains($0) }) ?? true else { return }
        let current = sort
        var all = notes.sorted { a, b in
            if a.pinned != b.pinned { return a.pinned }
            return Self.precedes(a, b, by: current)
        }.map(\.id)
        let dragged = all.filter { moving.contains($0) }
        let anchorAfter = targetID == nil ? visibleNotes.last { !moving.contains($0.id) }?.id : nil
        all.removeAll { moving.contains($0) }
        var index = all.count
        if let targetID, let i = all.firstIndex(of: targetID) { index = i }
        else if let anchorAfter, let i = all.firstIndex(of: anchorAfter) { index = i + 1 }
        all.insert(contentsOf: dragged, at: index)
        for (position, id) in all.enumerated() {
            guard let i = notes.firstIndex(where: { $0.id == id }) else { continue }
            notes[i].order = Double(position)   // not via edit(): reordering isn't editing
        }
        sort = .manual
        scheduleSave()
    }

    func duplicate(_ id: UUID) {
        guard let src = note(id) else { return }
        createNote(title: src.title.isEmpty ? "" : src.title + " copy", body: src.body)
    }

    /// What "delete" acts on: the multi-selection if there is one, otherwise the open note.
    /// Nothing while Recently Deleted is showing (deleting there is permanent, and separate).
    var deletionTargets: [UUID] {
        guard !showingTrash else { return [] }
        let multiple = multiSelection
        return multiple.isEmpty ? (selectedID.map { [$0] } ?? []) : multiple
    }

    /// Deletes notes and registers the undo (⌘Z puts them back where they were, groups intact).
    func delete(_ ids: [UUID], undoManager: UndoManager?) {
        let idSet = Set(ids)
        let removed = notes.enumerated()
            .filter { idSet.contains($0.element.id) }
            .map { (index: $0.offset, note: $0.element) }
        guard !removed.isEmpty else { return }

        // Select the next remaining note below the deleted ones, else the one above.
        let visible = visibleNotes.map(\.id)
        if let current = selectedID, idSet.contains(current) {
            let positions = visible.indices.filter { idSet.contains(visible[$0]) }
            let after = positions.max().flatMap { visible[($0 + 1)...].first { !idSet.contains($0) } }
            let before = positions.min().flatMap { visible[..<$0].last { !idSet.contains($0) } }
            selectedID = after ?? before
        }
        notes.removeAll { idSet.contains($0.id) }
        trash.insert(contentsOf: removed.map { DeletedNote(note: $0.note, deleted: .now) }, at: 0)
        selection.subtract(idSet)
        scheduleSave()

        undoManager?.registerUndo(withTarget: self) { store in
            MainActor.assumeIsolated { store.restore(removed, undoManager: undoManager) }
        }
        undoManager?.setActionName(removed.count == 1 ? "Delete Note" : "Delete \(removed.count) Notes")
    }

    private func restore(_ removed: [(index: Int, note: Note)], undoManager: UndoManager?) {
        let removedIDs = Set(removed.map(\.note.id))
        // Undo after the note was already restored or deleted for good does nothing.
        guard trash.contains(where: { removedIDs.contains($0.id) }) else { return }
        trash.removeAll { removedIDs.contains($0.id) }
        showingTrash = false
        for item in removed.sorted(by: { $0.index < $1.index }) {
            var note = item.note
            if let g = note.groupID, group(g) == nil { note.groupID = nil } // its group was deleted since
            notes.insert(note, at: min(item.index, notes.count))
        }
        let ids = removed.map(\.note.id)
        query = ""
        if let active = activeGroupID, !removed.contains(where: { $0.note.groupID == active }) { activeGroupID = nil }
        selection = Set(ids)
        selectedID = ids.first
        scheduleSave()

        undoManager?.registerUndo(withTarget: self) { store in
            MainActor.assumeIsolated { store.delete(ids, undoManager: undoManager) }
        }
        undoManager?.setActionName(ids.count == 1 ? "Delete Note" : "Delete \(ids.count) Notes")
    }

    /// ↑/↓ in the note list (⇧ extends the selection).
    func moveSelection(by delta: Int, extend: Bool) {
        let order = visibleNotes.map(\.id)
        guard !order.isEmpty else { return }
        let current = selectedID.flatMap { order.firstIndex(of: $0) } ?? (delta > 0 ? -1 : order.count)
        let next = min(max(current + delta, 0), order.count - 1)
        click(order[next], extend: extend, toggle: false)
    }

    func copyToPasteboard(_ id: UUID) {
        guard let n = note(id) else { return }
        let text = [n.title, n.body].filter { !$0.isEmpty }.joined(separator: "\n\n")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    // MARK: Recently Deleted

    /// Recently Deleted, newest first, narrowed by the search.
    var visibleTrash: [DeletedNote] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return q.isEmpty ? trash : trash.filter { $0.note.matches(q) }
    }

    func trashItem(_ id: UUID?) -> DeletedNote? {
        guard let id else { return nil }
        return trash.first { $0.id == id }
    }

    /// Opens or closes Recently Deleted in the sidebar and editor.
    func toggleTrash() {
        showingTrash.toggle()
        query = ""
        if showingTrash { trashSelectedID = visibleTrash.first?.id }
    }

    /// Puts deleted notes back among the notes (ungrouped if their group is gone).
    func restoreFromTrash(_ ids: [UUID]) {
        let idSet = Set(ids)
        let items = trash.filter { idSet.contains($0.id) }
        guard !items.isEmpty else { return }
        selectTrashNeighbour(of: idSet)
        trash.removeAll { idSet.contains($0.id) }
        for item in items {
            var note = item.note
            if let g = note.groupID, group(g) == nil { note.groupID = nil }
            notes.append(note)
        }
        scheduleSave()
    }

    /// Removes deleted notes for good. Can't be undone.
    func deletePermanently(_ ids: [UUID]) {
        let idSet = Set(ids)
        selectTrashNeighbour(of: idSet)
        trash.removeAll { idSet.contains($0.id) }
        scheduleSave()
    }

    /// ↑/↓ in Recently Deleted.
    func moveTrashSelection(by delta: Int) {
        let order = visibleTrash.map(\.id)
        guard !order.isEmpty else { return }
        let current = trashSelectedID.flatMap { order.firstIndex(of: $0) } ?? (delta > 0 ? -1 : order.count)
        trashSelectedID = order[min(max(current + delta, 0), order.count - 1)]
    }

    /// Before `ids` leave Recently Deleted: selects the next item below them, else the one above.
    private func selectTrashNeighbour(of ids: Set<UUID>) {
        guard let current = trashSelectedID, ids.contains(current) else { return }
        let order = visibleTrash.map(\.id)
        let positions = order.indices.filter { ids.contains(order[$0]) }
        let after = positions.max().flatMap { order[($0 + 1)...].first { !ids.contains($0) } }
        let before = positions.min().flatMap { order[..<$0].last { !ids.contains($0) } }
        trashSelectedID = after ?? before
    }

    // MARK: Persistence

    /// Reads notes and groups. A file that won't read or decode is never written over: Jot keeps
    /// a copy of it beside the original, recovers what notes it can, and tells the user.
    private func load() {
        let fm = FileManager.default
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        var issues: [String] = []
        var keptCopy: URL?

        let firstLaunch = !fm.fileExists(atPath: fileURL.path)
        if firstLaunch {
            notes = Note.samples
        } else {
            notes = loadArray(from: fileURL, what: "notes", decoder: decoder, issues: &issues, keptCopy: &keptCopy)
        }
        if fm.fileExists(atPath: groupsURL.path) {
            groups = loadArray(from: groupsURL, what: "groups", decoder: decoder, issues: &issues, keptCopy: &keptCopy)
        }
        if fm.fileExists(atPath: trashURL.path) {
            trash = loadArray(from: trashURL, what: "recently deleted notes", decoder: decoder, issues: &issues, keptCopy: &keptCopy)
        }
        // Notes deleted more than 30 days ago go for good.
        let trashCount = trash.count
        trash.removeAll { $0.expires < .now }
        let expired = trash.count != trashCount
        let restored = restoreMissingGroups()
        if restored > 0 {
            issues.append(restored == 1
                ? "A group was missing, so its notes are now in “Recovered Group”."
                : "\(restored) groups were missing, so their notes are now in groups named “Recovered Group”.")
        }

        if issues.isEmpty {
            if !firstLaunch { backUp() }
        } else {
            if savingBlocked {
                issues.append("To avoid writing over it, Jot won't save changes until you quit and reopen it.")
            }
            storageProblem = StorageProblem(
                title: "Some notes couldn't be opened",
                message: issues.joined(separator: " "),
                file: keptCopy ?? (savingBlocked ? fileURL : nil)
            )
        }
        // Write the welcome note, or the notes recovered from a damaged file.
        if firstLaunch || !issues.isEmpty || expired { save() }
    }

    private func loadArray<T: Decodable>(from url: URL, what: String, decoder: JSONDecoder,
                                         issues: inout [String], keptCopy: inout URL?) -> [T] {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            NSLog("Jot: couldn't read \(url.path): \(error)")
            savingBlocked = true
            issues.append("Jot couldn't read its \(what) file (\(error.localizedDescription)).")
            return []
        }
        do {
            return try decoder.decode([T].self, from: data)
        } catch {
            NSLog("Jot: couldn't decode \(url.path): \(error)")
        }

        // Keep the damaged file before anything can be saved over it.
        let copy = keepCopy(of: url)
        if let copy { keptCopy = copy } else { savingBlocked = true }
        let recovered = Self.decodeEach(T.self, from: data, decoder: decoder)
        let items = recovered?.items ?? []

        var issue = if let total = recovered?.total, total > 0, !items.isEmpty {
            "Jot recovered \(items.count) of \(total) \(what)."
        } else {
            "Jot couldn't read any \(what) from its \(what) file."
        }
        if let copy { issue += " The original file is kept as “\(copy.lastPathComponent)”." }
        issues.append(issue)
        return items
    }

    /// Recreates any group that notes still belong to but that didn't load (a damaged or missing
    /// groups file), so those notes stay together. Keeps the group's ID; returns how many it made.
    private func restoreMissingGroups() -> Int {
        let known = Set(groups.map(\.id))
        var missing: [UUID] = []
        for note in notes {
            if let id = note.groupID, !known.contains(id), !missing.contains(id) { missing.append(id) }
        }
        for id in missing {
            groups.append(NoteGroup(id: id, name: "Recovered Group", color: groups.count % GroupPalette.colors.count))
        }
        return missing.count
    }

    /// Decodes a JSON array one element at a time, skipping the ones that don't decode.
    /// Nil when the data isn't a JSON array at all.
    private static func decodeEach<T: Decodable>(_ type: T.Type, from data: Data,
                                                 decoder: JSONDecoder) -> (items: [T], total: Int)? {
        guard let array = try? JSONSerialization.jsonObject(with: data) as? [Any] else { return nil }
        let items: [T] = array.compactMap { element in
            guard JSONSerialization.isValidJSONObject(element),
                  let elementData = try? JSONSerialization.data(withJSONObject: element) else { return nil }
            return try? decoder.decode(T.self, from: elementData)
        }
        return (items, array.count)
    }

    /// Copies a file that didn't load to "<name>-unreadable-<date>.json" next to it.
    private func keepCopy(of url: URL) -> URL? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd-HHmmss"
        let name = url.deletingPathExtension().lastPathComponent
        let copy = url.deletingLastPathComponent()
            .appendingPathComponent("\(name)-unreadable-\(formatter.string(from: .now)).json")
        do {
            try FileManager.default.copyItem(at: url, to: copy)
            return copy
        } catch {
            NSLog("Jot: couldn't keep a copy of \(url.path): \(error)")
            return nil
        }
    }

    /// Once a day, copies the files that just loaded into Backups/, keeping the last 7 days.
    private func backUp() {
        let fm = FileManager.default
        let dir = fileURL.deletingLastPathComponent().appendingPathComponent("Backups", isDirectory: true)
        let day = Date.now.formatted(.iso8601.year().month().day())
        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            for source in [fileURL, groupsURL, trashURL] where fm.fileExists(atPath: source.path) {
                let name = source.deletingPathExtension().lastPathComponent
                let target = dir.appendingPathComponent("\(name)-\(day).json")
                if !fm.fileExists(atPath: target.path) { try fm.copyItem(at: source, to: target) }
                // Dated names sort oldest first.
                let dated = try fm.contentsOfDirectory(atPath: dir.path)
                    .filter { $0.hasPrefix("\(name)-") && $0.hasSuffix(".json") }
                    .sorted()
                for old in dated.dropLast(7) { try? fm.removeItem(at: dir.appendingPathComponent(old)) }
            }
        } catch {
            NSLog("Jot: backup failed: \(error)")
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
        guard !savingBlocked else { return }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        do {
            try encoder.encode(notes).write(to: fileURL, options: .atomic)
            try encoder.encode(groups).write(to: groupsURL, options: .atomic)
            try encoder.encode(trash).write(to: trashURL, options: .atomic)
            saveFailing = false
        } catch {
            NSLog("Jot: saving failed: \(error)")
            guard !saveFailing else { return }
            saveFailing = true
            storageProblem = StorageProblem(
                title: "Jot couldn't save your notes",
                message: "\(error.localizedDescription) Your changes are still open, and Jot will keep trying to save them as you edit.",
                file: nil
            )
        }
    }
}

/// Something went wrong reading or writing the notes files; shown as a modal in the main window.
struct StorageProblem: Equatable {
    var title: String
    var message: String
    /// A file worth showing in Finder (the kept copy of a damaged file), if any.
    var file: URL?
}

extension Note {
    static var samples: [Note] {
        let now = Date()
        return [
            Note(
                title: "Welcome to Jot",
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
