import AppKit
import SwiftUI

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity
        )
    }
}

extension Color {
    /// A colour that resolves per appearance, so every view follows the light/dark setting.
    init(light: NSColor, dark: NSColor) {
        self.init(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
        })
    }
}

private func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
        green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255,
        alpha: alpha
    )
}

/// The same tokens as AppKit colours, for text drawn by AppKit (the Markdown editor).
/// Dynamic, so they follow light/dark mode at draw time.
enum NSTokens {
    private static func dynamic(_ light: NSColor, _ dark: NSColor) -> NSColor {
        NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light }
    }
    static let text = dynamic(rgb(0x2D2B28), rgb(0xF0EEEB))
    static let textSecondary = dynamic(rgb(0x625F59), rgb(0xBCB9B6))
    static let textTertiary = dynamic(rgb(0x000000, 0.3), rgb(0xFFFFFF, 0.4))
    static let codeBackground = dynamic(rgb(0x000000, 0.05), rgb(0xFFFFFF, 0.08))
    static let bg = dynamic(rgb(0xFBFAF7), rgb(0x2B2B2C))
    static let border = dynamic(rgb(0xE9E6DF), rgb(0x3C3C3D))
    /// A table's header row: the `tile` fill.
    static let tableHeader = dynamic(rgb(0x000000, 0.045), rgb(0xFFFFFF, 0.06))
    /// A shortcut's key chip in note text: the `tile` fill, as in `ShortcutKeys`.
    static let keyChip = dynamic(rgb(0x000000, 0.045), rgb(0xFFFFFF, 0.06))
    /// A table handle under the pointer or with its menu open: `rowHover`.
    static let handleActive = dynamic(rgb(0xF0EFEC), rgb(0x292929))
}

/// Colour tokens from Foundation UI-2 › Colors: light is the "Warm Parchment" mode, dark is
/// "Charcoal Ink". Names in the comments are the Figma variables.
enum Tokens {
    static let bg = Color(light: rgb(0xFBFAF7), dark: rgb(0x2B2B2C))                    // ✦/bg/default/default
    static let bgSecondary = Color(light: rgb(0xF7F6F3), dark: rgb(0x222222))           // ✦/bg/default/secondary
    static let launchBg = bgSecondary                                                   // ✦/bg/default/secondary (Figma launch screen)
    static let border = Color(light: rgb(0xE9E6DF), dark: rgb(0x3C3C3D))                // ✦/border/default/default
    static let borderStrong = Color(light: rgb(0x908C85), dark: rgb(0x7D7D80))          // ✦/border/default/strong
    static let text = Color(light: rgb(0x2D2B28), dark: rgb(0xF0EEEB))                  // ✦/text/default/default
    static let textSecondary = Color(light: rgb(0x625F59), dark: rgb(0xBCB9B6))         // ✦/text/default/secondary
    static let textTertiary = Color(light: rgb(0x000000, 0.3), dark: rgb(0xFFFFFF, 0.4)) // ✦/text/default/tertiary
    static let iconSecondary = Color(light: rgb(0x625F59), dark: rgb(0xBCB9B6))         // ✦/icon/default/secondary
    /// A filled primary control (Mini Jot's send button) and the glyph on it.
    static let bgInverse = Color(light: rgb(0x111111), dark: rgb(0xF5F5F5))             // ✦/bg/default/inverse
    static let iconInverse = Color(light: rgb(0xFFFFFF), dark: rgb(0x000000, 0.9))      // ✦/icon/default/inverse
    /// Destructive fills (a confirmed delete) and destructive menu items.
    static let danger = Color(light: rgb(0xF24822), dark: rgb(0xE03E1A))                // ✦/bg/danger/default
    static let textDanger = Color(light: rgb(0xDC3412), dark: rgb(0xFCA397))            // ✦/text/danger/default
    /// Focus indication: neutral system grey (adapts to light/dark), used for the border and ring.
    static let focus = Color(nsColor: .systemGray)

