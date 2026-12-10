import Foundation
import SwiftData

/// One recording session.
@Model
final class Night {
    @Attribute(.unique) var id: UUID
    var start: Date
    var end: Date?
    var noiseFloorDB: Double?
    var isDemo: Bool
    var endReasonRaw: String?

    @Relationship(deleteRule: .cascade, inverse: \SoundEvent.night)
    var events: [SoundEvent] = []

    init(id: UUID = UUID(), start: Date, end: Date? = nil, noiseFloorDB: Double? = nil, isDemo: Bool = false) {
        self.id = id
        self.start = start
        self.end = end
        self.noiseFloorDB = noiseFloorDB
        self.isDemo = isDemo
    }

    var endReason: NightEndReason? {
        get { endReasonRaw.flatMap(NightEndReason.init(rawValue:)) }
        set { endReasonRaw = newValue?.rawValue }
    }

    var sortedEvents: [SoundEvent] { events.sorted { $0.start < $1.start } }

    var effectiveEnd: Date {
        if let end { return end }
        let lastEventEnd = events.map(\.end).max() ?? start
        return max(lastEventEnd, start)
    }

    var duration: TimeInterval { effectiveEnd.timeIntervalSince(start) }

    var samples: [EventSample] { events.map(\.sample) }
}

enum NightEndReason: String, Codable, Sendable {
    case userStopped
    case wakeTime
    case lowStorage
    case appTerminated
    case failure
}
