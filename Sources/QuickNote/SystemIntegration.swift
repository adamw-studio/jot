import AppKit
import Carbon.HIToolbox
import ServiceManagement
import SwiftUI

/// System-wide ⌃⌥N: opens the quick-capture panel from any app. Uses the Carbon hot-key API,
/// which needs no Accessibility permission.
@MainActor
enum GlobalHotKey {
    static let storageKey = "captureShortcutEnabled"
    static let display = "⌃⌥N"

    /// What the shortcut does; set by the menu bar item, which has access to `openWindow`.
    static var action: (() -> Void)?

    private static var hotKey: EventHotKeyRef?
    private static var handlerInstalled = false

    static func setEnabled(_ enabled: Bool) {
        enabled ? register() : unregister()
    }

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
        let status = RegisterEventHotKey(UInt32(kVK_ANSI_N), UInt32(controlKey | optionKey), id,
                                         GetApplicationEventTarget(), 0, &hotKey)
        if status != noErr { NSLog("Quick capture shortcut \(display) unavailable (\(status)); another app may use it.") }
    }

    static var isRegistered: Bool { hotKey != nil }

    private static func unregister() {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        hotKey = nil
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

/// The floating quick-capture panel (⌃⌥N). Built in AppKit and owned by the app, so it opens
/// whether or not any SwiftUI window is open. Spotlight-like: centred near the top of the
/// screen; Esc, clicking elsewhere or saving closes it; it starts empty each time.
@MainActor
final class CapturePanel: NSObject, NSWindowDelegate {
    static let shared = CapturePanel()
    var store: NoteStore?
    private var panel: NSPanel?

    private final class KeyablePanel: NSPanel {
        override var canBecomeKey: Bool { true }
    }

    func toggle() {
        if let panel, panel.isVisible { close() } else { show() }
    }

    func show() {
        guard let store else { return }
        let root = QuickCaptureView(presentation: .panel)
            .environment(store)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        let host = NSHostingView(rootView: root)
        host.frame = NSRect(origin: .zero, size: host.fittingSize)

        let panel = panel ?? {
            let p = KeyablePanel(contentRect: host.frame, styleMask: [.borderless, .nonactivatingPanel],
                                 backing: .buffered, defer: false)
            p.level = .floating
            p.isFloatingPanel = true
            p.backgroundColor = .clear
            p.isOpaque = false
            p.hasShadow = true
            p.isMovableByWindowBackground = true
            p.hidesOnDeactivate = false
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            p.delegate = self
            self.panel = p
            return p
        }()
        panel.contentView = host
        panel.setContentSize(host.fittingSize)

        // Centred horizontally, a fifth of the way down the screen with the pointer: where Spotlight sits.
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        if let visible = screen?.visibleFrame {
            let size = panel.frame.size
            panel.setFrameOrigin(NSPoint(x: visible.midX - size.width / 2,
                                         y: visible.maxY - visible.height * 0.2 - size.height))
        }
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
    }

    func close() {
        panel?.orderOut(nil)
        panel?.contentView = nil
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

