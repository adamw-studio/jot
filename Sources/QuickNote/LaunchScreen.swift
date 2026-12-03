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

/// The launch scribble (Figma "Vector 3 (Stroke)" 28-1761): an outlined pen stroke, rotated 120°
/// and sitting a little below centre, faint on the background. `progress` draws it in like a pen.
private struct LaunchPattern: View {
    let dark: Bool
    let progress: CGFloat

    /// The art's placement in the 1040×690 Figma frame.
    private static let offset = CGSize(width: -0.22, height: 95.81)
    /// How strongly the scribble shows. Figma has it at 2%; a touch more so it reads on screen.
    private static let opacity: Double = 0.035

    /// Figma's fills along the art's height. Dark: the light ink gradient. Light: the dark ink
    /// gradient over the light one, pre-composited into one fill.
    private var ink: LinearGradient {
        let size = ScribbleInk.artSize
        let top = UnitPoint(x: 0.5, y: 90.95 / size.height), bottom = UnitPoint(x: 0.5, y: 766.9 / size.height)
        return dark
            ? LinearGradient(stops: [.init(color: .white.opacity(0.83), location: 0),
                                     .init(color: Color(white: 0.96).opacity(0.9), location: 0.495),
                                     .init(color: Color(white: 0.83), location: 1)], startPoint: top, endPoint: bottom)
            : LinearGradient(colors: [Color(white: 0.04), Color(white: 0.14)], startPoint: top, endPoint: bottom)
    }

    var body: some View {
        ScribbleInk(progress: progress)
            .fill(ink)
            .frame(width: ScribbleInk.artSize.width, height: ScribbleInk.artSize.height)
            .opacity(Self.opacity)
            .rotationEffect(.degrees(120))
            .offset(Self.offset)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// The scribble's outline, drawn up to `progress` along the pen's path. Every outline point knows
/// how far along the pen it lies (`LaunchScribbleData`), so the drawn part is exactly the outline
/// up to the pen, closed by a rounded nib across the stroke, and clipped to the outline: nothing
/// ahead of the pen, or on a neighbouring stroke, shows early.
private struct ScribbleInk: Shape {
    static let artSize = CGSize(width: 913.722, height: 820.639)
    var progress: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    private struct Side {
        let points: [CGPoint]
        let along: [CGFloat]

        init(_ flat: [CGFloat]) {
            var points: [CGPoint] = [], along: [CGFloat] = []
            for i in stride(from: 0, to: flat.count - 2, by: 3) {
                points.append(CGPoint(x: flat[i], y: flat[i + 1]))
                along.append(flat[i + 2])
            }
            self.points = points
            self.along = along
        }

        /// The last point at or before `t`, and the exact point at `t` between it and the next.
        func front(_ t: CGFloat) -> (index: Int, point: CGPoint) {
            var k = 0
            while k + 1 < along.count, along[k + 1] <= t { k += 1 }
            guard k + 1 < along.count, along[k + 1] > along[k] else { return (k, points[k]) }
            let f = (t - along[k]) / (along[k + 1] - along[k]), a = points[k], b = points[k + 1]
            return (k, CGPoint(x: a.x + (b.x - a.x) * f, y: a.y + (b.y - a.y) * f))
        }
    }

    private static let sideA = Side(LaunchScribbleData.sideA)
    private static let sideB = Side(LaunchScribbleData.sideB)

    private static let outline: Path = {
        var path = Path()
        path.addLines(sideA.points + sideB.points.reversed())
        path.closeSubpath()
        return path
    }()

    func path(in rect: CGRect) -> Path {
        let t = min(max(progress, 0), 1)
        let scale = CGAffineTransform(translationX: rect.minX, y: rect.minY)
            .scaledBy(x: rect.width / Self.artSize.width, y: rect.height / Self.artSize.height)
        if t >= 1 { return Self.outline.applying(scale) }
        guard t > 0 else { return Path() }

        let a = Self.sideA, b = Self.sideB
        let (ka, fa) = a.front(t), (kb, fb) = b.front(t)
        var drawn = Path()
        drawn.move(to: a.points[0])
        drawn.addLines(Array(a.points[0...ka]) + [fa])
        // The nib: a rounded front bulging forward, away from what's already drawn.
        let mid = CGPoint(x: (fa.x + fb.x) / 2, y: (fa.y + fb.y) / 2)
        let chord = hypot(fb.x - fa.x, fb.y - fa.y)
        if chord > 0.5 {
            var n = CGPoint(x: -(fb.y - fa.y) / chord, y: (fb.x - fa.x) / chord)
            let behind = a.points[max(ka - 10, 0)]
            if (behind.x - mid.x) * n.x + (behind.y - mid.y) * n.y > 0 { n = CGPoint(x: -n.x, y: -n.y) }
            let r = chord / 2 * 0.8
            drawn.addCurve(to: fb, control1: CGPoint(x: fa.x + n.x * r, y: fa.y + n.y * r),
                           control2: CGPoint(x: fb.x + n.x * r, y: fb.y + n.y * r))
        }
        drawn.addLines([fb] + Array(b.points[0...kb]).reversed())
        drawn.closeSubpath()
        return Self.outline.intersection(drawn).applying(scale)
    }
}

/// The launch screen's icon: the app icon art cleaned up for drawing at 66pt (one tile fill and
/// the scribble alone, see Assets/LaunchIcon*.svg), so no layer edges show as a rim or specks.
@MainActor
enum AppIconArt {
    private static var cache: [Bool: NSImage] = [:]

    static func image(dark: Bool) -> NSImage {
        if let image = cache[dark] { return image }
        let name = dark ? "LaunchIcon-Dark" : "LaunchIcon"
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
