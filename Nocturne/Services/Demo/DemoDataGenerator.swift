import Foundation
import SwiftData

/// Deterministic pseudo-random numbers so demo nights look the same every time.
struct SeededGenerator: RandomNumberGenerator, Sendable {
    private var state: UInt64
    init(seed: UInt64) { state = seed &+ 0x9E37_79B9_7F4A_7C15 }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// Builds synthetic nights for demo mode and SwiftUI previews. No real audio is ever used.
enum DemoDataGenerator {
    struct ClipJob: Sendable {
        let url: URL
        let category: SoundCategory
        let duration: TimeInterval
        let seed: UInt64
    }

    static let demoTranscripts = [
        "No, the blue one… by the window.",
        "Wait for the last train.",
        "Мы успеем, только не забудь ключи.",
        "Hm… snow, so much snow.",
    ]

    /// Inserts last night (with clip files to be synthesised) plus `history` earlier nights (metadata only).
    /// Returns the jobs needed to write the synthetic audio for last night.
    @discardableResult
    static func populate(_ context: ModelContext, history: Int = 20, withAudio: Bool = true, now: Date = .now) -> (night: Night, jobs: [ClipJob]) {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        var jobs: [ClipJob] = []
        var lastNight: Night?

        for offset in 0...history {
            var rng = SeededGenerator(seed: UInt64(offset + 1) * 7919)
            guard let day = calendar.date(byAdding: .day, value: -offset, to: today),
                  let previousEvening = calendar.date(byAdding: .day, value: -1, to: day) else { continue }
            let startMinute = Int.random(in: 0...70, using: &rng)
            let start = calendar.date(bySettingHour: 22, minute: 50, second: 0, of: previousEvening)!
                .addingTimeInterval(TimeInterval(startMinute * 60))
            let length = TimeInterval(Int.random(in: 400...490, using: &rng) * 60)
            let night = Night(start: start, end: start.addingTimeInterval(length),
                              noiseFloorDB: -58 + Double.random(in: -4...4, using: &rng), isDemo: true)
            night.endReason = .userStopped
            context.insert(night)

            let isLastNight = offset == 0
            let events = makeEvents(start: start, length: length, intensity: intensity(for: offset), rng: &rng)
            for (index, draft) in events.enumerated() {
                let id = UUID()
                var path: String?
                if isLastNight && withAudio {
                    path = ClipStore.relativePath(night: night.id, event: id)
                    jobs.append(ClipJob(url: ClipStore.url(forRelativePath: path!), category: draft.category,
                                        duration: draft.duration, seed: UInt64(index + 11)))
                }
                let event = SoundEvent(
                    id: id,
                    category: draft.category,
                    confidence: draft.confidence,
                    start: draft.start,
                    duration: draft.duration,
                    clipPath: path,
                    transcript: draft.category == .sleepTalking ? demoTranscripts[index % demoTranscripts.count] : nil,
                    isFavorite: isLastNight && index == 3,
                    peakDB: draft.peakDB,
                    waveform: syntheticWaveform(for: draft.category, seed: UInt64(index + offset * 100))
                )
                event.night = night
                context.insert(event)
            }
            if isLastNight { lastNight = night }
        }
        try? context.save()
        return (lastNight!, jobs)
    }

    /// Snoring trends gently up and down across the fortnight.
    private static func intensity(for offset: Int) -> Double {
        0.6 + 0.4 * sin(Double(offset) / 3)
    }

    struct Draft {
        let category: SoundCategory
        let start: Date
        let duration: TimeInterval
        let confidence: Double
        let peakDB: Double
    }

    static func makeEvents(start: Date, length: TimeInterval, intensity: Double, rng: inout SeededGenerator) -> [Draft] {
        var drafts: [Draft] = []
        func add(_ category: SoundCategory, at fraction: Double, duration: ClosedRange<Double>, peak: ClosedRange<Double>) {
            let offset = length * min(max(fraction, 0.01), 0.98)
            drafts.append(Draft(
                category: category,
                start: start.addingTimeInterval(offset),
                duration: Double.random(in: duration, using: &rng),
                confidence: Double.random(in: 0.62...0.97, using: &rng),
                peakDB: Double.random(in: peak, using: &rng)
            ))
        }
        // Snoring clusters in the deeper middle of the night.
        let snoreCount = Int(14 * intensity) + Int.random(in: 0...4, using: &rng)
        for _ in 0..<snoreCount {
            add(.snoring, at: Double.random(in: 0.25...0.7, using: &rng), duration: 20...60, peak: -38 ... -24)
        }
        for _ in 0..<Int.random(in: 2...5, using: &rng) {
            add(.sleepTalking, at: Double.random(in: 0.1...0.9, using: &rng), duration: 4...14, peak: -34 ... -22)
        }
        for _ in 0..<Int.random(in: 1...4, using: &rng) {
            add(.coughing, at: Double.random(in: 0.05...0.95, using: &rng), duration: 2...6, peak: -26 ... -14)
        }
        if Bool.random(using: &rng) {
            add(.sneezing, at: Double.random(in: 0.8...0.97, using: &rng), duration: 1.5...3, peak: -22 ... -12)
        }
        for _ in 0..<Int.random(in: 4...9, using: &rng) {
            add(.movement, at: Double.random(in: 0.02...0.98, using: &rng), duration: 3...12, peak: -44 ... -32)
        }
        for _ in 0..<Int.random(in: 0...2, using: &rng) {
            add(.breathing, at: Double.random(in: 0.3...0.6, using: &rng), duration: 5...12, peak: -40 ... -30)
        }
        if Int.random(in: 0...3, using: &rng) == 0 {
            add(.laughterCrying, at: Double.random(in: 0.3...0.8, using: &rng), duration: 3...6, peak: -32 ... -24)
        }
        for _ in 0..<Int.random(in: 0...2, using: &rng) {
            add(.doorFootsteps, at: Double.random(in: 0.0...1.0, using: &rng), duration: 3...8, peak: -30 ... -20)
        }
        for _ in 0..<Int.random(in: 0...3, using: &rng) {
            add(.flatulence, at: Double.random(in: 0.05...0.95, using: &rng), duration: 1...3, peak: -36 ... -24)
        }
        if Int.random(in: 0...2, using: &rng) == 0 {
            add(.loudNoise, at: Double.random(in: 0.1...0.9, using: &rng), duration: 2...5, peak: -16 ... -8)
        }
        return drafts.sorted { $0.start < $1.start }
    }

