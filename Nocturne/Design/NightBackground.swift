import SwiftUI

/// Midnight-to-ink gradient with drifting aurora glows, a faint frost texture and sparse snowfall.
struct NightBackground: View {
    @Environment(\.nocturneTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var showsSnow = true

    var body: some View {
        ZStack {
            LinearGradient(colors: [theme.backgroundTop, theme.backgroundBottom], startPoint: .top, endPoint: .bottom)

            AuroraLayer(primary: theme.auroraPrimary, secondary: theme.auroraSecondary, animated: !reduceMotion)

            if theme.isWinter {
                FrostTexture()
                    .opacity(0.5)
                if showsSnow {
                    SnowfallView(animated: !reduceMotion)
                }
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

private struct AuroraLayer: View {
    let primary: Color
    let secondary: Color
    let animated: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 15, paused: !animated)) { context in
            let t = animated ? context.date.timeIntervalSinceReferenceDate : 0
            GeometryReader { proxy in
                let size = proxy.size
                ZStack {
                    Ellipse()
                        .fill(RadialGradient(colors: [primary.opacity(0.38), .clear], center: .center, startRadius: 0, endRadius: size.width * 0.6))
                        .frame(width: size.width * 1.3, height: size.height * 0.45)
                        .rotationEffect(.degrees(-18 + sin(t / 23) * 6))
                        .offset(x: -size.width * 0.25 + sin(t / 31) * 30, y: -size.height * 0.32 + cos(t / 27) * 20)
                    Ellipse()
                        .fill(RadialGradient(colors: [secondary.opacity(0.32), .clear], center: .center, startRadius: 0, endRadius: size.width * 0.55))
                        .frame(width: size.width * 1.2, height: size.height * 0.4)
                        .rotationEffect(.degrees(14 + cos(t / 29) * 5))
                        .offset(x: size.width * 0.3 + cos(t / 37) * 26, y: -size.height * 0.18 + sin(t / 33) * 18)
                }
                .frame(width: size.width, height: size.height)
                .blur(radius: 50)
            }
        }
    }
}

/// Sparse, slow, blurred snowfall: about 40 particles at low opacity.
struct SnowfallView: View {
    var animated: Bool
    var particleCount = 40

    private struct Flake {
        let x: Double
        let y: Double
        let radius: Double
        let speed: Double
        let sway: Double
        let phase: Double
        let opacity: Double
    }

    private let flakes: [Flake]

    init(animated: Bool, particleCount: Int = 40) {
        self.animated = animated
        self.particleCount = particleCount
        var rng = SeededGenerator(seed: 2026)
        flakes = (0..<particleCount).map { _ in
            Flake(
                x: Double.random(in: 0...1, using: &rng),
                y: Double.random(in: 0...1, using: &rng),
                radius: Double.random(in: 0.8...2.4, using: &rng),
                speed: Double.random(in: 6...16, using: &rng),     // points per second: very slow
                sway: Double.random(in: 0.1...0.35, using: &rng),
                phase: Double.random(in: 0...(2 * .pi), using: &rng),
                opacity: Double.random(in: 0.12...0.34, using: &rng)
            )
        }
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !animated)) { context in
            let t = animated ? context.date.timeIntervalSinceReferenceDate : 0
            Canvas { canvas, size in
                let height = size.height + 20
                for flake in flakes {
                    let y = (flake.y * height + t * flake.speed).truncatingRemainder(dividingBy: height) - 10
                    let x = flake.x * size.width + sin(t * flake.sway + flake.phase) * 14
                    let rect = CGRect(x: x - flake.radius, y: y - flake.radius, width: flake.radius * 2, height: flake.radius * 2)
                    canvas.fill(Path(ellipseIn: rect), with: .color(Palette.silver.opacity(flake.opacity)))
                }
            }
        }
        .blur(radius: 1.2)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Faint frosted-window texture: fine crystalline strokes gathered near the edges.
struct FrostTexture: View {
    var body: some View {
        Canvas { canvas, size in
            var rng = SeededGenerator(seed: 1225)
            for _ in 0..<140 {
                // Bias positions towards the edges, like frost on a window pane.
                let edge = Int.random(in: 0...3, using: &rng)
                let depth = pow(Double.random(in: 0...1, using: &rng), 2.5) * 0.22
                let along = Double.random(in: 0...1, using: &rng)
                let point: CGPoint
                switch edge {
                case 0: point = CGPoint(x: along * size.width, y: depth * size.height)
                case 1: point = CGPoint(x: along * size.width, y: (1 - depth) * size.height)
                case 2: point = CGPoint(x: depth * size.width, y: along * size.height)
                default: point = CGPoint(x: (1 - depth) * size.width, y: along * size.height)
                }
                let length = Double.random(in: 4...16, using: &rng)
                let angle = Double.random(in: 0...(2 * .pi), using: &rng)
                var path = Path()
                for arm in 0..<3 {
                    let a = angle + Double(arm) * .pi / 3
                    path.move(to: CGPoint(x: point.x - cos(a) * length / 2, y: point.y - sin(a) * length / 2))
                    path.addLine(to: CGPoint(x: point.x + cos(a) * length / 2, y: point.y + sin(a) * length / 2))
                }
                canvas.stroke(path, with: .color(Palette.silver.opacity(0.05)), lineWidth: 0.6)
            }
        }
        .blur(radius: 0.4)
        .allowsHitTesting(false)
    }
}

#Preview("Background") {
    NightBackground()
}
