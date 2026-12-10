import SwiftUI

/// Bar waveform that highlights the played portion.
struct WaveformView: View {
    let samples: [Float]
    var progress: Double = 0
    var tint: Color = Palette.gold

    var body: some View {
        Canvas { canvas, size in
            let bars = samples.isEmpty ? Array(repeating: Float(0.15), count: 40) : samples
            let step = size.width / CGFloat(bars.count)
            let barWidth = max(step * 0.55, 1.5)
            for (index, value) in bars.enumerated() {
                let height = max(CGFloat(value) * size.height, 2)
                let rect = CGRect(x: CGFloat(index) * step + (step - barWidth) / 2,
                                  y: (size.height - height) / 2, width: barWidth, height: height)
                let played = Double(index) / Double(bars.count) < progress
                canvas.fill(Path(roundedRect: rect, cornerRadius: barWidth / 2),
                            with: .color(played ? tint : Palette.silver.opacity(0.35)))
            }
        }
        .accessibilityHidden(true)
    }
}

/// A tiny, discreet garland of soft warm lights. Used only on the onboarding screen.
struct GarlandView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var bulbCount = 11

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 20, paused: reduceMotion)) { context in
            let t = reduceMotion ? 0 : context.date.timeIntervalSinceReferenceDate
            Canvas { canvas, size in
                let sag = size.height * 0.7
                func point(_ x: CGFloat) -> CGPoint {
                    let u = x / size.width
                    return CGPoint(x: x, y: 6 + sag * 4 * u * (1 - u))
                }
                var wire = Path()
                wire.move(to: point(0))
                for x in stride(from: 0, through: size.width, by: 4) { wire.addLine(to: point(x)) }
                canvas.stroke(wire, with: .color(Palette.silver.opacity(0.22)), lineWidth: 0.8)

                for i in 0..<bulbCount {
                    let x = size.width * (CGFloat(i) + 0.5) / CGFloat(bulbCount)
                    let p = point(x)
                    let twinkle = 0.65 + 0.35 * sin(t * 0.9 + Double(i) * 1.7)
                    let glowRect = CGRect(x: p.x - 9, y: p.y - 5, width: 18, height: 18)
                    canvas.fill(Path(ellipseIn: glowRect), with: .color(Palette.gold.opacity(0.18 * twinkle)))
                    let bulb = CGRect(x: p.x - 2.6, y: p.y + 1.4, width: 5.2, height: 5.2)
                    canvas.fill(Path(ellipseIn: bulb), with: .color(Color(red: 1, green: 0.86, blue: 0.62).opacity(twinkle)))
                }
            }
            .blur(radius: 0.3)
        }
        .frame(height: 44)
        .accessibilityHidden(true)
    }
}

/// A slow breathing glow for the bedside screen.
struct BreathingOrb: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var inhale = false

    var body: some View {
        Circle()
            .fill(RadialGradient(colors: [Palette.gold.opacity(0.10), Palette.violet.opacity(0.04), .clear],
                                 center: .center, startRadius: 4, endRadius: 150))
            .frame(width: 300, height: 300)
            .scaleEffect(inhale ? 1.0 : 0.82)
            .opacity(inhale ? 1 : 0.6)
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeInOut(duration: 5.5).repeatForever(autoreverses: true)) { inhale = true }
            }
            .accessibilityHidden(true)
    }
}

/// A small four-point sparkle used on chart peaks.
struct SparkleMark: View {
    var size: CGFloat = 9
    var body: some View {
        Image(systemName: "sparkle")
            .font(.system(size: size, weight: .light))
            .foregroundStyle(Palette.gold)
            .shadow(color: Palette.gold.opacity(0.7), radius: 3)
            .accessibilityHidden(true)
    }
}