    // Sidebar list on the secondary background.
    static let rowSelected = Color(light: rgb(0xEAE9E6), dark: rgb(0x2F2F2F))      // ✦/bg/default/active
    static let rowHover = Color(light: rgb(0xF0EFEC), dark: rgb(0x292929))         // ✦/bg/default/hover-light
    static let separator = Color(light: rgb(0x000000, 0.08), dark: rgb(0xFFFFFF, 0.08))
    // Group tiles in the sidebar grid.
    static let tile = Color(light: rgb(0x000000, 0.045), dark: rgb(0xFFFFFF, 0.06))
    static let tileHover = Color(light: rgb(0x000000, 0.07), dark: rgb(0xFFFFFF, 0.09))
    static let tileActive = Color(light: rgb(0x000000, 0.11), dark: rgb(0xFFFFFF, 0.14))
    /// A control raised out of a `tile` well (the format bar's "on" pill).
    static let raised = Color(light: rgb(0xFBFAF7), dark: rgb(0x3A3939))           // ✦/bg/default/default · ✦/bg/default/pressed

    /// Text selection highlight: a light neutral wash rather than the strong tint-derived grey.
    static let selection = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(white: 1, alpha: 0.16)
            : NSColor(white: 0, alpha: 0.1)
    }

    static let spacer2: CGFloat = 4                     // Spacers/spacer-2
    static let spacer3: CGFloat = 8                     // Spacers/spacer-3
    static let radiusL: CGFloat = 13                    // Radius/radius-l

    /// body/large and heading/small: 14pt type on an exact 22pt line. TextKit adds line spacing
    /// below each line, so this is 22 minus the font's own line height.
    static let bodyLineSpacing: CGFloat = TypeScale.bodyLarge.lineSpacing
}

/// The app's theme setting. Applied app-wide through NSApp.appearance, so the main window,
/// the menu bar popover, menus and dialogs all switch together.
enum AppearanceMode: String, CaseIterable, Identifiable {
    case light, dark, system

    static let storageKey = "appearance"

    var id: Self { self }

    var label: String {
        switch self {
        case .light: "Light"
        case .dark: "Dark"
        case .system: "Match System"
        }
    }

    var icon: String {
        switch self {
        case .light: "sun.max"
        case .dark: "moon"
        case .system: "circle.lefthalf.filled"
        }
    }

    var nsAppearance: NSAppearance? {
        switch self {
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        case .system: nil
        }
    }

    @MainActor func apply() { NSApp.appearance = nsAppearance }
}

/// One colour per group, assigned in order (like app icons in a launcher grid).
enum GroupPalette {
    static let colors: [Color] = [
        Color(light: rgb(0x1C1C1E), dark: rgb(0x636366)), // graphite
        Color(light: rgb(0x5B4CF5), dark: rgb(0x6C5EF7)), // indigo
        Color(light: rgb(0x0A84FF), dark: rgb(0x2E95FF)), // blue
        Color(light: rgb(0x30A46C), dark: rgb(0x3DB57A)), // green
        Color(light: rgb(0xF76B15), dark: rgb(0xFF7B2E)), // orange
        Color(light: rgb(0xE5484D), dark: rgb(0xEC5D62)), // red
        Color(light: rgb(0x8E4EC6), dark: rgb(0x9D63D3)), // purple
        Color(light: rgb(0xD6409F), dark: rgb(0xE055AE)), // pink
    ]

    static func color(_ index: Int) -> Color { colors[index % colors.count] }
}

/// Colours for key chips in notes: grey (the default chip) or one of the group colours.
/// Saved by name in the note's Markdown (`<kbd class="blue">`).
enum KeyColor: String, CaseIterable, Identifiable {
    case grey, indigo, blue, green, orange, red, purple, pink

