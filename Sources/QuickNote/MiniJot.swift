import AppKit
import SwiftUI

// MARK: - Mini Jot

/// Mini Jot (Figma "Quick Notes" 35-2450 collapsed, 35-2486 expanded): a Jot tab tucked into the
/// edge of the screen that slides out when the pointer reaches that edge, and, when clicked (or
/// with the quick capture shortcut), a 400 × 300pt note card that opens out of the tab's spot.
///
/// - `MiniJotBubble` owns the tab window: revealing it at the edge, dragging, settling against the
///   nearer side, remembering where it was left.
/// - `CapturePanel` owns the card window and places it from the tab's spot.
/// - `MiniJotView` is the card itself.

/// Mini Jot's artwork: the logo on its disc (Assets/MiniJotBubble.svg, the card header) and the
/// scribble alone (Assets/MiniJotScribble.svg, the edge tab).
@MainActor
enum MiniJotArt {
    static let image = load("MiniJotBubble")
    static let scribble = load("MiniJotScribble")

    private static func load(_ name: String) -> NSImage {
        let url = Bundle.main.url(forResource: name, withExtension: "svg")
            // Running from `swift build` (snapshots): read it from the source tree.
            ?? URL(fileURLWithPath: "Assets/\(name).svg")
        return NSImage(contentsOf: url) ?? NSApp.applicationIconImage ?? NSImage()
    }
}

/// State that outlives one showing of the card: an unsent draft survives closing it.
@MainActor
@Observable
final class MiniJotModel {
    var text = ""
    /// Drives the open / close animation.
    var shown = false
    /// The card's corner shared with the bubble: it grows out of and shrinks back into it.
    var anchor: UnitPoint = .topTrailing
}

// MARK: - Card

struct MiniJotView: View {
    @Environment(NoteStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Bindable var model: MiniJotModel
    @FocusState private var focused: Bool

    static let size = CGSize(width: 400, height: 300)
    static let radius: CGFloat = 20
    /// The writing area's type: 14pt on a 22pt line, -0.25% (Figma 35-2513).
    private static let type = TypeScale(size: 14, lineHeight: 22, tracking: -0.25)

    private var canSave: Bool { !model.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        VStack(spacing: 0) {
            header
            editor
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .clipShape(RoundedRectangle(cornerRadius: Self.radius, style: .continuous))
        // Opens out of the bubble's corner and folds back into it; fades only with Reduce Motion.
        .scaleEffect(model.shown || reduceMotion ? 1 : 0.12, anchor: model.anchor)
        .opacity(model.shown ? 1 : 0)
        .tint(Tokens.text)
        .onAppear {
            // The buttons aren't focusable (they're for the pointer; Esc, ⌘↩ cover the keyboard),
            // and focus goes to the text once the window is key, so typing starts there and no
            // focus ring lands on the enlarge button.
            FieldEditingDismissal.allowFocus()
            focused = true
            DispatchQueue.main.async { focused = true }
        }
        .onExitCommand { CapturePanel.shared.close() }
    }

    // MARK: Header

    /// Logo left, time centred, enlarge and close right; 40pt tall.
    private var header: some View {
        ZStack {
            HStack {
                Image(nsImage: MiniJotArt.image)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 24, height: 24)
                    .accessibilityHidden(true)
                Spacer()
                HStack(spacing: 8) {
                    Button(action: enlarge) { Image(systemName: "arrow.up.left.and.arrow.down.right") }
                        .buttonStyle(MiniIconButtonStyle())
                        .focusable(false)
                        .help(canSave ? "Continue in Jot" : "Open Jot")
                    Button { CapturePanel.shared.close() } label: { Image(systemName: "xmark") }
                        .buttonStyle(MiniIconButtonStyle())
                        .focusable(false)
                        .help("Close (Esc)")
                }
            }
            TimelineView(.everyMinute) { context in
                Text(context.date.formatted(date: .omitted, time: .shortened))
                    .font(.bodyRegular)
                    .tracking(TypeScale.bodyLarge.kern)
                    .foregroundStyle(Tokens.textTertiary)
                    .monospacedDigit()
            }
        }
        .frame(height: 24)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Tokens.bg)
    }

    // MARK: Editor

