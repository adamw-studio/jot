import AppKit
import SwiftUI

/// Shown each time the app opens (Figma "Note Modal" 11-624): the window is a light 20% wash
/// over the desktop, the app icon sits in the middle, and the name and year sit in the bottom
/// corners. It holds briefly, then fades into the notes.
struct LaunchScreen: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false

    private static let year = String(Calendar.current.component(.year, from: .now))

    var body: some View {
        ZStack {
            Color(red: 230 / 255, green: 230 / 255, blue: 230 / 255, opacity: 0.2)   // ✦/bg/default/tertiary

            Image(nsImage: AppIconArt.image(dark: colorScheme == .dark))
                .resizable()
                .interpolation(.high)
                .frame(width: 66, height: 66)
                // Seen once per launch, so it can afford a little delight: the icon settles in
                // from slightly small and soft. Reduce Motion keeps only the fade.
                .scaleEffect(appeared || reduceMotion ? 1 : 0.92)
                .blur(radius: appeared || reduceMotion ? 0 : 4)
                .opacity(appeared ? 1 : 0)

            VStack {
                Spacer()
                HStack {
                    Text("Jot")
                    Spacer()
                    Text(Self.year)
                }
                .font(.bodyStrong)
                .foregroundStyle(.white)   // ✦/text/default/inverse
                .frame(height: 22)
                .padding(.leading, 27)
                .padding(.trailing, 29)
                .padding(.bottom, 6)
            }
        }
        .ignoresSafeArea()
        .onAppear {
            withAnimation(Motion.easeOut(0.6)) { appeared = true }
        }
    }
}

/// The app icon art (Figma SVGs, bundled with the app), for drawing inside the app.
@MainActor
enum AppIconArt {
    private static var cache: [Bool: NSImage] = [:]

    static func image(dark: Bool) -> NSImage {
        if let image = cache[dark] { return image }
        let name = dark ? "AppIcon-Dark" : "AppIcon"
        let image = Bundle.main.url(forResource: name, withExtension: "svg").flatMap { NSImage(contentsOf: $0) }
            ?? NSApp.applicationIconImage
            ?? NSImage()
        cache[dark] = image
        return image
    }
}

/// The main window's content: the launch screen first (once per app launch), then the notes.
struct MainWindowRoot: View {
    /// Once per launch: reopening the window later goes straight to the notes.
    @MainActor private static var hasShownLaunchScreen = false
    @State private var showingLaunchScreen = !MainWindowRoot.hasShownLaunchScreen

    var body: some View {
        ZStack {
            ContentView()
                .opacity(showingLaunchScreen ? 0 : 1)
            if showingLaunchScreen {
                LaunchScreen()
                    .transition(.opacity)
            }
        }
        // Lets the launch screen show the desktop through the window (the notes view is opaque).
        .background(TransparentWindow())
        .task {
            guard showingLaunchScreen else { return }
            Self.hasShownLaunchScreen = true
            try? await Task.sleep(for: .seconds(1.3))
            withAnimation(Motion.easeOut(0.35)) { showingLaunchScreen = false }
        }
    }
}

/// Makes the hosting window non-opaque with a clear background.
private struct TransparentWindow: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { Hook() }
    func updateNSView(_ nsView: NSView, context: Context) {}

    final class Hook: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            window.isOpaque = false
            window.backgroundColor = .clear
        }
    }
}
