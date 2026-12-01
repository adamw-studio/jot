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
    var tint = Int.random(in: 0..<Palette.avatars.count)

    var displayTitle: String {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.isEmpty { return t }
        return firstLines(1).first ?? "Untitled"
    }

    var preview: String {
        let lines = firstLines(3)
        let rest = title.trimmingCharacters(in: .whitespaces).isEmpty ? Array(lines.dropFirst()) : lines
        return rest.isEmpty ? "No additional text" : rest.joined(separator: " ")
    }

    var initial: String {
        displayTitle.first.map { String($0).uppercased() } ?? "•"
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
    var selectedID: UUID?
    var query = ""
    var pendingDeleteID: UUID?
    /// Bumped by ⌘F so the sidebar can focus its search field.
    var searchRequest = 0
    var sort: SortOrder = .modified {
        didSet { UserDefaults.standard.set(sort.rawValue, forKey: "sortOrder") }
    }

    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private let fileURL: URL

    init() {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("QuickNote", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        fileURL = dir.appendingPathComponent("notes.json")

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
        let filtered = q.isEmpty ? notes : notes.filter { $0.matches(q) }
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

    func recent(_ n: Int) -> [Note] {
        Array(notes.sorted { $0.modified > $1.modified }.prefix(n))
    }

    // MARK: Mutations

    @discardableResult
    func createNote(title: String = "", body: String = "", select: Bool = true) -> UUID {
        let note = Note(title: title, body: body)
        notes.append(note)
        if select {
            query = ""
            selectedID = note.id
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
        guard let data = try? encoder.encode(notes) else { return }
        try? data.write(to: fileURL, options: .atomic)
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
                created: now, modified: now, pinned: true, tint: 0
            ),
            Note(
                title: "Groceries",
                body: "Oat milk\nLemons\nSourdough\nBasil\nParmesan",
                created: now.addingTimeInterval(-3600 * 26), modified: now.addingTimeInterval(-3600 * 26), tint: 4
            ),
            Note(
                title: "",
                body: "Idea: gradient orb as a loading state — slow rotation, petals breathing in and out.",
                created: now.addingTimeInterval(-3600 * 24 * 4), modified: now.addingTimeInterval(-3600 * 24 * 4), tint: 1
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
