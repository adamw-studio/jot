import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Dragging notes

extension UTType {
    /// Jot's own drag type (declared in Info.plist). Text views don't accept it, so a note
    /// dragged over the editor isn't pasted in as text.
    static let jotNotes = UTType(exportedAs: "local.quicknote.notes", conformingTo: .data)
}

/// The notes being dragged right now. Drop targets read this instead of decoding the drag,
/// which keeps hover feedback instant. Only Jot's own drags carry `UTType.jotNotes`, so a
/// leftover value from a cancelled drag is never used for anything else.
@MainActor
enum NoteDragSession {
    static var ids: [UUID] = []

    /// Starts a drag of `ids` (the clicked note, or the whole selection it belongs to).
    static func provider(for ids: [UUID]) -> NSItemProvider {
        self.ids = ids
        let provider = NSItemProvider()
        let data = (try? JSONEncoder().encode(ids)) ?? Data()
        provider.registerDataRepresentation(forTypeIdentifier: UTType.jotNotes.identifier,
                                            visibility: .ownProcess) { completion in
            completion(data, nil)
            return nil
        }
        return provider
    }
}

/// What follows the pointer while dragging: the note's title as a row, with a count badge when
/// several notes go together.
struct NoteDragPreview: View {
    let title: String
    let count: Int

    var body: some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.bodyStrong)
                .foregroundStyle(Tokens.text)
                .lineLimit(1)
            if count > 1 {
                Text("\(count)")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Tokens.bg)
                    .padding(.horizontal, 6)
                    .frame(height: 16)
                    .background(Capsule().fill(Tokens.text))
            }
        }
        .padding(.horizontal, Layout.rowPadding)
        .frame(width: 220, height: Layout.rowHeight, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Layout.rowRadius, style: .continuous).fill(Tokens.rowSelected))
    }
}

// MARK: - Dropping on the list

/// Where a dragged note would land: just above or just below this row.
struct NoteDropSpot: Equatable {
    var noteID: UUID
    var below: Bool
}

/// A row as a drop target: the top half drops above it, the bottom half below it.
struct NoteRowDrop: DropDelegate {
    let noteID: UUID
    let store: NoteStore
    @Binding var spot: NoteDropSpot?

    func validateDrop(info: DropInfo) -> Bool {
        info.hasItemsConforming(to: [.jotNotes])
    }

    func dropEntered(info: DropInfo) { update(info) }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        update(info)
        return DropProposal(operation: .move)
    }

    func dropExited(info: DropInfo) {
        if spot?.noteID == noteID { spot = nil }
    }

    func performDrop(info: DropInfo) -> Bool {
        // End the session first: the list reorders under the pointer, and the row that lands
        // there still gets a late "drag over me" call, which would put the line back with
        // nothing left to clear it.
        let ids = NoteDragSession.ids
        NoteDragSession.ids = []
        spot = nil
        guard !ids.isEmpty else { return false }
        let below = info.location.y > Layout.rowHeight / 2
        let moving = Set(ids)
        // Dropping below a row means "before the next row that isn't being moved".
        var target: UUID? = noteID
        if below || moving.contains(noteID) {
            let visible = store.visibleNotes.map(\.id)
            let start = (visible.firstIndex(of: noteID) ?? visible.count - 1) + 1
            target = visible[min(start, visible.count)...].first { !moving.contains($0) }
            if !below, moving.contains(noteID) { target = noteID }
        }
        if let target, moving.contains(target) { return false }   // dropped onto itself
        withAnimation(.snappy) { store.reorder(ids, before: target) }
        return true
    }

    private func update(_ info: DropInfo) {
        guard !NoteDragSession.ids.isEmpty else {   // the drop already happened
            if spot != nil { spot = nil }
            return
        }
        let next = NoteDropSpot(noteID: noteID, below: info.location.y > Layout.rowHeight / 2)
        if spot != next { spot = next }
    }
}

/// The 2pt line in the gap between rows showing where the note will land.
struct DropIndicator: View {
    var body: some View {
        Capsule()
            .fill(Tokens.textSecondary)
            .frame(height: 2)
            .padding(.horizontal, 4)
            .allowsHitTesting(false)
    }
}

// MARK: - Dropping on a group

/// A group tile as a drop target: dropping notes there moves them into that group.
struct GroupTileDrop: DropDelegate {
    let groupID: UUID
    let store: NoteStore
    @Binding var targeted: Bool

    func validateDrop(info: DropInfo) -> Bool {
        info.hasItemsConforming(to: [.jotNotes])
    }

    func dropEntered(info: DropInfo) { targeted = !NoteDragSession.ids.isEmpty }
    func dropExited(info: DropInfo) { targeted = false }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        targeted = false
        let ids = NoteDragSession.ids
        NoteDragSession.ids = []
        guard !ids.isEmpty else { return false }
        withAnimation(.snappy) { store.move(ids, to: groupID) }
        return true
    }
}
