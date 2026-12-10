import Foundation
import Testing
@testable import Nocturne

@Suite("EventSegmenter")
struct EventSegmenterTests {
    private func detection(_ time: TimeInterval, _ category: SoundCategory = .snoring, _ confidence: Double = 0.8) -> Detection {
        Detection(time: time, category: category, confidence: confidence)
    }

    private func finished(_ outputs: [SegmenterOutput]) -> [SegmentedEvent] {
        outputs.compactMap { output -> SegmentedEvent? in
            guard case .finished(let event) = output else { return nil }
            return event
        }
    }

    private func started(_ outputs: [SegmenterOutput]) -> [SegmentedEvent] {
        outputs.compactMap { output -> SegmentedEvent? in
            guard case .started(let event) = output else { return nil }
            return event
        }
    }

    @Test("A clip includes the pre-roll before the first detection")
    func preRoll() throws {
        var segmenter = EventSegmenter()
        let out = segmenter.ingest([detection(20)])
        let event = try #require(started(out).first)
        #expect(event.start == 15)
        #expect(event.firstDetection == 20)
    }

    @Test("Pre-roll never reaches before the session start")
    func preRollClampedAtZero() {
        var segmenter = EventSegmenter()
        let event = started(segmenter.ingest([detection(2)])).first
        #expect(event?.start == 0)
    }

    @Test("Pre-roll never overlaps the previous clip")
    func preRollClampedAtPreviousEnd() {
        var segmenter = EventSegmenter()
        _ = segmenter.ingest([detection(10)])
        let first = finished(segmenter.advance(to: 14.5)).first
        #expect(first?.end == 14)
        let second = started(segmenter.ingest([detection(17)])).first
        #expect(second?.start == 14)
    }

    @Test("An event ends after about 4 s of silence")
    func endsAfterSilence() {
        var segmenter = EventSegmenter()
        _ = segmenter.ingest([detection(30)])
        #expect(finished(segmenter.advance(to: 33.9)).isEmpty)
        let event = finished(segmenter.advance(to: 34)).first
        #expect(event?.end == 34)
        #expect(event?.duration == 9)  // 5 s pre-roll + 4 s tail
        #expect(segmenter.current == nil)
    }

    @Test("Detections closer than 3 s merge into one event")
    func mergesCloseDetections() {
        var segmenter = EventSegmenter()
        var outputs = segmenter.ingest([detection(10)])
        outputs += segmenter.advance(to: 12)
        outputs += segmenter.ingest([detection(12.5)])
        outputs += segmenter.advance(to: 15)
        outputs += segmenter.ingest([detection(15.4)])
        outputs += segmenter.advance(to: 30)
        #expect(started(outputs).count == 1)
        let events = finished(outputs)
        #expect(events.count == 1)
        #expect(events.first?.start == 5)
        #expect(events.first?.lastDetection == 15.4)
    }

    @Test("Detections far apart become separate events")
    func separatesDistantDetections() {
        var segmenter = EventSegmenter()
        var outputs = segmenter.ingest([detection(10)])
        outputs += segmenter.advance(to: 20)
        outputs += segmenter.ingest([detection(20)])
        outputs += segmenter.flush(at: 40)
        #expect(finished(outputs).count == 2)
    }

    @Test("A merge gap longer than the silence timeout still merges")
    func longMergeGap() {
        var segmenter = EventSegmenter(config: SegmenterConfig(preRoll: 5, silenceTimeout: 4, mergeGap: 6, maxClipDuration: 60))
        var outputs = segmenter.ingest([detection(10)])
        outputs += segmenter.advance(to: 15)
        outputs += segmenter.ingest([detection(15.5)])
        outputs += segmenter.advance(to: 40)
        #expect(finished(outputs).count == 1)
        #expect(finished(outputs).first?.end == 19.5)
    }

    @Test("Clips are capped at 60 s, and continuous sound starts a new clip")
    func capsAtSixtySeconds() {
        var segmenter = EventSegmenter()
        var outputs: [SegmenterOutput] = []
        var t: TimeInterval = 10
        while t <= 100 {
            outputs += segmenter.advance(to: t)
            outputs += segmenter.ingest([detection(t)])
            t += 1
        }
        outputs += segmenter.flush(at: 101)
        let events = finished(outputs)
        #expect(events.count >= 2)
        #expect(events.allSatisfy { $0.duration <= 60 + 1e-9 })
        #expect(events.first?.start == 5)
        #expect(events.first?.end == 65)
        // The next clip continues seamlessly with no overlap.
        #expect(events[1].start == 65)
    }

    @Test("The dominant category wins by accumulated confidence")
    func dominantCategory() {
        var segmenter = EventSegmenter()
        var outputs = segmenter.ingest([detection(10, .sleepTalking, 0.9)])
        outputs += segmenter.ingest([detection(11, .snoring, 0.7), detection(12, .snoring, 0.7)])
        outputs += segmenter.flush(at: 30)
        let event = finished(outputs).first
        #expect(event?.category == .snoring)
        #expect(event?.confidence == 0.7)
    }

    @Test("Flush finalises an open event without extending past the tail")
    func flushLimitsTail() {
        var segmenter = EventSegmenter()
        _ = segmenter.ingest([detection(10)])
        let event = finished(segmenter.flush(at: 11)).first
        #expect(event?.end == 11)
        #expect(finished(segmenter.flush(at: 20)).isEmpty)
    }
}