    var id: Self { self }
    var label: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }

    /// The group colour it borrows (nil for grey).
    private var paletteIndex: Int? {
        switch self {
        case .grey: nil
        case .indigo: 1
        case .blue: 2
        case .green: 3
        case .orange: 4
        case .red: 5
        case .purple: 6
        case .pink: 7
        }
    }

    /// The swatch shown in menus.
    var swatch: Color { paletteIndex.map(GroupPalette.color) ?? Tokens.textTertiary }

    /// The chip's text: tertiary grey, or the colour itself. One object per colour, so restyling
    /// the note sees an unchanged chip as unchanged.
    var textColor: NSColor { Self.textColors[self] ?? NSTokens.textTertiary }

    /// The chip's fill: the light tile, or a soft wash of the colour.
    var fillColor: NSColor { Self.fillColors[self] ?? NSTokens.keyChip }

    private static let textColors: [KeyColor: NSColor] = Dictionary(uniqueKeysWithValues: allCases.compactMap { key in
        key.paletteIndex.map { (key, NSColor(GroupPalette.color($0))) }
    })

    private static let fillColors: [KeyColor: NSColor] = Dictionary(uniqueKeysWithValues: allCases.compactMap { key in
        key.paletteIndex.map { index in
            let base = NSColor(GroupPalette.color(index))
            return (key, NSColor(name: nil) { appearance in
                let dark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                return base.withAlphaComponent(dark ? 0.22 : 0.12)
            })
        }
    })
}

/// The type tokens from Figma (Foundation UI-2 › Typography): headings in SF Pro Display, copy
/// in SF Pro. Sizes, line heights, weights and letter spacing are the design system's; letter
/// spacing there is a percentage of the size. SF is a variable font, so the 450 (default) and
/// 550 (strong, headings) weights are set exactly rather than rounded to Regular or Semibold.
struct TypeScale {
    let size: CGFloat
    let lineHeight: CGFloat
    /// Letter spacing in points.
    let kern: CGFloat
    /// Weight on SF's 1–1000 axis (Figma font/weight/*).
    let weight: CGFloat
    /// SF Pro Display (headings) rather than SF Pro Text (copy).
    let display: Bool

    init(size: CGFloat, lineHeight: CGFloat, tracking percent: CGFloat, weight: CGFloat = JotFont.regular, display: Bool = false) {
        self.size = size
        self.lineHeight = lineHeight
        kern = size * percent / 100
        self.weight = weight
        self.display = display
    }

    static let headingDisplay = TypeScale(size: 48, lineHeight: 56, tracking: -3, weight: JotFont.strong, display: true)
    static let headingLarge = TypeScale(size: 24, lineHeight: 32, tracking: -1.7, weight: JotFont.strong, display: true)
    static let headingMedium = TypeScale(size: 16, lineHeight: 25, tracking: -0.5, weight: JotFont.strong, display: true)
    static let headingSmall = TypeScale(size: 14, lineHeight: 22, tracking: -0.25, weight: JotFont.strong, display: true)
    static let bodyLarge = TypeScale(size: 14, lineHeight: 22, tracking: -0.25)
    static let bodyMedium = TypeScale(size: 12, lineHeight: 16, tracking: 0.5)
    static let bodySmall = TypeScale(size: 9, lineHeight: 14, tracking: 0.5)

    /// This style at its own weight, or the strong (550) weight.
    func nsFont(strong: Bool = false, italic: Bool = false) -> NSFont {
        JotFont.make(size: size, weight: strong ? max(weight, JotFont.strong) : weight, display: display, italic: italic)
    }

    var font: Font { Font(nsFont()) }
    var strongFont: Font { Font(nsFont(strong: true)) }

    /// The spacing TextKit needs below a line of `font` to make it exactly `lineHeight` tall.
    func lineSpacing(for font: NSFont) -> CGFloat {
        max(lineHeight - Self.naturalLineHeight(font), 0)
    }

    var lineSpacing: CGFloat { lineSpacing(for: nsFont()) }

    /// Measured once per font: it takes a throwaway layout manager, and the editor asks on every keystroke.
    static func naturalLineHeight(_ font: NSFont) -> CGFloat {
        let key = "\(font.fontName)|\(font.pointSize)" as NSString
        if let cached = lineHeights.object(forKey: key) { return CGFloat(cached.doubleValue) }
        let height = NSLayoutManager().defaultLineHeight(for: font)
        lineHeights.setObject(NSNumber(value: Double(height)), forKey: key)
        return height
    }

