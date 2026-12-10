import Foundation

/// A classifier (or loudness) hit at a point in session time (seconds).
struct Detection: Sendable, Equatable {
    var time: TimeInterval
    var category: SoundCategory
    var confidence: Double
}

struct SegmenterConfig: Sendable, Equatable {
    /// Audio kept before the first detection so the clip includes the lead-up.
    var preRoll: TimeInterval = 5
    /// An event ends after this much time without detections.
    var silenceTimeout: TimeInterval = 4
    /// Detections closer than this to the previous one belong to the same event.
    var mergeGap: TimeInterval = 3
    /// Hard limit for a single clip, pre-roll included.
    var maxClipDuration: TimeInterval = 60
}

/// An event being built or finished by `EventSegmenter`. Times are session seconds.
struct SegmentedEvent: Sendable, Equatable, Identifiable {
    let id: UUID
    /// Clip start, including pre-roll.
    var start: TimeInterval
    var firstDetection: TimeInterval
    var lastDetection: TimeInterval
    /// Clip end. Meaningful once finished.
    var end: TimeInterval
    /// Accumulated confidence per category, used to pick the dominant one.
    var scores: [SoundCategory: Double]
    /// Highest single confidence per category.
    var peaks: [SoundCategory: Double]

    var duration: TimeInterval { end - start }

    var category: SoundCategory {
        var best: SoundCategory?
        var bestScore = -Double.infinity
        // Ties go to the category listed first in SoundCategory.
        for category in SoundCategory.allCases {
            guard let score = scores[category], score > bestScore else { continue }
            best = category
            bestScore = score
        }
        return best ?? .loudNoise
    }

    var confidence: Double { peaks[category] ?? 0 }

    mutating func add(_ detection: Detection) {
        lastDetection = max(lastDetection, detection.time)
        end = max(end, detection.time)
        scores[detection.category, default: 0] += detection.confidence
        peaks[detection.category] = max(peaks[detection.category] ?? 0, detection.confidence)
    }
}

enum SegmenterOutput: Sendable, Equatable {
    case started(SegmentedEvent)
    case finished(SegmentedEvent)
}

/// Turns a stream of detections into discrete, clip-sized events.
///
/// Pure value type with no audio or clock dependencies, so it is fully unit-testable.
/// Feed it detections with `ingest(_:)` and the current audio time with `advance(to:)`.
struct EventSegmenter: Sendable {
    let config: SegmenterConfig
    private(set) var current: SegmentedEvent?
    private(set) var clock: TimeInterval = 0
    /// Clips never overlap: the next clip cannot start before this time.
    private var lowerBound: TimeInterval = 0

    init(config: SegmenterConfig = SegmenterConfig()) {
        self.config = config
    }

    /// Time without detections after which an open event is finalised.
    private var holdTime: TimeInterval { max(config.silenceTimeout, config.mergeGap) }

    mutating func ingest(_ detections: [Detection]) -> [SegmenterOutput] {
        var output: [SegmenterOutput] = []
        for detection in detections.sorted(by: { $0.time < $1.time }) {
            output += advance(to: detection.time)

            if let event = current, detection.time - event.start >= config.maxClipDuration {
                output.append(finish(event, at: event.start + config.maxClipDuration))
            }

            if var event = current {
                event.add(detection)
                current = event
            } else {
                let start = max(detection.time - config.preRoll, lowerBound, 0)
                let event = SegmentedEvent(
                    id: UUID(),
                    start: start,
                    firstDetection: detection.time,
                    lastDetection: detection.time,
                    end: detection.time,
                    scores: [detection.category: detection.confidence],
                    peaks: [detection.category: detection.confidence]
                )
                current = event
                output.append(.started(event))
            }
        }
        return output
    }

    /// Moves the clock forward and finalises the open event on silence or at the cap.
    mutating func advance(to time: TimeInterval) -> [SegmenterOutput] {
        clock = max(clock, time)
        guard let event = current else { return [] }

        let capEnd = event.start + config.maxClipDuration
        if clock - event.lastDetection >= holdTime {
            let end = min(event.lastDetection + config.silenceTimeout, capEnd)
            return [finish(event, at: end)]
        }
        if clock >= capEnd {
            return [finish(event, at: capEnd)]
        }
        return []
    }

    /// Finalises any open event, e.g. when the night ends or audio is interrupted.
    mutating func flush(at time: TimeInterval) -> [SegmenterOutput] {
        clock = max(clock, time)
        guard let event = current else { return [] }
        let end = min(max(event.lastDetection, min(clock, event.lastDetection + config.silenceTimeout)),
                      event.start + config.maxClipDuration)
        return [finish(event, at: end)]
    }

    private mutating func finish(_ event: SegmentedEvent, at end: TimeInterval) -> SegmenterOutput {
        var finished = event
        finished.end = max(end, finished.start)
        current = nil
        lowerBound = finished.end
        return .finished(finished)
    }
}