    private var editor: some View {
        let font = Font.system(size: Self.type.size)
        return VStack(alignment: .trailing, spacing: 12) {
            TextEditor(text: $model.text)
                .font(font)
                .lineSpacing(Self.type.lineSpacing)
                .foregroundStyle(Tokens.text)
                .scrollContentBackground(.hidden)
                .scrollIndicators(.never)
                .focused($focused)
                .padding(.horizontal, -5) // line-fragment padding, so text sits on the 16pt inset
                .overlay(alignment: .topLeading) {
                    if model.text.isEmpty {
                        Text("Start typing...")
                            .font(font)
                            .tracking(Self.type.kern)
                            .foregroundStyle(Tokens.textTertiary)
                            .allowsHitTesting(false)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            Button(action: save) { Image(systemName: "arrow.up") }
                .buttonStyle(SendButtonStyle())
                .focusable(false)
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

    /// Saves to Jot and folds back into the bubble.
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

/// The round send button: a 32pt circle in bg/inverse with the arrow in the inverse icon colour.
private struct SendButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Label(configuration: configuration) }

    private struct Label: View {
        let configuration: Configuration
        @State private var hovering = false
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Tokens.iconInverse)
                .frame(width: 32, height: 32)
                .background(Circle().fill(Tokens.bgInverse.opacity(hovering && isEnabled ? 0.85 : 1)))
                .contentShape(Circle())
                .pressFeedback(configuration.isPressed && isEnabled, scale: 0.92)
                .animation(Motion.hover, value: hovering)
                .onHover { hovering = $0 }
        }
    }
}

// MARK: - Edge tab

/// The collapsed Mini Jot: a Jot tab attached to the left or right edge of the screen (on every
/// Space and over full-screen apps, never taking focus). At rest only a 3pt sliver shows; when the
/// pointer reaches that edge beside it, the tab slides out, and slides back once the pointer
/// leaves. Click opens the card; drag moves it, settling against the nearer side on release.
/// Where it rests is remembered.
@MainActor
final class MiniJotBubble {
    static let shared = MiniJotBubble()
    static let visibleKey = "miniJotBubbleVisible"
    private static let placeKey = "miniJotBubblePlace"

    enum Side: String { case left, right }

    /// Tab geometry: how far it reaches out of the edge, the height of its rounded body, the
    /// radius of the concave curves that join it to the edge, and room for its shadow.
    nonisolated static let reach: CGFloat = 46
    nonisolated static let bodyHeight: CGFloat = 44
    nonisolated static let fillet: CGFloat = 10
    nonisolated static let pad: CGFloat = 14
    /// How much shows while it is tucked away.
    nonisolated static let sliver: CGFloat = 3
    /// The card keeps the design's gap to the screen edge (Figma: 31pt on a 1512pt screen).
    static let cardInset: CGFloat = 31

    static var windowSize: CGSize {
        CGSize(width: reach + pad, height: bodyHeight + 2 * fillet + 2 * pad)
    }

    private var panel: NSPanel?
    private let state = TabState()
    private(set) var side: Side = .right
    private var monitors: [Any] = []
    private var screenObserver: NSObjectProtocol?
    private var appearanceObserver: NSObjectProtocol?
    private var hideWork: DispatchWorkItem?
    /// Off while the card is open.
    private var active = true

    private final class TabPanel: NSPanel {
        override var canBecomeKey: Bool { false }
        override var canBecomeMain: Bool { false }
    }

    func setVisible(_ visible: Bool) {
        if visible { show() } else {
            panel?.orderOut(nil)
            stopWatching()
        }
    }

    private func show() {
        let panel = panel ?? makePanel()
        panel.setFrame(restoredFrame(), display: true)
        state.side = side
        setRevealed(false, animated: false)
        panel.alphaValue = 1
        panel.orderFrontRegardless()
        startWatching()
    }