    private static let lineHeights = NSCache<NSString, NSNumber>()
}

/// SF Pro at the design system's exact weights, through the system font's variation axes
/// (weight 1–1000, optical size 17–96). Display pins the optical size to SF Pro Display's end of
/// the range; copy leaves it at the point size, which is SF Pro Text below 20pt.
enum JotFont {
    static let regular: CGFloat = 450   // font/weight/default
    static let strong: CGFloat = 550    // font/weight/strong, font/weight/heavy
    static let bold: CGFloat = 650      // one step above strong, for bold inside a heading

    private static let weightAxis = NSNumber(value: 0x7767_6874)   // 'wght'
    private static let opticalAxis = NSNumber(value: 0x6F70_737A)  // 'opsz'

    /// One font object per style, so restyling the note re-uses identical fonts (cheap to build,
    /// and equal fonts leave the text's layout alone).
    private static let cache = NSCache<NSString, NSFont>()

    static func make(size: CGFloat, weight: CGFloat, display: Bool = false, italic: Bool = false) -> NSFont {
        let key = "\(size)|\(weight)|\(display)|\(italic)" as NSString
        if let font = cache.object(forKey: key) { return font }
        let font = build(size: size, weight: weight, display: display, italic: italic)
        cache.setObject(font, forKey: key)
        return font
    }

    private static func build(size: CGFloat, weight: CGFloat, display: Bool, italic: Bool) -> NSFont {
        var descriptor = NSFont.systemFont(ofSize: size).fontDescriptor
        // Italic first: converting afterwards would drop the variation.
        if italic { descriptor = descriptor.withSymbolicTraits(.italic) }
        var axes: [NSNumber: CGFloat] = [weightAxis: weight]
        if display { axes[opticalAxis] = 96 }
        descriptor = descriptor.addingAttributes([.variation: axes])
        return NSFont(descriptor: descriptor, size: size) ?? .systemFont(ofSize: size)
    }
}

extension Font {
    static let headingDisplay = TypeScale.headingDisplay.font                  // heading/display
    static let headingLarge = TypeScale.headingLarge.font                      // heading/large
    static let headingMedium = TypeScale.headingMedium.font                    // heading/medium
    static let headingSmall = TypeScale.headingSmall.font                      // heading/small
    static let bodyStrong = TypeScale.bodyLarge.strongFont                     // body/large/strong
    static let bodyRegular = TypeScale.bodyLarge.font                          // body/large/regular
    static let bodyMedium = TypeScale.bodyMedium.font                          // body/medium/regular
    static let bodyMediumStrong = TypeScale.bodyMedium.strongFont              // body/medium/strong
    static let bodySmall = TypeScale.bodySmall.font                            // body/small/regular
    static let bodySmallStrong = TypeScale.bodySmall.strongFont                // body/small/strong
    static let listTitle = bodyRegular
    static let listTitleStrong = bodyStrong
    static let listMeta = bodyMedium
}

extension View {
    func hairline(_ edge: Alignment) -> some View {
        overlay(alignment: edge) { Tokens.border.frame(height: 1) }
    }
}

// MARK: - Text selection

/// SwiftUI has no API for selection colour, so this sets it on the AppKit text views underneath
/// (note body, title and search field editors, the menu bar popover) whenever a selection changes.
@MainActor
enum TextSelectionStyle {
    private static var observer: NSObjectProtocol?

    static func install() {
        guard observer == nil else { return }
        observer = NotificationCenter.default.addObserver(
            forName: NSTextView.didChangeSelectionNotification, object: nil, queue: .main
        ) { note in
            MainActor.assumeIsolated {
                if let textView = note.object as? NSTextView { apply(to: textView) }
            }
        }
    }

    static func apply(to textView: NSTextView) {
        if (textView.selectedTextAttributes[.backgroundColor] as? NSColor) !== Tokens.selection {
            textView.selectedTextAttributes = [.backgroundColor: Tokens.selection]
        }
    }
}

// MARK: - Ending text-field editing

