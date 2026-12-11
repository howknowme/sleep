import Foundation

struct CategorySummary: Sendable, Hashable, Identifiable {
    let category: SoundCategory
    let count: Int
    let totalDuration: TimeInterval
    var id: SoundCategory { category }
}

struct HourBucket: Sendable, Hashable, Identifiable {
    /// Start of the clock hour.
    let start: Date
    let eventCount: Int
    /// Seconds of detected sound inside this hour.
    let activeSeconds: TimeInterval
    let peakDB: Double?
    /// How much of this clock hour falls inside the night (seconds, up to 3600).
    var coverage: TimeInterval = 3600
    var id: Date { start }
}

struct NightReport: Sendable {
    let start: Date
    let end: Date
    let totalEvents: Int
    let categories: [CategorySummary]
    let hours: [HourBucket]
    let quietestHour: HourBucket?
    let loudestHour: HourBucket?
    /// IDs of the loudest few events, highlighted on the chart.
    let peakEventIDs: Set<UUID>

    var duration: TimeInterval { end.timeIntervalSince(start) }
    var totalActiveSeconds: TimeInterval { categories.reduce(0) { $0 + $1.totalDuration } }

    func summary(for category: SoundCategory) -> CategorySummary? {
        categories.first { $0.category == category }
    }

    func minutes(of category: SoundCategory) -> Double {
        (summary(for: category)?.totalDuration ?? 0) / 60
    }
}

struct TrendPoint: Sendable, Hashable, Identifiable {
    let night: Date
    let snoringMinutes: Double
    let talkingMinutes: Double
    var id: Date { night }
}

struct WeekGroup<Item>: Identifiable {
    let weekStart: Date
    let items: [Item]
    var id: Date { weekStart }
}

/// Pure functions that turn event samples into report numbers.
enum ReportBuilder {
    static func build(start: Date, end: Date, events: [EventSample], calendar: Calendar = .current, peakCount: Int = 3) -> NightReport {
        let end = max(end, start)
        let events = events.sorted { $0.start < $1.start }

        var byCategory: [SoundCategory: (count: Int, duration: TimeInterval)] = [:]
        for event in events {
            var entry = byCategory[event.category] ?? (0, 0)
            entry.count += 1
            entry.duration += event.duration
            byCategory[event.category] = entry
        }
        var categories: [CategorySummary] = []
        for (category, entry) in byCategory {
            categories.append(CategorySummary(category: category, count: entry.count, totalDuration: entry.duration))
        }
        categories.sort(by: Self.categoryOrder)

        let hours = hourBuckets(start: start, end: end, events: events, calendar: calendar)
        let quietest: HourBucket?
        let loudest: HourBucket?
        if hours.count >= 2 {
            loudest = hours.max(by: Self.isQuieter)
            // Only hours mostly inside the night can be "quietest"; ties resolve to the earliest.
            let candidates = hours.filter { $0.coverage >= 1800 }
            quietest = (candidates.isEmpty ? hours : candidates).min(by: Self.isLessActiveOrEarlier)
        } else {
            loudest = hours.first.flatMap { $0.eventCount > 0 ? $0 : nil }
            quietest = nil
        }

        let peaks = events.sorted { $0.peakDB > $1.peakDB }.prefix(peakCount).map(\.id)

        return NightReport(
            start: start,
            end: end,
            totalEvents: events.count,
            categories: categories,
            hours: hours,
            quietestHour: quietest,
            loudestHour: loudest?.eventCount == 0 ? nil : loudest,
            peakEventIDs: Set(peaks)
        )
    }

    private static func categoryOrder(_ lhs: CategorySummary, _ rhs: CategorySummary) -> Bool {
        if lhs.totalDuration != rhs.totalDuration { return lhs.totalDuration > rhs.totalDuration }
        return lhs.category.sortIndex < rhs.category.sortIndex
    }

    private static func isQuieter(_ lhs: HourBucket, _ rhs: HourBucket) -> Bool {
        if lhs.activeSeconds != rhs.activeSeconds { return lhs.activeSeconds < rhs.activeSeconds }
        let left: Double = lhs.peakDB ?? -200
        let right: Double = rhs.peakDB ?? -200
        return left < right
    }

    private static func isLessActiveOrEarlier(_ lhs: HourBucket, _ rhs: HourBucket) -> Bool {
        if lhs.activeSeconds != rhs.activeSeconds { return lhs.activeSeconds < rhs.activeSeconds }
        return lhs.start < rhs.start
    }

    /// Clock-hour buckets covering the night. Event time is split across hours it overlaps.
    static func hourBuckets(start: Date, end: Date, events: [EventSample], calendar: Calendar = .current) -> [HourBucket] {
        guard end > start, let firstHour = calendar.dateInterval(of: .hour, for: start)?.start else { return [] }
        var buckets: [HourBucket] = []
        var hourStart = firstHour
        while hourStart < end {
            guard let hourEnd = calendar.date(byAdding: .hour, value: 1, to: hourStart) else { break }
            var count = 0
            var active: TimeInterval = 0
            var peak: Double?
            for event in events {
                let overlap = min(event.end, hourEnd).timeIntervalSince(max(event.start, hourStart))
                if event.start >= hourStart && event.start < hourEnd {
                    count += 1
                    peak = max(peak ?? -200, event.peakDB)
                }
                if overlap > 0 { active += overlap }
            }
            let coverage = min(hourEnd, end).timeIntervalSince(max(hourStart, start))
            buckets.append(HourBucket(start: hourStart, eventCount: count, activeSeconds: active, peakDB: peak, coverage: coverage))
            hourStart = hourEnd
        }
        return buckets
    }

    struct NightInput: Sendable {
        let start: Date
        let events: [EventSample]
    }

    /// Snoring and sleep-talking minutes per night, oldest first.
    static func trend(_ nights: [NightInput]) -> [TrendPoint] {
        nights
            .sorted { $0.start < $1.start }
            .map { night in
                let snoring = night.events.filter { $0.category == .snoring }.reduce(0) { $0 + $1.duration }
                let talking = night.events.filter { $0.category == .sleepTalking }.reduce(0) { $0 + $1.duration }
                return TrendPoint(night: night.start, snoringMinutes: snoring / 60, talkingMinutes: talking / 60)
            }
    }

    /// Groups items by calendar week, newest week first, items newest first.
    static func groupByWeek<Item>(_ items: [Item], date: (Item) -> Date, calendar: Calendar = .current) -> [WeekGroup<Item>] {
        var groups: [Date: [Item]] = [:]
        for item in items {
            let key = calendar.dateInterval(of: .weekOfYear, for: date(item))?.start ?? calendar.startOfDay(for: date(item))
            groups[key, default: []].append(item)
        }
        return groups
            .map { key, members in
                WeekGroup(weekStart: key, items: members.sorted { lhs, rhs in date(lhs) > date(rhs) })
            }
            .sorted { $0.weekStart > $1.weekStart }
    }
}
