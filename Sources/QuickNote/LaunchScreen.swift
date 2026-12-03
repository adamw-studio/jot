import AppKit
import SwiftUI

/// Shown each time the app opens (Figma "Note Modal": dark 28-1645, light 28-1767): a flat
/// secondary background with a faint scribble drawn across it, the app icon in the middle, and the
/// name and credit in the bottom corners. The scribble draws itself in like a pen, then the
/// screen fades into the notes.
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
            // A pen gets going quickly and slows into its last stroke.
            withAnimation(.timingCurve(0.35, 0, 0.25, 1, duration: Self.drawDuration)) { drawn = 1 }
        }
    }
}

/// The launch scribble (Figma "Vector 3 (Stroke)" 28-1768): an outlined pen stroke, rotated 120°
/// and sitting a little below centre. `progress` draws it in like a pen: a thick round-capped line
/// following the scribble's centre line is trimmed from 0 to `progress` and used as a mask, so the
/// art appears stroke by stroke along the path it was drawn, starting at the top of the screen.
private struct LaunchPattern: View {
    let dark: Bool
    let progress: CGFloat

    /// The art's placement in the 1040×690 Figma frame.
    private static let offset = CGSize(width: -0.22, height: 95.81)
    /// How strongly the scribble shows. Figma has it at 2%; a touch more so it reads on screen.
    private static let opacity: Double = 0.035

    var body: some View {
        Image(nsImage: LaunchPatternArt.image(dark: dark))
            .resizable()
            .frame(width: ScribblePen.artSize.width, height: ScribblePen.artSize.height)
            .mask {
                ScribblePen()
                    .trim(from: 0, to: progress)
                    .stroke(style: StrokeStyle(lineWidth: ScribblePen.width, lineCap: .round, lineJoin: .round))
                    .blur(radius: 6)   // a soft nib rather than a hard-edged reveal
            }
            .opacity(Self.opacity)
            .rotationEffect(.degrees(120))
            .offset(Self.offset)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// The centre line of the launch scribble, traced from the Figma outline (in the art's own
/// 913.722×820.639 space, before rotation) in the order a pen would draw it. Stroked at `width`
/// it covers the whole outlined shape, so trimming it reveals the art one stroke at a time.
private struct ScribblePen: Shape {
    static let artSize = CGSize(width: 913.722, height: 820.639)
    /// A little wider than the scribble's ~125pt stroke, so the finished mask covers it fully.
    static let width: CGFloat = 160

    private static let raw: [(CGFloat, CGFloat)] = [
        (70, 720), (75, 560), (95, 380), (130, 230), (175, 110), (225, 70),
        (265, 140), (262, 330), (255, 520), (265, 680), (290, 760),
        (350, 680), (420, 500), (470, 330), (520, 190), (575, 120),
        (605, 200), (595, 420), (600, 590), (640, 680),
        (690, 620), (735, 450), (775, 310), (815, 275),
        (855, 340), (870, 450), (860, 540),
    ]
    private static let points: [CGPoint] = raw.map { CGPoint(x: $0.0, y: $0.1) }

    func path(in rect: CGRect) -> Path {
        let sx = rect.width / Self.artSize.width, sy = rect.height / Self.artSize.height
        let p = Self.points.map { CGPoint(x: rect.minX + $0.x * sx, y: rect.minY + $0.y * sy) }
        // Smooth through the points: each point is the control for a curve between midpoints.
        var path = Path()
        path.move(to: p[0])
        for i in 1..<p.count - 1 {
            path.addQuadCurve(to: CGPoint(x: (p[i].x + p[i + 1].x) / 2, y: (p[i].y + p[i + 1].y) / 2), control: p[i])
        }
        path.addLine(to: p[p.count - 1])
        return path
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
