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

enum Theme {
    static let ink = Color.white
    static let inkSecondary = Color.white.opacity(0.66)
    static let inkTertiary = Color.white.opacity(0.46)
    static let hairline = Color.white.opacity(0.34)
}

enum Palette {
    /// Sky → lavender → peach, like late-afternoon light through frosted glass.
    static let mesh: [Color] = [
        Color(hex: 0x3B8EDB), Color(hex: 0x62A9EA), Color(hex: 0xB9C0EE),
        Color(hex: 0x4C88D0), Color(hex: 0x93A6DC), Color(hex: 0xB8B4E2),
        Color(hex: 0x7D86CA), Color(hex: 0xC6A4BC), Color(hex: 0xE2B2A8),
    ]

    static let avatars: [(Color, Color)] = [
        (Color(hex: 0xF6D2CC), Color(hex: 0xD9A0B4)), // peach rose
        (Color(hex: 0xDCD8F7), Color(hex: 0x9F9BDE)), // lavender
        (Color(hex: 0xCFE7FB), Color(hex: 0x76AEE6)), // sky
        (Color(hex: 0xF5D3E4), Color(hex: 0xC98FC0)), // orchid
        (Color(hex: 0xD4F1EA), Color(hex: 0x82C2C8)), // mint
        (Color(hex: 0xF7E6CC), Color(hex: 0xDDAE8E)), // sand
    ]
}

// MARK: - Background

struct AuroraBackground: View {
    var animated = true

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 24, paused: !animated)) { ctx in
            let t = animated ? ctx.date.timeIntervalSinceReferenceDate : 0
            MeshGradient(width: 3, height: 3, points: Self.points(t), colors: Palette.mesh)
        }
        .overlay(GrainOverlay())
    }

    static func points(_ t: Double) -> [SIMD2<Float>] {
        let s = Float(sin(t * 0.17)), c = Float(cos(t * 0.11)), s2 = Float(sin(t * 0.07 + 1))
        return [
            [0, 0], [0.5 + 0.10 * s, 0], [1, 0],
            [0, 0.5 + 0.12 * c], [0.45 + 0.14 * c, 0.5 + 0.12 * s2], [1, 0.5 - 0.10 * s],
            [0, 1], [0.55 - 0.12 * s2, 1], [1, 1],
        ]
    }
}

/// Film-grain noise, tiled. Gives the gradient the matte, printed feel of the reference.
struct GrainOverlay: View {
    var opacity = 0.09

    var body: some View {
        Image(nsImage: Self.noise)
            .resizable(resizingMode: .tile)
            .opacity(opacity)
            .blendMode(.overlay)
            .allowsHitTesting(false)
    }

    static let noise: NSImage = {
        let size = 220
        var bytes = [UInt8](repeating: 255, count: size * size * 4)
        for i in stride(from: 0, to: bytes.count, by: 4) {
            let v = UInt8.random(in: 0...255)
            bytes[i] = v; bytes[i + 1] = v; bytes[i + 2] = v
        }
        let provider = CGDataProvider(data: Data(bytes) as CFData)!
        let cg = CGImage(
            width: size, height: size, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: size * 4,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent
        )!
        return NSImage(cgImage: cg, size: NSSize(width: size / 2, height: size / 2))
    }()
}

// MARK: - Glass

extension View {
    /// Frosted pill / circle / card: translucent white fill with a light-catching rim.
    func glass<S: InsettableShape>(_ shape: S, fill: Double = 0.12) -> some View {
        background(shape.fill(Color.white.opacity(fill)))
            .overlay(
                shape.strokeBorder(
                    LinearGradient(
                        colors: [.white.opacity(0.55), .white.opacity(0.18)],
                        startPoint: .top, endPoint: .bottom
                    ),
                    lineWidth: 1
                )
            )
    }

    func hairline(_ edge: Alignment) -> some View {
        overlay(alignment: edge) { Theme.hairline.frame(height: 1) }
    }
}

struct GlassButtonStyle: ButtonStyle {
    enum Shape { case circle, capsule }
    var shape: Shape = .capsule
    var size: CGFloat = 44

    func makeBody(configuration: Configuration) -> some View {
        GlassButtonBody(configuration: configuration, shape: shape, size: size)
    }
}

private struct GlassButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let shape: GlassButtonStyle.Shape
    let size: CGFloat
    @State private var hovering = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        let fill = configuration.isPressed ? 0.26 : (hovering ? 0.19 : 0.12)
        Group {
            switch shape {
            case .circle:
                configuration.label
                    .font(.system(size: size * 0.36, weight: .medium))
                    .frame(width: size, height: size)
                    .glass(Circle(), fill: fill)
            case .capsule:
                configuration.label
                    .font(.system(size: size * 0.36, weight: .regular))
                    .padding(.horizontal, size * 0.55)
                    .frame(height: size)
                    .glass(Capsule(), fill: fill)
            }
        }
        .foregroundStyle(.white)
        .opacity(isEnabled ? 1 : 0.45)
        .contentShape(Rectangle())
        .scaleEffect(configuration.isPressed ? 0.96 : 1)
        .animation(.easeOut(duration: 0.16), value: hovering)
        .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
        .onHover { hovering = $0 }
    }
}

