import SwiftUI
import UIKit

/// Bedside mode: nearly black, extremely dim, a slow breathing glow, a clock and a long-press Stop.
struct RecordingView: View {
    @Environment(NightSessionController.self) private var session
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var holdProgress: Double = 0
    @State private var isHolding = false
    @State private var stopTrigger = 0
    @State private var savedBrightness: CGFloat?
    @State private var dimTask: Task<Void, Never>?

    private static let holdDuration: Double = 1.6

    var body: some View {
        ZStack {
            Color(red: 0.006, green: 0.008, blue: 0.020)
                .ignoresSafeArea()

            BreathingOrb()
                .offset(y: -40)

            VStack(spacing: 0) {
                statusPill
                    .padding(.top, 24)

                Spacer()

                TimelineView(.everyMinute) { context in
                    Text(context.date, format: .dateTime.hour().minute())
                        .font(.system(size: 76, weight: .ultraLight, design: .rounded).monospacedDigit())
                        .foregroundStyle(Palette.silver.opacity(0.32))
                        .accessibilityLabel("Time \(Format.time(context.date))")
                }

                if let start = session.nightStart {
                    TimelineView(.periodic(from: .now, by: 60)) { context in
                        Text("Listening for \(Format.duration(context.date.timeIntervalSince(start)))")
                            .font(.footnote)
                            .foregroundStyle(Palette.silver.opacity(0.22))
                    }
                    .padding(.top, 6)
                }

                Spacer()

                stopButton
                    .padding(.bottom, 48)
            }
            .padding(.horizontal, 24)
        }
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .sensoryFeedback(.stop, trigger: stopTrigger)
        .onAppear(perform: enterBedsideMode)
        .onDisappear(perform: leaveBedsideMode)
    }

    private var statusPill: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(pillColor.opacity(0.6))
                .frame(width: 6, height: 6)
            Text(statusText)
                .font(.caption.weight(.medium))
                .foregroundStyle(Palette.silver.opacity(0.4))
            if session.eventCount > 0 {
                Text("· \(session.eventCount)")
                    .font(.numeric(.caption))
                    .foregroundStyle(Palette.silver.opacity(0.3))
                    .contentTransition(.numericText())
            }
            if session.fartCount > 0 {
                Label("\(session.fartCount)", systemImage: SoundCategory.flatulence.symbol)
                    .labelStyle(.titleAndIcon)
                    .font(.numeric(.caption))
                    .foregroundStyle(SoundCategory.flatulence.color.opacity(0.45))
                    .contentTransition(.numericText())
                    .accessibilityLabel(L("Farts: \(session.fartCount)"))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .glassSurface(in: Capsule(), tint: Color.black.opacity(0.4))
        .opacity(0.7)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(statusText). \(session.eventCount) sounds so far.")
    }

    private var statusText: String {
        switch session.phase {
        case .waiting(let until): L("Starting at \(Format.time(until))")
        case .calibrating(let progress): L("Learning the room · \(Int(progress * 100))%")
        case .listening: L("Listening")
        case .interrupted: L("Paused — will resume")
        case .idle: L("Stopping")
        }
    }

    private var pillColor: Color {
        session.phase == .interrupted ? Palette.wine : Palette.gold
    }

    private var stopButton: some View {
        ZStack {
            Circle()
                .stroke(Palette.silver.opacity(0.08), lineWidth: 2)
            Circle()
                .trim(from: 0, to: holdProgress)
                .stroke(Palette.gold.opacity(0.55), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 4) {
                Image(systemName: "stop.fill")
                    .font(.system(size: 16))
                Text(isHolding ? L("Keep holding") : L("Hold to stop"))
                    .font(.caption2)
            }
            .foregroundStyle(Palette.silver.opacity(0.4))
        }
        .frame(width: 96, height: 96)
        .glassSurface(in: Circle(), tint: Color.black.opacity(0.5))
        .opacity(0.8)
        .contentShape(.circle)
        .onLongPressGesture(minimumDuration: Self.holdDuration, maximumDistance: 40) {
            stopNight()
        } onPressingChanged: { pressing in
            isHolding = pressing
            if pressing {
                withAnimation(.linear(duration: Self.holdDuration)) { holdProgress = 1 }
            } else {
                withAnimation(.calm) { holdProgress = 0 }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Stop night")
        .accessibilityHint("Touch and hold to stop listening and open the morning report.")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { stopNight() }
    }

    private func stopNight() {
        stopTrigger += 1
        holdProgress = 0
        session.stop()
    }

    // MARK: Bedside mode

    private var screen: UIScreen? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first?.screen
    }

    private func enterBedsideMode() {
        UIApplication.shared.isIdleTimerDisabled = true
        guard let screen else { return }
        if savedBrightness == nil { savedBrightness = screen.brightness }
        let start = screen.brightness
        let target: CGFloat = 0.04
        dimTask?.cancel()
        dimTask = Task {
            // Fade slowly rather than snapping to dark.
            let steps = reduceMotion ? 1 : 30
            for step in 1...steps {
                guard !Task.isCancelled else { return }
                screen.brightness = start + (target - start) * CGFloat(step) / CGFloat(steps)
                try? await Task.sleep(for: .milliseconds(60))
            }
        }
    }

    private func leaveBedsideMode() {
        dimTask?.cancel()
        UIApplication.shared.isIdleTimerDisabled = false
        if let savedBrightness, let screen {
            screen.brightness = savedBrightness
        }
        savedBrightness = nil
    }
}

#Preview(traits: .sampleData) {
    @Previewable @Environment(NightSessionController.self) var session
    RecordingView()
        .onAppear { session.startDemoSession(nightID: nil) }
}