/// AppKit keeps a text field focused when you click somewhere that can't take focus (an empty
/// list, a card background). This ends editing of the search or title field on any mouse-down
/// outside the field being edited, as people expect. Clicks inside the field keep it active.
@MainActor
enum FieldEditingDismissal {
    private static var monitor: Any?
    /// When the person last clicked or pressed a key (or ⌘F asked for search). Focus that a text
    /// view gains without a recent intent like this was handed out by SwiftUI on its own.
    private(set) static var lastIntent = Date.distantPast

    static func install() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown]) { event in
            MainActor.assumeIsolated {
                lastIntent = Date()
                if event.type != .keyDown { handle(event) }
            }
            return event
        }
    }

    /// Mark a programmatic focus request as intended (⌘F from the menu, which no click precedes).
    static func allowFocus() { lastIntent = Date() }

    static var focusIsIntended: Bool { Date().timeIntervalSince(lastIntent) < 0.6 }

    /// Set while the pointer is over the format bar, whose clicks must keep the text selected.
    static var pointerOverFormatBar = false

    static func handle(_ event: NSEvent) {
        // An open dropdown or modal handles its own clicks; ending editing would drop the
        // selection a format-bar dropdown acts on.
        guard !pointerOverFormatBar, !OverlayCenter.shared.isActive,
              let window = event.window,
              let editor = window.firstResponder as? NSTextView,
              let content = window.contentView
        else { return }
        // A search field's field editor belongs to its text field; the title and body are their own views.
        let owner: NSView = editor.isFieldEditor ? (editor.delegate as? NSTextField ?? editor) : (editor.enclosingScrollView ?? editor)
        let hit = content.hitTest(event.locationInWindow) // contentView's superview uses window coordinates
        if let hit, hit === editor || hit.isDescendant(of: owner) { return }
        window.makeFirstResponder(nil)
    }
}

/// Watches the main window's first responder. SwiftUI re-focuses the first text field it finds
/// whenever the view tree changes (opening or creating a note); if a text view gains focus
/// without a click or key press just before, focus goes back to the window, so editing only
/// ever starts when the person asks for it.
struct FocusGuard: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { Watcher() }
    func updateNSView(_ nsView: NSView, context: Context) {}

    final class Watcher: NSView {
        private var observation: NSKeyValueObservation?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            observation = window?.observe(\.firstResponder, options: [.new]) { window, _ in
                MainActor.assumeIsolated {
                    guard window.firstResponder is NSTextView, !FieldEditingDismissal.focusIsIntended else { return }
                    let unwanted = window.firstResponder
                    DispatchQueue.main.async {
                        if window.firstResponder === unwanted { window.makeFirstResponder(nil) }
                    }
                }
            }
        }
    }
}

// MARK: - Shortcut keys

/// A keyboard shortcut shown as a small key chip (Figma "Quick Notes" 27-1636): 12pt keys in
/// tertiary grey, 6pt corners, 6 × 2pt padding, 16pt line. Figma fills it with bg/secondary;
/// the translucent `tile` shade matches that on the card and menus and still shows on grey
/// surfaces (the capture panel) and highlighted menu rows.
/// Used wherever Jot itself shows a shortcut (menus, hints); system tooltips can't be styled.
struct ShortcutKeys: View {
    let keys: String

    init(_ keys: String) { self.keys = keys }

    var body: some View {
        Text(keys)
            .font(.bodyMedium)
            .tracking(0.055)
            .foregroundStyle(Tokens.textTertiary)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 6)
            .frame(height: 20)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Tokens.tile))
    }
}

// MARK: - Motion

/// One set of curves and timings for the whole app, so every animation feels like the same hand.
/// The built-in easings are too soft; this ease-out starts fast (instant feedback) and settles
/// gently. Frequent actions (arrow keys, switching notes, row hover) deliberately don't animate.
enum Motion {
    /// Strong ease-out, for anything entering, exiting or responding to the pointer.
    static func easeOut(_ duration: Double) -> Animation {
        .timingCurve(0.23, 1, 0.32, 1, duration: duration)
    }
    /// Hover fills and colour changes.
    static let hover = Animation.easeOut(duration: 0.12)
    /// Press down quickly, release a touch slower.
    static let pressIn = easeOut(0.1)
    static let pressOut = easeOut(0.18)
}