// MARK: - Orb mark

/// Line-art orb: a circle, a wobbling inner outline, and petals curling out from the centre.
struct OrbMark: View {
    var lineWidth: CGFloat = 1.5
    var fill: Double = 0.16
    var animated = true

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !animated)) { ctx in
            OrbCanvas(t: animated ? ctx.date.timeIntervalSinceReferenceDate : 2, lineWidth: lineWidth, fill: fill)
        }
    }
}

struct OrbCanvas: View {
    var t: Double
    var lineWidth: CGFloat
    var fill: Double

    var body: some View {
        Canvas { g, size in
            let r = min(size.width, size.height) / 2 - lineWidth
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            let style = StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round)

            let circle = Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
            g.fill(circle, with: .color(.white.opacity(fill)))

            var blob = Path()
            let steps = 160
            for i in 0...steps {
                let th: Double = Double(i) / Double(steps) * 2 * .pi
                let w1: Double = 0.065 * sin(5 * th + t * 0.5)
                let w2: Double = 0.025 * sin(3 * th - t * 0.8)
                let rr: CGFloat = r * CGFloat(min(1, 0.915 + w1 + w2))
                let p = CGPoint(x: c.x + rr * CGFloat(cos(th)), y: c.y + rr * CGFloat(sin(th)))
                i == 0 ? blob.move(to: p) : blob.addLine(to: p)
            }
            blob.closeSubpath()
            g.fill(blob, with: .color(.white.opacity(fill * 0.7)))

            var petals = Path()
            let spin = t * 0.12
            for k in 0..<5 {
                let a: Double = Double(k) / 5 * 2 * .pi + spin
                let bend: Double = 0.62 + 0.12 * sin(t * 0.6 + Double(k) * 1.3)
                let reach: CGFloat = r * CGFloat(0.93 + 0.05 * sin(t * 0.4 + Double(k)))
                let inner: CGFloat = r * 0.62
                let end = CGPoint(x: c.x + reach * CGFloat(cos(a)), y: c.y + reach * CGFloat(sin(a)))
                let ctrl = CGPoint(x: c.x + inner * CGFloat(cos(a + bend)), y: c.y + inner * CGFloat(sin(a + bend)))
                petals.move(to: c)
                petals.addQuadCurve(to: end, control: ctrl)
            }

            g.stroke(blob, with: .color(.white.opacity(0.95)), style: style)
            g.stroke(petals, with: .color(.white.opacity(0.95)), style: style)
            g.stroke(circle, with: .color(.white), style: style)
        }
    }
}

// MARK: - Avatar

struct NoteAvatar: View {
    let note: Note
    var size: CGFloat = 36

    var body: some View {
        let pair = Palette.avatars[note.tint % Palette.avatars.count]
        Circle()
            .fill(LinearGradient(colors: [pair.0, pair.1], startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(Circle().strokeBorder(.white.opacity(0.7), lineWidth: 1))
            .overlay(
                Text(note.initial)
                    .font(.system(size: size * 0.42, weight: .regular))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.12), radius: 1, y: 0.5)
            )
            .frame(width: size, height: size)
    }
}

// MARK: - App icon

struct AppIconView: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 186, style: .continuous)
                .fill(MeshGradient(width: 3, height: 3, points: AuroraBackground.points(4), colors: Palette.mesh))
                .overlay(
                    RoundedRectangle(cornerRadius: 186, style: .continuous)
                        .strokeBorder(.white.opacity(0.35), lineWidth: 4)
                )
            OrbCanvas(t: 2, lineWidth: 18, fill: 0.16)
                .frame(width: 540, height: 540)
        }
        .frame(width: 824, height: 824)
        .shadow(color: .black.opacity(0.25), radius: 20, y: 10)
        .frame(width: 1024, height: 1024)
    }
}

@MainActor
enum IconRenderer {
    static func render(to path: String) {
        let renderer = ImageRenderer(content: AppIconView())
        renderer.scale = 1
        guard let cg = renderer.cgImage,
              let png = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])
        else {
            FileHandle.standardError.write("icon render failed\n".data(using: .utf8)!)
            exit(1)
        }
        try? png.write(to: URL(fileURLWithPath: path))
    }
}

@MainActor
enum Snapshot {
    static func render(to path: String) {
        _ = NSApplication.shared
        let size = NSSize(width: 1040, height: 700)
        let store = NoteStore()
        let host = NSHostingView(rootView: ContentView().environment(store))
        host.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = host
        window.appearance = NSAppearance(named: .darkAqua)
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(1.0))
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { exit(1) }
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}
