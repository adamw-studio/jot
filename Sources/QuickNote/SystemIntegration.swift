import AppKit
import Carbon.HIToolbox
import ServiceManagement
import SwiftUI

/// A key plus modifiers for the system-wide shortcut, in Carbon's terms (what `RegisterEventHotKey`
/// takes), with the key's label as it was typed so it shows the way the keyboard says it.
struct HotKeyShortcut: Equatable {
    var keyCode: UInt32
    var modifiers: UInt32
    var key: String

    static let standard = HotKeyShortcut(keyCode: UInt32(kVK_ANSI_J), modifiers: UInt32(optionKey), key: "J")

    /// ⌃⌥⇧⌘ order, as macOS menus write it.
    var display: String {
        var text = ""
        if modifiers & UInt32(controlKey) != 0 { text += "⌃" }
        if modifiers & UInt32(optionKey) != 0 { text += "⌥" }
        if modifiers & UInt32(shiftKey) != 0 { text += "⇧" }
        if modifiers & UInt32(cmdKey) != 0 { text += "⌘" }
        return text + key
    }

    /// The shortcut a key press makes, or nil when it can't be one: it needs ⌘, ⌥ or ⌃ (⇧ alone
    /// would steal ordinary typing), and a key that isn't itself a modifier.
    init?(event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard !flags.isDisjoint(with: [.command, .option, .control]) else { return nil }
        var carbon: UInt32 = 0
        if flags.contains(.control) { carbon |= UInt32(controlKey) }
        if flags.contains(.option) { carbon |= UInt32(optionKey) }
        if flags.contains(.shift) { carbon |= UInt32(shiftKey) }
        if flags.contains(.command) { carbon |= UInt32(cmdKey) }
        guard let key = Self.label(for: event) else { return nil }
        self.init(keyCode: UInt32(event.keyCode), modifiers: carbon, key: key)
    }

    init(keyCode: UInt32, modifiers: UInt32, key: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.key = key
    }

    private static let named: [Int: String] = [
        kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫", kVK_ForwardDelete: "⌦",
        kVK_Escape: "⎋", kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
        kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
    ]
    private static let modifierKeys: Set<Int> = [kVK_Command, kVK_RightCommand, kVK_Option, kVK_RightOption,
                                                 kVK_Control, kVK_RightControl, kVK_Shift, kVK_RightShift,
                                                 kVK_CapsLock, kVK_Function]

    private static func label(for event: NSEvent) -> String? {
        let code = Int(event.keyCode)
        if modifierKeys.contains(code) { return nil }
        if let name = named[code] { return name }
        // The character without ⌥/⇧ applied (⌥J types ∆, but the key is J).
        guard let chars = event.charactersIgnoringModifiers?.uppercased(), !chars.isEmpty,
              chars.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) }) else { return nil }
        return chars
    }

    // Saved as a small dictionary in UserDefaults.
    fileprivate var plist: [String: Any] { ["keyCode": Int(keyCode), "modifiers": Int(modifiers), "key": key] }
    fileprivate init?(plist: [String: Any]?) {
        guard let plist, let code = plist["keyCode"] as? Int, let mods = plist["modifiers"] as? Int,
              let key = plist["key"] as? String else { return nil }
        self.init(keyCode: UInt32(code), modifiers: UInt32(mods), key: key)
    }
}

/// The system-wide shortcut (⌥J unless changed in Settings): opens the Mini Jot card from any app.
/// Uses the Carbon hot-key API, which needs no Accessibility permission.
@MainActor
enum GlobalHotKey {
    static let storageKey = "captureShortcutEnabled"
    nonisolated static let shortcutKey = "captureShortcut"

    /// What the shortcut does; set at launch.
    static var action: (() -> Void)?

    private static var hotKey: EventHotKeyRef?
    private static var handlerInstalled = false
    private static var enabled = false

    /// The chosen shortcut, and whether macOS refused it (another app registered it exclusively,
    /// or the system reserves it). Observable, so Settings can show both.
    @Observable
    final class Status {
        fileprivate(set) var shortcut: HotKeyShortcut =
            HotKeyShortcut(plist: UserDefaults.standard.dictionary(forKey: GlobalHotKey.shortcutKey)) ?? .standard
        fileprivate(set) var unavailable = false
    }
    static let status = Status()

    static var display: String { status.shortcut.display }

    static func setEnabled(_ enabled: Bool) {
        self.enabled = enabled
        enabled ? register() : unregister()
    }

    /// Saves a new shortcut and switches over to it straight away.
    static func setShortcut(_ shortcut: HotKeyShortcut) {
        status.shortcut = shortcut
        if shortcut == .standard {
            UserDefaults.standard.removeObject(forKey: shortcutKey)
        } else {
            UserDefaults.standard.set(shortcut.plist, forKey: shortcutKey)
        }
        unregister()
        if enabled { register() }
    }