/// Scales a pressable element down slightly while pressed, so the UI visibly hears the click.
/// Skipped with Reduce Motion (the pressed fill still shows).
private struct PressFeedback: ViewModifier {
    let pressed: Bool
    let scale: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .scaleEffect(pressed && !reduceMotion ? scale : 1)
            .animation(pressed ? Motion.pressIn : Motion.pressOut, value: pressed)
    }
}

extension View {
    func pressFeedback(_ pressed: Bool, scale: CGFloat = 0.97) -> some View {
        modifier(PressFeedback(pressed: pressed, scale: scale))
    }
}

/// For custom-drawn buttons (group tiles, recent rows): no chrome, just press feedback.
struct PressableButtonStyle: ButtonStyle {
    var scale: CGFloat = 0.97

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.pressFeedback(configuration.isPressed, scale: scale)
    }
}

// MARK: - Buttons

/// Compact text button (24pt, 8pt corners, body/large/strong) on the same scale as the icon buttons.
/// `prominent` fills it with the text colour for the one primary action in a view (Save, Group).
/// `destructive` fills it red for a confirmed delete.
struct CompactButtonStyle: ButtonStyle {
    var prominent = false
    var destructive = false

    func makeBody(configuration: Configuration) -> some View {
        CompactButtonBody(configuration: configuration, prominent: prominent, destructive: destructive)
    }
}

private struct CompactButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let prominent: Bool
    let destructive: Bool
    @State private var hovering = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        configuration.label
            .font(.bodyStrong)
            .tracking(TypeScale.bodyLarge.kern)
            .foregroundStyle(destructive ? .white : (prominent ? Tokens.bg : Tokens.text))
            .padding(.horizontal, 10)
            .frame(height: 24)
            .background(
                shape.fill(
                    destructive
                        ? Tokens.danger.opacity(configuration.isPressed ? 0.75 : (hovering ? 0.88 : 1))
                        : prominent
                        ? Tokens.text.opacity(configuration.isPressed ? 0.75 : (hovering ? 0.85 : 1))
                        : (configuration.isPressed ? Tokens.rowSelected : (hovering ? Tokens.rowHover : Tokens.bg))
                )
            )
            .overlay(prominent || destructive ? nil : shape.strokeBorder(Tokens.border, lineWidth: 1))
            .opacity(isEnabled ? 1 : 0.35)
            .contentShape(shape)
            .pressFeedback(configuration.isPressed && isEnabled)
            .animation(Motion.hover, value: hovering)
            .onHover { hovering = $0 }
    }
}

// MARK: - Menu bar icon

/// The app's mark as an 18pt template image (macOS tints it for the menu bar). Loaded from the
/// app bundle; falls back to a system symbol when run outside the bundle.
@MainActor
enum MenuBarIcon {
    static let image: NSImage = {
        if let url = Bundle.main.url(forResource: "MenuBarIcon", withExtension: "svg"),
           let svg = NSImage(contentsOf: url) {
            svg.size = NSSize(width: 16, height: 16)
            svg.isTemplate = true
            return svg
        }
        let fallback = NSImage(systemSymbolName: "note.text", accessibilityDescription: "Jot") ?? NSImage()
        fallback.isTemplate = true
        return fallback
    }()
}

// MARK: - App icon

/// Renders the app icon artwork for the build (see build.sh).
@MainActor
enum IconRenderer {
    /// Renders an SVG edge to edge at `pixels`×`pixels`, for Icon Composer layers (which apply
    /// the macOS icon shape, shadow and grid themselves).
    static func renderLayer(svg svgPath: String, to path: String, pixels: Int = 1024) {
        guard let svg = NSImage(contentsOfFile: svgPath), svg.isValid else { fail("could not load \(svgPath)") }
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ), let context = NSGraphicsContext(bitmapImageRep: rep) else { fail("could not create bitmap") }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        svg.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels), from: .zero, operation: .sourceOver, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
        guard let png = rep.representation(using: .png, properties: [:]) else { fail("png encode failed") }
        do { try png.write(to: URL(fileURLWithPath: path)) } catch { fail("write failed: \(error)") }
    }

    private static func fail(_ message: String) -> Never {
        FileHandle.standardError.write("icon render: \(message)\n".data(using: .utf8)!)
        exit(1)
    }
}