    private func makePanel() -> NSPanel {
        let rect = NSRect(origin: .zero, size: Self.windowSize)
        let p = TabPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel],
                         backing: .buffered, defer: false)
        p.level = .floating
        p.isFloatingPanel = true
        p.backgroundColor = .clear
        p.isOpaque = false
        p.hasShadow = false // drawn in SwiftUI, so it follows the tab as it slides
        p.hidesOnDeactivate = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .stationary]
        // The tab sits on the desktop over other apps, so it follows the system's light / dark
        // appearance rather than Jot's own appearance setting.
        p.appearance = SystemAppearance.current
        appearanceObserver = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("AppleInterfaceThemeChangedNotification"), object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { MiniJotBubble.shared.panel?.appearance = SystemAppearance.current }
        }

        let host = NSHostingView(rootView: EdgeTabView(state: state))
        host.sizingOptions = [] // the window's size is fixed; don't let SwiftUI resize it
        host.frame = rect
        host.autoresizingMask = [.width, .height]
        let control = TabControl(frame: rect, state: state)
        control.addSubview(host)
        control.onClick = { CapturePanel.shared.toggle() }
        control.onDrop = { [weak self] in self?.settle() }
        p.contentView = control
        panel = p
        return p
    }

    // MARK: Reveal

    /// Watches the pointer (in any app: moving the mouse needs no permission to observe) to slide
    /// the tab out at the edge, and in again once the pointer has left it.
    private func startWatching() {
        guard monitors.isEmpty else { return }
        let mask: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { _ in
            MainActor.assumeIsolated { MiniJotBubble.shared.pointerMoved() }
        }) { monitors.append(global) }
        if let local = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { event in
            MainActor.assumeIsolated { MiniJotBubble.shared.pointerMoved() }
            return event
        }) { monitors.append(local) }
        if screenObserver == nil {
            // Displays added, removed or rearranged: put it back on a screen that exists.
            screenObserver = NotificationCenter.default.addObserver(
                forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
            ) { _ in
                MainActor.assumeIsolated {
                    let tab = MiniJotBubble.shared
                    if let panel = tab.panel, panel.isVisible { panel.setFrame(tab.restoredFrame(), display: true) }
                }
            }
        }
    }

    private func stopWatching() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors.removeAll()
    }

    private func pointerMoved() {
        guard active, let panel, panel.isVisible, !state.dragging else { return }
        let p = NSEvent.mouseLocation
        let body = bodyRect(in: panel.frame)
        let wanted: Bool
        if state.revealed {
            // Stay out while the pointer is on or near the tab.
            wanted = panel.frame.insetBy(dx: -12, dy: -12).contains(p)
        } else {
            // Come out when the pointer touches the edge beside the tab.
            let edge = side == .right ? panel.frame.maxX : panel.frame.minX
            let atEdge = side == .right ? p.x >= edge - 4 : p.x <= edge + 4
            wanted = atEdge && p.y >= body.minY - 20 && p.y <= body.maxY + 20
        }
        if wanted {
            hideWork?.cancel()
            hideWork = nil
            if !state.revealed { setRevealed(true, animated: true) }
        } else if state.revealed, hideWork == nil {
            let work = DispatchWorkItem { [weak self] in
                self?.hideWork = nil
                self?.setRevealed(false, animated: true)
            }
            hideWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
        }
    }

    private func setRevealed(_ revealed: Bool, animated: Bool) {
        // Tucked away, clicks fall through to whatever is underneath (scroll bars at the edge).
        panel?.ignoresMouseEvents = !revealed
        if !revealed { state.hovering = false }
        if animated {
            withAnimation(revealed ? .spring(duration: 0.42, bounce: 0.18) : Motion.easeOut(0.24)) {
                state.revealed = revealed
            }
        } else {
            state.revealed = revealed
        }
    }

    /// While the card is open the tab tucks away entirely (the card grows from its spot).
    func setHidden(_ hidden: Bool, animated: Bool) {
        active = !hidden
        hideWork?.cancel()
        hideWork = nil
        guard let panel, panel.isVisible else { return }
        if hidden { setRevealed(false, animated: animated) }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = animated ? (hidden ? 0.12 : 0.24) : 0
            panel.animator().alphaValue = hidden ? 0 : 1
        }
    }

    // MARK: Placement

    /// Where the card opens: its top corner on the tab's side (`side`), the card's gap in from the
    /// edge, level with the top of the tab's body.
    var cardAnchor: NSPoint {
        let frame = panel?.frame ?? restoredFrame()
        let body = bodyRect(in: frame)
        let x = side == .right ? frame.maxX - Self.cardInset : frame.minX + Self.cardInset
        return NSPoint(x: x, y: body.maxY)
    }

    /// The tab's rounded body (fully out) in screen coordinates, for a window at `frame`.
    private func bodyRect(in frame: NSRect) -> NSRect {
        let x = side == .right ? frame.maxX - Self.reach : frame.minX
        return NSRect(x: x, y: frame.minY + Self.pad + Self.fillet, width: Self.reach, height: Self.bodyHeight)
    }

    /// After a drag: against the nearer side of the screen it was dropped on, kept inside it.
    private func settle() {
        guard let panel else { return }
        let center = NSPoint(x: panel.frame.midX, y: panel.frame.midY)
        let screen = NSScreen.screens.first { $0.frame.contains(center) } ?? panel.screen ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { return }
        let newSide: Side = center.x < visible.midX ? .left : .right
        let top = bodyRect(in: panel.frame).maxY
        side = newSide
        let target = edgeFrame(bodyTop: top, in: visible)
        save(bodyTop: bodyRect(in: target).maxY, edge: newSide == .right ? target.maxX : target.minX)
        withAnimation(Motion.easeOut(0.2)) { state.side = newSide }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.28
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.23, 1, 0.32, 1)
            panel.animator().setFrame(target, display: true)
        }
    }

    /// The window flush with `side` of `visible`, the tab body's top at `bodyTop` (kept on screen).
    private func edgeFrame(bodyTop: CGFloat, in visible: NSRect) -> NSRect {
        let size = Self.windowSize
        let top = min(max(bodyTop, visible.minY + 8 + Self.bodyHeight), visible.maxY - 8)
        let maxY = top + Self.fillet + Self.pad
        let x = side == .right ? visible.maxX - size.width : visible.minX
        return NSRect(x: x, y: maxY - size.height, width: size.width, height: size.height)
    }

    /// Saved spot, or the design's default: the right edge, level with 48% down the screen.
    private func restoredFrame() -> NSRect {
        let saved = UserDefaults.standard.dictionary(forKey: Self.placeKey)
        let point = (saved?["x"] as? Double).flatMap { x in (saved?["top"] as? Double).map { NSPoint(x: x, y: $0) } }
        let screen = point.flatMap { p in NSScreen.screens.first { $0.frame.insetBy(dx: -2, dy: -2).contains(p) } }
            ?? NSScreen.main ?? NSScreen.screens.first
        guard let screen else { return NSRect(origin: .zero, size: Self.windowSize) }
        if let raw = saved?["side"] as? String, let side = Side(rawValue: raw) { self.side = side }
        state.side = side
        let top = point.map(\.y) ?? (screen.frame.maxY - screen.frame.height * 473 / 982)
        return edgeFrame(bodyTop: top, in: screen.visibleFrame)
    }

    private func save(bodyTop: CGFloat, edge: CGFloat) {
        UserDefaults.standard.set(["side": side.rawValue, "x": Double(edge), "top": Double(bodyTop)],
                                  forKey: Self.placeKey)
    }
}

