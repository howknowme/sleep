import Foundation
import SwiftData

/// A detected sound with its saved clip.
@Model
final class SoundEvent {
    @Attribute(.unique) var id: UUID
    var categoryRaw: String
    var confidence: Double
    var start: Date
    var duration: TimeInterval
    /// Path relative to the clips directory, e.g. "<night-id>/<event-id>.m4a".
    var clipPath: String?
    var transcript: String?
    var isFavorite: Bool
    var peakDB: Double
    var waveform: [Float]
    var night: Night?

    init(
        id: UUID = UUID(),
        category: SoundCategory,
        confidence: Double,
        start: Date,
        duration: TimeInterval,
        clipPath: String? = nil,
        transcript: String? = nil,
        isFavorite: Bool = false,
        peakDB: Double = -40,
        waveform: [Float] = []
    ) {
        self.id = id
        self.categoryRaw = category.rawValue
        self.confidence = confidence
        self.start = start
        self.duration = duration
        self.clipPath = clipPath
        self.transcript = transcript
        self.isFavorite = isFavorite
        self.peakDB = peakDB
        self.waveform = waveform
    }

    var category: SoundCategory {
        get { SoundCategory(rawValue: categoryRaw) ?? .loudNoise }
        set { categoryRaw = newValue.rawValue }
    }

    var end: Date { start.addingTimeInterval(duration) }

    /// Absolute location of the clip on disk, if one was saved.
    var clipURL: URL? { clipPath.map { ClipStore.url(forRelativePath: $0) } }

    var sample: EventSample {
        EventSample(id: id, category: category, start: start, duration: duration, confidence: confidence, peakDB: peakDB)
    }
}

/// A value-type snapshot of an event, used by pure logic such as `ReportBuilder`.
struct EventSample: Sendable, Hashable, Identifiable {
    let id: UUID
    let category: SoundCategory
    let start: Date
    let duration: TimeInterval
    let confidence: Double
    let peakDB: Double

    init(id: UUID = UUID(), category: SoundCategory, start: Date, duration: TimeInterval, confidence: Double = 0.8, peakDB: Double = -30) {
        self.id = id
        self.category = category
        self.start = start
        self.duration = duration
        self.confidence = confidence
        self.peakDB = peakDB
    }

    var end: Date { start.addingTimeInterval(duration) }
}
