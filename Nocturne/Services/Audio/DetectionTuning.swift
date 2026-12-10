import Foundation

/// User-controlled detection settings, as a value the audio pipeline can own.
struct DetectionTuning: Sendable, Equatable {
    var enabled: Set<SoundCategory>
    /// 0 = gentle (fewer events), 1 = keen (more events). Default 0.5.
    var sensitivity: [SoundCategory: Double]

    static let `default` = DetectionTuning(enabled: Set(SoundCategory.allCases), sensitivity: [:])

    func isEnabled(_ category: SoundCategory) -> Bool { enabled.contains(category) }

    func sensitivity(for category: SoundCategory) -> Double {
        min(max(sensitivity[category] ?? 0.5, 0), 1)
    }

    /// Confidence needed for a classifier result to count as an event.
    /// A noisy room (high floor) raises thresholds slightly to avoid false positives.
    func threshold(for category: SoundCategory, noiseFloorDB: Double?) -> Double {
        var value = category.baseThreshold + (0.5 - sensitivity(for: category)) * 0.5
        if let floor = noiseFloorDB {
            // A quiet bedroom sits around -60 dBFS; a fan or street noise around -35.
            let noisiness = min(max((floor + 60) / 25, 0), 1)
            value += noisiness * 0.1
        }
        return min(max(value, 0.15), 0.95)
    }

    /// How far above the noise floor (dB) a sound must be to count as `.loudNoise`
    /// when the classifier does not recognise it.
    func loudnessMarginDB(noiseFloorDB: Double?) -> Double {
        let base = 32 - sensitivity(for: .loudNoise) * 20  // 22...32 dB
        guard let floor = noiseFloorDB else { return base + 4 }
        // In a very quiet room a smaller jump is still meaningful.
        return floor < -65 ? base - 3 : base
    }
}

/// Measures the room's noise floor during the first minute of a session.
struct NoiseFloorCalibrator: Sendable {
    let duration: TimeInterval
    private(set) var startTime: TimeInterval?
    private(set) var levels: [Double] = []
    private(set) var floorDB: Double?

    init(duration: TimeInterval = 60) {
        self.duration = duration
    }

    var isCalibrated: Bool { floorDB != nil }

    func progress(at time: TimeInterval) -> Double {
        guard let startTime else { return 0 }
        return min(max((time - startTime) / duration, 0), 1)
    }

    /// A usable estimate before calibration finishes.
    var provisionalFloorDB: Double? { floorDB ?? Self.percentile(levels, 0.3) }

    mutating func add(levelDB: Double, at time: TimeInterval) {
        guard floorDB == nil, levelDB.isFinite else { return }
        if startTime == nil { startTime = time }
        levels.append(levelDB)
        if let startTime, time - startTime >= duration {
            // The 30th percentile ignores short loud sounds during calibration.
            floorDB = Self.percentile(levels, 0.3) ?? -60
            levels.removeAll()
        }
    }

    static func percentile(_ values: [Double], _ p: Double) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let index = Int((Double(sorted.count - 1) * p).rounded())
        return sorted[min(max(index, 0), sorted.count - 1)]
    }
}

enum AudioMath {
    /// RMS level in dBFS, clamped to -120 for silence.
    static func rmsDB(_ samples: [Float]) -> Double {
        guard !samples.isEmpty else { return -120 }
        var sum: Float = 0
        for s in samples { sum += s * s }
        let rms = (sum / Float(samples.count)).squareRoot()
        guard rms > 0 else { return -120 }
        return max(Double(20 * log10(rms)), -120)
    }

    /// Reduces an amplitude envelope to `count` bars normalised to 0...1.
    static func bars(from envelope: [Float], count: Int) -> [Float] {
        guard !envelope.isEmpty, count > 0 else { return [] }
        var result: [Float] = []
        result.reserveCapacity(count)
        for i in 0..<count {
            let lower = i * envelope.count / count
            let upper = max(lower + 1, (i + 1) * envelope.count / count)
            let slice = envelope[lower..<min(upper, envelope.count)]
            result.append(slice.max() ?? 0)
        }
        let peak = result.max() ?? 0
        guard peak > 0 else { return result }
        return result.map { max($0 / peak, 0.04) }
    }
}

/// A small mono resampler (box-filter decimation + linear interpolation).
/// Plenty for bedroom recordings and free of AVAudioConverter's callback API.
struct MonoResampler: Sendable {
    let inputRate: Double
    let outputRate: Double
    private var position: Double = 0  // fractional read position into pending input
    private var pending: [Float] = []

    init(inputRate: Double, outputRate: Double) {
        self.inputRate = inputRate
        self.outputRate = outputRate
    }

    mutating func process(_ input: [Float]) -> [Float] {
        if inputRate == outputRate { return input }
        let step = inputRate / outputRate
        let window = max(Int(step.rounded(.down)), 1)
        pending.append(contentsOf: input)
        var output: [Float] = []
        output.reserveCapacity(Int(Double(input.count) / step) + 2)
        while Int(position) + window < pending.count {
            let base = Int(position)
            let frac = Float(position - Double(base))
            var a: Float = 0
            var b: Float = 0
            // Averaging over the decimation window acts as a simple low-pass.
            for k in 0..<window {
                a += pending[base + k]
                b += pending[base + k + 1]
            }
            a /= Float(window)
            b /= Float(window)
            output.append(a + (b - a) * frac)
            position += step
        }
        let consumed = Int(position)
        if consumed > 0 {
            pending.removeFirst(min(consumed, pending.count))
            position -= Double(consumed)
        }
        return output
    }
}

/// Fixed-capacity buffer of the most recent samples (the pre-roll).
struct SampleRingBuffer: Sendable {
    let capacity: Int
    private var storage: [Float]
    private var writeIndex = 0
    private(set) var count = 0

    init(capacity: Int) {
        self.capacity = max(capacity, 1)
        self.storage = Array(repeating: 0, count: max(capacity, 1))
    }

    mutating func append(_ samples: [Float]) {
        for s in samples {
            storage[writeIndex] = s
            writeIndex = (writeIndex + 1) % capacity
        }
        count = min(count + samples.count, capacity)
    }

    /// The last `n` samples in chronological order.
    func last(_ n: Int) -> [Float] {
        let n = min(max(n, 0), count)
        guard n > 0 else { return [] }
        var result: [Float] = []
        result.reserveCapacity(n)
        var index = (writeIndex - n + capacity) % capacity
        for _ in 0..<n {
            result.append(storage[index])
            index = (index + 1) % capacity
        }
        return result
    }

    mutating func removeAll() {
        writeIndex = 0
        count = 0
    }
}