    static func syntheticWaveform(for category: SoundCategory, seed: UInt64, bars: Int = 48) -> [Float] {
        var rng = SeededGenerator(seed: seed)
        return (0..<bars).map { i in
            let t = Double(i) / Double(bars)
            let envelope: Double
            switch category {
            case .snoring: envelope = 0.5 + 0.5 * sin(t * .pi * 6)  // breaths
            case .coughing, .sneezing, .loudNoise, .flatulence: envelope = exp(-pow((t - 0.35) * 6, 2)) + 0.15
            case .sleepTalking: envelope = 0.35 + 0.65 * abs(sin(t * .pi * 9))
            default: envelope = 0.3 + 0.4 * sin(t * .pi * 2)
            }
            let jitter = Double.random(in: 0.75...1.0, using: &rng)
            return Float(max(0.06, min(1, envelope * jitter)))
        }
    }

    /// Writes synthetic clips (tones and shaped noise). Runs off the main actor.
    static func writeClips(_ jobs: [ClipJob]) async {
        await Task.detached(priority: .utility) {
            for job in jobs {
                try? FileManager.default.createDirectory(at: job.url.deletingLastPathComponent(), withIntermediateDirectories: true)
                guard !FileManager.default.fileExists(atPath: job.url.path),
                      let writer = try? ClipWriter(url: job.url) else { continue }
                let samples = DemoAudioSynth.render(job.category, duration: job.duration, seed: job.seed)
                let chunk = 4096
                var index = 0
                while index < samples.count {
                    let end = min(index + chunk, samples.count)
                    try? writer.append(Array(samples[index..<end]))
                    index = end
                }
                _ = writer.finish()
            }
        }.value
    }
}

/// Very small synthesiser for demo clips. Output is mono Float32 at the clip sample rate.
enum DemoAudioSynth {
    static func render(_ category: SoundCategory, duration: TimeInterval, seed: UInt64) -> [Float] {
        let rate = ClipStore.sampleRate
        let count = Int(duration * rate)
        var rng = SeededGenerator(seed: seed)
        var output = [Float](repeating: 0, count: count)
        var lowpass: Float = 0
        for i in 0..<count {
            let t = Double(i) / rate
            let noise = Float.random(in: -1...1, using: &rng)
            lowpass += (noise - lowpass) * 0.05
            let sample: Double
            switch category {
            case .snoring:
                // Low rumble gated by slow breaths.
                let breath = max(0, sin(2 * .pi * t / 3.6))
                sample = (Double(lowpass) * 2.2 + 0.25 * sin(2 * .pi * 95 * t)) * pow(breath, 2) * 0.5
            case .sleepTalking:
                // Gliding voiced tones in syllable-sized bursts.
                let pitch = 150 + 30 * sin(2 * .pi * 0.7 * t)
                let syllable = max(0, sin(2 * .pi * 3.1 * t)) * (sin(2 * .pi * 0.35 * t) > -0.3 ? 1 : 0)
                let voice = sin(2 * .pi * pitch * t) + 0.5 * sin(4 * .pi * pitch * t) + 0.25 * sin(6 * .pi * pitch * t)
                sample = voice * syllable * 0.12
            case .coughing, .sneezing:
                let burst = fmod(t, 1.4)
                sample = Double(noise) * exp(-burst * 9) * 0.6
            case .movement:
                sample = Double(lowpass) * (0.4 + 0.6 * abs(sin(2 * .pi * 0.8 * t))) * 0.5
            case .breathing:
                sample = Double(noise) * pow(max(0, sin(2 * .pi * t / 2.5)), 3) * 0.12
            case .doorFootsteps:
                let step = fmod(t, 0.6)
                sample = Double(lowpass) * exp(-step * 25) * 2.5
            case .laughterCrying:
                let pitch = 260 + 40 * sin(2 * .pi * 5 * t)
                sample = sin(2 * .pi * pitch * t) * max(0, sin(2 * .pi * 4.5 * t)) * 0.1
            case .flatulence:
                // A low, fluttering buzz that wobbles in pitch and fades.
                let pitch = 70 + 25 * sin(2 * .pi * 1.3 * t)
                let flutter = 0.6 + 0.4 * sin(2 * .pi * 23 * t)
                let buzz = sin(2 * .pi * pitch * t) + 0.4 * Double(lowpass) * 3
                sample = buzz * flutter * exp(-t * 0.9) * 0.35
            case .loudNoise:
                sample = Double(noise) * exp(-t * 2.5) * 0.7
            }
            // Gentle fade in and out.
            let fade = min(1, t / 0.3, (duration - t) / 0.3)
            output[i] = Float(sample * max(fade, 0))
        }
        return output
    }
}