extension MiniJotBubble {
    /// The tab on its own, out or tucked away (for `--snapshot-tab`).
    static func preview(side: Side, revealed: Bool, dark: Bool = false) -> some View {
        let state = TabState()
        state.side = side
        state.revealed = revealed
        return EdgeTabView(state: state).frame(width: windowSize.width, height: windowSize.height)
            .environment(\.colorScheme, dark ? .dark : .light)
    }
}

/// Set by `MiniJotBubble` and `TabControl`, drawn by `EdgeTabView`.
@MainActor
@Observable
private final class TabState {
    var side: MiniJotBubble.Side = .right
    var revealed = false
    var hovering = false
    var pressed = false
    var dragging = false
}

/// The tab: a rounded body reaching out of the screen edge, joined to it by concave curves at top
/// and bottom (so it reads as part of the edge), filled with the bubble's white-to-grey gradient
/// and carrying the scribble. Tucked away it is slid almost entirely past the edge.
private struct EdgeTabView: View {
    let state: TabState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    /// Light: the bubble's white-to-grey (Figma). Dark: the same fall on Jot's dark greys.
    private var fill: LinearGradient {
        let stops: [Gradient.Stop] = colorScheme == .dark
            ? [.init(color: Color(white: 0x3A / 255), location: 0),
               .init(color: Color(white: 0x2C / 255), location: 0.5),
               .init(color: Color(white: 0x1E / 255), location: 1)]
            : [.init(color: .white, location: 0),
               .init(color: Color(white: 0xF5 / 255), location: 0.5),
               .init(color: Color(white: 0xD3 / 255), location: 1)]
        return LinearGradient(stops: stops, startPoint: .top, endPoint: .bottom)
    }