    /// Lets the shortcut through to the app while one is being recorded (a registered hot key
    /// would open the card instead of reaching the recorder).
    static func pause() { unregister(keepStatus: true) }
    static func resume() { if enabled { register() } }

    private static func register() {
        if !handlerInstalled {
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
                DispatchQueue.main.async { MainActor.assumeIsolated { GlobalHotKey.action?() } }
                return noErr
            }, 1, &spec, nil, nil)
            handlerInstalled = true
        }
        guard hotKey == nil else { return }
        let id = EventHotKeyID(signature: OSType(0x514E_4F54), id: 1) // "QNOT"
        let shortcut = status.shortcut
        let result = RegisterEventHotKey(shortcut.keyCode, shortcut.modifiers, id,
                                         GetApplicationEventTarget(), 0, &hotKey)
        if result != noErr {
            hotKey = nil
            NSLog("Quick capture shortcut \(shortcut.display) unavailable (\(result)); another app may use it.")
        }
        status.unavailable = hotKey == nil
    }

    static var isRegistered: Bool { hotKey != nil }

    private static func unregister(keepStatus: Bool = false) {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        hotKey = nil
        if !keepStatus { status.unavailable = false }
    }
}

/// Launch at Login through the system's login items (System Settings → General → Login Items).
@MainActor
enum LaunchAtLogin {
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }

    /// Returns the resulting state (registration can fail, e.g. when run outside an app bundle).
    @discardableResult
    static func set(_ enabled: Bool) -> Bool {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("Launch at login: \(error.localizedDescription)")
        }
        return isEnabled
    }
}

/// The Mini Jot card (⌥J). Built in AppKit and owned by the app, so it opens whether or not any
/// SwiftUI window is open. It sits in the bottom-right corner of the screen with the pointer
/// (27pt in from the right, 19pt up, as in Figma, kept clear of the Dock); Esc, the close button,
/// clicking elsewhere or saving closes it. An unsent draft is kept for next time.
@MainActor
final class CapturePanel: NSObject, NSWindowDelegate {
    static let shared = CapturePanel()
    var store: NoteStore?
    private var panel: NSPanel?
    private let model = MiniJotModel()

    private static let rightInset: CGFloat = 27
    private static let bottomInset: CGFloat = 19

    private final class KeyablePanel: NSPanel {
        override var canBecomeKey: Bool { true }
    }

    func toggle() {
        if let panel, panel.isVisible { close() } else { show() }
    }

    func show() {
        guard let store else { return }
        let host = NSHostingView(rootView: MiniJotView(model: model).environment(store))
        host.sizingOptions = []
        host.frame = NSRect(origin: .zero, size: MiniJotView.size)

        let panel = panel ?? {
            let p = KeyablePanel(contentRect: host.frame, styleMask: [.borderless, .nonactivatingPanel],
                                 backing: .buffered, defer: false)
            p.level = .floating
            p.isFloatingPanel = true
            p.backgroundColor = .clear
            p.isOpaque = false
            p.hasShadow = true
            p.hidesOnDeactivate = false
            // On every Space and over full-screen apps; not part of ⌘` window cycling.
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
            p.delegate = self
            self.panel = p
            return p
        }()
        panel.contentView = host

        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        if let visible = screen?.visibleFrame {
            let size = MiniJotView.size
            panel.setFrame(NSRect(x: visible.maxX - Self.rightInset - size.width,
                                  y: visible.minY + Self.bottomInset,
                                  width: size.width, height: size.height), display: true)
        }
        model.shown = false
        // Takes the keyboard without bringing Jot forward: the app you're in stays active (no jump
        // out of a full-screen app or to another Space) and gets focus back when the card closes.
        panel.makeKeyAndOrderFront(nil)
        withAnimation(Motion.easeOut(0.24)) { model.shown = true }
    }

    func close() {
        guard let panel, panel.isVisible else { return }
        model.shown = false
        panel.orderOut(nil)
        panel.contentView = nil
    }

    func windowDidResignKey(_ notification: Notification) { close() }
}

/// Opens the main window from places outside a SwiftUI scene (the capture panel). Holds the
/// `openWindow` action from whichever SwiftUI view saw it last; falls back to a reopen request,
/// which makes SwiftUI show the main window again.
@MainActor
enum MainWindow {
    static var openAction: OpenWindowAction?

    static func show() {
        NSApp.activate()
        if let window = NSApp.windows.first(where: { $0.identifier?.rawValue.hasPrefix("main") == true }) {
            window.makeKeyAndOrderFront(nil)
        } else if let openAction {
            openAction(id: "main")
        } else {
            NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: .init())
        }
    }
}

