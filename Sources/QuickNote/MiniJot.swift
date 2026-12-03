import AppKit
import SwiftUI

// MARK: - Mini Jot (⌥J)

/// The quick-capture card (Figma "Quick Notes" 29-2279): a 400 × 300pt card with 20pt corners in
/// the bottom-right corner of the screen. A 40pt header with the time and enlarge / close
/// buttons, then the writing area filling the rest, with a round send button bottom right.
struct MiniJotView: View {
    @Environment(NoteStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Bindable var model: MiniJotModel
    @FocusState private var focused: Bool

    static let size = CGSize(width: 400, height: 300)
    static let radius: CGFloat = 20

    private var canSave: Bool { !model.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        VStack(spacing: 0) {
            header
            editor
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .clipShape(RoundedRectangle(cornerRadius: Self.radius, style: .continuous))
        // Rises into place from its corner; fades only with Reduce Motion.
        .scaleEffect(model.shown || reduceMotion ? 1 : 0.96, anchor: .bottomTrailing)
        .offset(y: model.shown || reduceMotion ? 0 : 8)
        .opacity(model.shown ? 1 : 0)
        .tint(Tokens.text)
        .onAppear {
            FieldEditingDismissal.allowFocus()
            focused = true
        }
        .onExitCommand { CapturePanel.shared.close() }
    }

    // MARK: Header

    private var header: some View {
        HStack {
            TimelineView(.everyMinute) { context in
                Text(context.date.formatted(date: .omitted, time: .shortened))
                    .font(.bodyRegular)
                    .tracking(TypeScale.bodyLarge.kern)
                    .foregroundStyle(Tokens.textTertiary)
                    .monospacedDigit()
            }
            Spacer()
            HStack(spacing: 8) {
                Button(action: enlarge) { Image(systemName: "arrow.up.left.and.arrow.down.right") }
                    .buttonStyle(MiniIconButtonStyle())
                    .help(canSave ? "Continue in Jot" : "Open Jot")
                Button { CapturePanel.shared.close() } label: { Image(systemName: "xmark") }
                    .buttonStyle(MiniIconButtonStyle())
                    .help("Close (Esc)")
            }
        }
        .frame(height: 24)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Tokens.bg)
    }

    // MARK: Editor

    private var editor: some View {
        VStack(alignment: .trailing, spacing: 12) {
            TextEditor(text: $model.text)
                .font(.bodyRegular)
                .lineSpacing(Tokens.bodyLineSpacing)
                .foregroundStyle(Tokens.text)
                .scrollContentBackground(.hidden)
                .scrollIndicators(.never)
                .focused($focused)
                .padding(.horizontal, -5) // line-fragment padding, so text sits on the 16pt inset
                .overlay(alignment: .topLeading) {
                    if model.text.isEmpty {
                        Text("Start typing...")
                            .font(.bodyRegular)
                            .tracking(TypeScale.bodyLarge.kern)
                            .foregroundStyle(Tokens.textTertiary)
                            .allowsHitTesting(false)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            Button(action: save) { Image(systemName: "arrow.up") }
                .buttonStyle(SendButtonStyle())
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(!canSave)
                .help("Save to Jot (⌘↩)")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxHeight: .infinity)
        .background(Tokens.bgSecondary)
    }

    // MARK: Actions

    private func save() {
        let body = model.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { return }
        store.createNote(body: body, select: false)
        model.text = ""
        CapturePanel.shared.close()
    }

    /// Carries what's written into a full note in the main window (or just opens Jot when empty).
    private func enlarge() {
        let body = model.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !body.isEmpty {
            let id = store.createNote(body: body, select: true)
            store.reveal(id)
            model.text = ""
        }
        CapturePanel.shared.close()
        MainWindow.show()
    }
}

/// State that outlives one showing of the card: an unsent draft survives Esc or a click away.
@MainActor
@Observable
final class MiniJotModel {
    var text = ""
    /// Drives the entrance animation.
    var shown = false
}

/// 24pt header buttons: icon/default/secondary glyph, 8pt corners, the row hover shade.
private struct MiniIconButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Label(configuration: configuration) }

    private struct Label: View {
        let configuration: Configuration
        @State private var hovering = false

        var body: some View {
            configuration.label
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Tokens.iconSecondary)
                .frame(width: Layout.iconButton, height: Layout.iconButton)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(configuration.isPressed ? Tokens.rowSelected : (hovering ? Tokens.rowHover : .clear))
                )
                .contentShape(Rectangle())
                .pressFeedback(configuration.isPressed, scale: 0.94)
                .animation(Motion.hover, value: hovering)
                .onHover { hovering = $0 }
        }
    }
}

/// The round send button: a 32pt circle in bg/default with the arrow in icon grey.
private struct SendButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Label(configuration: configuration) }

    private struct Label: View {
        let configuration: Configuration
        @State private var hovering = false
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Tokens.iconSecondary)
                .frame(width: 32, height: 32)
                .background(Circle().fill(hovering && isEnabled ? Tokens.rowHover : Tokens.bg))
                .contentShape(Circle())
                .pressFeedback(configuration.isPressed && isEnabled, scale: 0.92)
                .animation(Motion.hover, value: hovering)
                .onHover { hovering = $0 }
        }
    }
}