// MARK: - Offscreen snapshot (dev aid)

@MainActor
enum Snapshot {
    /// The quick-capture view on its own (as in the menu bar popover).
    static func renderCapture(to path: String, mode: AppearanceMode) {
        _ = NSApplication.shared
        mode.apply()
        let host = NSHostingView(rootView: QuickCaptureView().environment(NoteStore()))
        host.frame = NSRect(origin: .zero, size: host.fittingSize)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        window.appearance = mode.nsAppearance
        RunLoop.main.run(until: Date().addingTimeInterval(0.8))
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { exit(1) }
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }

    /// Mini Jot's edge tab, out and tucked away, on a mid-grey "desktop" strip ending at the edge.
    static func renderTab(to path: String, side: MiniJotBubble.Side, dark: Bool = false) {
        _ = NSApplication.shared
        let pair = HStack(spacing: 24) {
            MiniJotBubble.preview(side: side, revealed: true, dark: dark)
            MiniJotBubble.preview(side: side, revealed: false, dark: dark)
        }
        .padding(20)
        .background(Color(white: dark ? 0.12 : 0.55))
        let host = NSHostingView(rootView: pair)
        host.frame = NSRect(origin: .zero, size: host.fittingSize)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        RunLoop.main.run(until: Date().addingTimeInterval(0.8))
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { exit(1) }
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }

    /// The Mini Jot card (⌥J) on its own; `text` fills the draft.
    static func renderMiniJot(to path: String, mode: AppearanceMode, text: String = "") {
        _ = NSApplication.shared
        mode.apply()
        let model = MiniJotModel()
        model.text = text
        model.shown = true
        let host = NSHostingView(rootView: MiniJotView(model: model).environment(NoteStore()))
        host.frame = NSRect(origin: .zero, size: MiniJotView.size)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        window.appearance = mode.nsAppearance
        RunLoop.main.run(until: Date().addingTimeInterval(0.8))
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { exit(1) }
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }

    static func render(to path: String, mode: AppearanceMode = .light, fullScreen: Bool = false, focusSearch: Bool = false,
                       deleteFirst: Bool = false, showTrash: Bool = false, shortcutModal: Bool = false) {
        _ = NSApplication.shared
        UserDefaults.standard.set(mode.rawValue, forKey: AppearanceMode.storageKey)
        mode.apply()
        // Full screen can't be entered offscreen: render at a 16" MacBook Pro screen size instead.
        let size = fullScreen ? NSSize(width: 1728, height: 1117) : NSSize(width: 1024, height: 690)
        let store = NoteStore()
        if deleteFirst, let id = store.visibleNotes.first?.id {
            store.delete([id], undoManager: nil)
            store.save()
        }
        if showTrash { store.toggleTrash() }
        store.editingShortcut = shortcutModal
        let host = NSHostingView(rootView: ContentView().environment(store))
        host.frame = NSRect(origin: .zero, size: size)
        // Same chrome as the real window (hidden, transparent title bar over full-size content),
        // rendered from the frame view so the traffic lights are included.
        // Full screen has no title bar, so it's simulated with a borderless window at screen size.
        let window = NSWindow(
            contentRect: host.frame,
            styleMask: fullScreen ? [.borderless] : [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false
        )
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.contentView = host
        window.appearance = mode.nsAppearance
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(1.0))
        if focusSearch {
            store.searchRequest &+= 1
            RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        }
        let frameView = host.superview ?? host
        frameView.layoutSubtreeIfNeeded()
        guard let rep = frameView.bitmapImageRepForCachingDisplay(in: frameView.bounds) else { exit(1) }
        frameView.cacheDisplay(in: frameView.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}