    var body: some View {
        let right = state.side == .right
        let out = state.revealed || state.dragging
        let hidden = MiniJotBubble.reach - MiniJotBubble.sliver
        let dark = colorScheme == .dark
        ZStack {
            EdgeTabShape()
                .fill(fill)
                // A hairline so the dark tab still reads against dark windows.
                .overlay(EdgeTabShape().stroke(.white.opacity(dark ? 0.12 : 0), lineWidth: 1))
                .overlay(EdgeTabShape().fill((dark ? Color.white : .black).opacity(state.pressed ? 0.06 : 0)))
                // Drawn for the right edge; mirrored for the left (the scribble isn't).
                .scaleEffect(x: right ? 1 : -1)
                .shadow(color: .black.opacity(out ? 0.22 : 0), radius: 10, x: right ? -2 : 2, y: 2)
            Image(nsImage: MiniJotArt.scribble)
                .resizable()
                // Dark: the scribble's shape in white; light: as drawn.
                .renderingMode(dark ? .template : .original)
                .interpolation(.high)
                .foregroundStyle(.white.opacity(0.92))
                .frame(width: 34, height: 34)
                // Centred on the rounded body, clear of the edge.
                .offset(x: right ? -3 : 3)
                .scaleEffect(state.pressed && !reduceMotion ? 0.92 : 1)
                .opacity(out ? 1 : 0)
                .animation(state.pressed ? Motion.pressIn : Motion.pressOut, value: state.pressed)
        }
        .frame(width: MiniJotBubble.reach, height: MiniJotBubble.bodyHeight + 2 * MiniJotBubble.fillet)
        .offset(x: out ? 0 : (right ? hidden : -hidden))
        .opacity(out || !reduceMotion ? 1 : 0.6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: right ? .trailing : .leading)
        // The window's edge is the screen's: nothing shows past it.
        .clipped()
        .accessibilityElement()
        .accessibilityLabel("Mini Jot")
        .accessibilityAddTraits(.isButton)
    }
}

/// The tab outline for the right edge (x = maxX is the screen edge): concave curve in from the
/// edge, a fully rounded inner end, concave curve back out to the edge.
private struct EdgeTabShape: Shape {
    func path(in rect: CGRect) -> Path {
        let f = MiniJotBubble.fillet
        let top = rect.minY + f, bottom = rect.maxY - f
        let r = (bottom - top) / 2
        var path = Path()
        path.move(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX - f, y: top), control: CGPoint(x: rect.maxX, y: top))
        path.addLine(to: CGPoint(x: rect.minX + r, y: top))
        path.addArc(center: CGPoint(x: rect.minX + r, y: top + r), radius: r,
                    startAngle: .degrees(-90), endAngle: .degrees(90), clockwise: true)
        path.addLine(to: CGPoint(x: rect.maxX - f, y: bottom))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.maxY), control: CGPoint(x: rect.maxX, y: bottom))
        path.closeSubpath()
        return path
    }
}

/// Takes the mouse over the tab: a click opens the card, a drag (past 3pt) moves the window.
/// Works on the first click, without making Jot the active app.
private final class TabControl: NSView {
    let state: TabState
    var onClick: (() -> Void)?
    var onDrop: (() -> Void)?

    private var start: NSPoint = .zero
    private var origin: NSPoint = .zero
    private var moved = false

    init(frame: NSRect, state: TabState) {
        self.state = state
        super.init(frame: frame)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// Only the tab itself, not the transparent room left for its shadow.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        let x = state.side == .right ? bounds.maxX - MiniJotBubble.reach : bounds.minX
        let tab = NSRect(x: x, y: MiniJotBubble.pad + MiniJotBubble.fillet,
                         width: MiniJotBubble.reach, height: MiniJotBubble.bodyHeight)
        return tab.contains(local) ? self : nil
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        start = NSEvent.mouseLocation
        origin = window?.frame.origin ?? .zero
        moved = false
        state.pressed = true
    }

    override func mouseDragged(with event: NSEvent) {
        let now = NSEvent.mouseLocation
        let dx = now.x - start.x, dy = now.y - start.y
        if !moved, hypot(dx, dy) > 3 {
            moved = true
            state.pressed = false
            state.dragging = true
        }
        if moved { window?.setFrameOrigin(NSPoint(x: origin.x + dx, y: origin.y + dy)) }
    }

    override func mouseUp(with event: NSEvent) {
        state.pressed = false
        if moved {
            state.dragging = false
            onDrop?()
        } else {
            onClick?()
        }
        moved = false
    }
}

/// The system's own light / dark setting (System Settings → Appearance), whatever Jot is set to.
@MainActor
enum SystemAppearance {
    static var isDark: Bool {
        UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)?["AppleInterfaceStyle"] as? String == "Dark"
    }
    static var current: NSAppearance? { NSAppearance(named: isDark ? .darkAqua : .aqua) }
}
