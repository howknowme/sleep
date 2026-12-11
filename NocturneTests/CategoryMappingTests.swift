import Foundation
import Testing
@testable import Nocturne

@Suite("Label → category mapping")
struct CategoryMappingTests {
    @Test("Core SoundAnalysis labels map to the expected categories", arguments: [
        ("speech", SoundCategory.sleepTalking),
        ("whispering", .sleepTalking),
        ("snoring", .snoring),
        ("cough", .coughing),
        ("sneeze", .sneezing),
        ("laughter", .laughterCrying),
        ("crying_sobbing", .laughterCrying),
        ("gasp", .breathing),
        ("breathing", .breathing),
        ("rustling", .movement),
        ("door", .doorFootsteps),
        ("footsteps", .doorFootsteps),
        ("glass_breaking", .loudNoise),
        ("fart", .flatulence),
    ])
    func mapsLabel(label: String, expected: SoundCategory) {
        #expect(CategoryMapping.category(for: label) == expected)
    }

    @Test("Matching ignores case")
    func caseInsensitive() {
        #expect(CategoryMapping.category(for: "Snoring") == .snoring)
        #expect(CategoryMapping.category(for: "SPEECH") == .sleepTalking)
    }

    @Test("Unknown and ignored labels produce no category")
    func unknownLabels() {
        #expect(CategoryMapping.category(for: "silence") == nil)
        #expect(CategoryMapping.category(for: "violin_fiddle") == nil)
        #expect(CategoryMapping.category(for: "") == nil)
    }

    @Test("Every category is reachable from at least one label")
    func everyCategoryCovered() {
        let covered = Set(CategoryMapping.table.values)
        #expect(covered == Set(SoundCategory.allCases))
    }

    @Test("Scores keep the best confidence per category")
    func bestScorePerCategory() {
        let scores = CategoryMapping.categoryScores(from: [
            ("speech", 0.4), ("whispering", 0.7), ("snoring", 0.9), ("silence", 0.99), ("violin_fiddle", 0.8),
        ])
        #expect(scores[.sleepTalking] == 0.7)
        #expect(scores[.snoring] == 0.9)
        #expect(scores.count == 2)
    }
}

@Suite("Detection tuning")
struct DetectionTuningTests {
    @Test("Higher sensitivity lowers the threshold")
    func sensitivityLowersThreshold() {
        var tuning = DetectionTuning.default
        tuning.sensitivity[.snoring] = 0
        let gentle = tuning.threshold(for: .snoring, noiseFloorDB: nil)
        tuning.sensitivity[.snoring] = 1
        let keen = tuning.threshold(for: .snoring, noiseFloorDB: nil)
        #expect(keen < gentle)
        #expect(abs(tuning.threshold(for: .coughing, noiseFloorDB: nil) - SoundCategory.coughing.baseThreshold) < 1e-9)
    }

    @Test("A noisy room raises thresholds, within bounds")
    func noisyRoomRaisesThreshold() {
        let tuning = DetectionTuning.default
        let quiet = tuning.threshold(for: .sleepTalking, noiseFloorDB: -62)
        let noisy = tuning.threshold(for: .sleepTalking, noiseFloorDB: -35)
        #expect(noisy > quiet)
        #expect(noisy <= 0.95)
    }

    @Test("Calibration settles on a low percentile of the first minute")
    func calibration() {
        var calibrator = NoiseFloorCalibrator(duration: 60)
        var t: TimeInterval = 0
        while t <= 61 {
            // Mostly quiet with an occasional loud moment.
            calibrator.add(levelDB: Int(t) % 10 == 0 ? -20 : -58, at: t)
            t += 0.5
        }
        #expect(calibrator.isCalibrated)
        #expect(calibrator.floorDB == -58)
    }

    @Test("Resampler converts 48 kHz to about 22.05 kHz")
    func resamplerRate() {
        var resampler = MonoResampler(inputRate: 48_000, outputRate: 22_050)
        var total = 0
        for _ in 0..<10 { total += resampler.process([Float](repeating: 0.5, count: 4_800)).count }
        #expect(abs(total - 22_050) < 10)
    }

    @Test("Ring buffer returns the most recent samples in order")
    func ringBuffer() {
        var ring = SampleRingBuffer(capacity: 5)
        ring.append([1, 2, 3, 4, 5, 6, 7])
        #expect(ring.last(3) == [5, 6, 7])
        #expect(ring.last(10) == [3, 4, 5, 6, 7])
    }
}
