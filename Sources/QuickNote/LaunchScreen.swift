import AppKit
import SwiftUI

/// Shown each time the app opens (Figma "Note Modal": dark 28-1645, light 28-1767): a flat
/// secondary background with a faint scribble drawn across it, the app icon in the middle, and the
/// name and credit in the bottom corners. The scribble draws itself in from top to bottom, then
/// the screen fades into the notes.
struct LaunchScreen: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false
    @State private var drawn: CGFloat = 0

    /// How long the scribble takes to draw; MainWindowRoot holds the screen until it's done.
    static let drawDuration: Double = 2.4

    private static let year = String(Calendar.current.component(.year, from: .now))

    var body: some View {
        let dark = colorScheme == .dark
        ZStack {
            Tokens.launchBg

            LaunchPattern(dark: dark, progress: reduceMotion ? 1 : drawn)

            Image(nsImage: AppIconArt.image(dark: dark))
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
                    Text("@AdamWeber / \(Self.year)")
                }
                .font(.bodyRegular)
                .foregroundStyle(Tokens.text)   // ✦/text/default/default
                .frame(height: 22)
                .padding(.leading, 27)
                .padding(.trailing, 29)
                .padding(.bottom, 6)
            }
        }
        .ignoresSafeArea()
        .onAppear {
            withAnimation(Motion.easeOut(0.6)) { appeared = true }
            withAnimation(.easeInOut(duration: Self.drawDuration)) { drawn = 1 }
        }
    }
}

/// The launch scribble (Figma "Vector 3 (Stroke)" 28-1768): an outlined pen stroke, rotated 120°
/// and sitting a little below centre. `progress` reveals it from the top down behind a soft edge,
/// so it reads as being drawn in rather than wiped on.
private struct LaunchPattern: View {
    let dark: Bool
    let progress: CGFloat

    /// The art's size and placement in the 1040×690 Figma frame.
    private static let size = CGSize(width: 913.722, height: 820.639)
    private static let offset = CGSize(width: -0.22, height: 95.81)
    /// Height of the soft leading edge of the reveal (the "pen tip").
    private static let feather: CGFloat = 140

    var body: some View {
        Image(nsImage: LaunchPatternArt.image(dark: dark))
            .resizable()
            .frame(width: Self.size.width, height: Self.size.height)
            .rotationEffect(.degrees(120))
            .offset(Self.offset)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .mask {
                GeometryReader { proxy in
                    let travel = proxy.size.height + Self.feather
                    let solid = max(0, progress * travel - Self.feather)
                    VStack(spacing: 0) {
                        Rectangle().frame(height: solid)
                        LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                            .frame(height: Self.feather)
                        Spacer(minLength: 0)
                    }
                    .offset(y: progress == 0 ? -Self.feather : 0)
                }
            }
            .clipped()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// The launch scribble art (Figma SVGs, bundled with the app).
@MainActor
private enum LaunchPatternArt {
    private static var cache: [Bool: NSImage] = [:]

    static func image(dark: Bool) -> NSImage {
        if let image = cache[dark] { return image }
        let name = dark ? "LaunchPattern-Dark" : "LaunchPattern"
        let image = Bundle.main.url(forResource: name, withExtension: "svg").flatMap { NSImage(contentsOf: $0) } ?? NSImage()
        cache[dark] = image
        return image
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
        // A clear window background, so the rounded content defines the window shape.
        .background(TransparentWindow())
        .task {
            guard showingLaunchScreen else { return }
            Self.hasShownLaunchScreen = true
            // Long enough for the scribble to finish drawing in, plus a beat to take it in.
            try? await Task.sleep(for: .seconds(LaunchScreen.drawDuration + 0.4))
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
