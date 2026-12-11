import Foundation
import Testing
@testable import Nocturne

@Suite("ReportBuilder")
struct ReportBuilderTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    private func date(_ day: Int, _ hour: Int, _ minute: Int = 0, _ second: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute, second: second))!
    }

    @Test("Totals count events and time per category")
    func totals() {
        let events = [
            EventSample(category: .snoring, start: date(9, 1), duration: 60),
            EventSample(category: .snoring, start: date(9, 2), duration: 30),
            EventSample(category: .sleepTalking, start: date(9, 3), duration: 10),
        ]
        let report = ReportBuilder.build(start: date(8, 23), end: date(9, 7), events: events, calendar: calendar)
        #expect(report.totalEvents == 3)
        #expect(report.summary(for: .snoring)?.count == 2)
        #expect(report.summary(for: .snoring)?.totalDuration == 90)
        #expect(report.minutes(of: .sleepTalking) == 10.0 / 60)
        #expect(report.categories.first?.category == .snoring)
        #expect(report.summary(for: .coughing) == nil)
    }

    @Test("Hour buckets cover the whole night and split overlapping events")
    func hourBuckets() {
        let events = [EventSample(category: .snoring, start: date(9, 0, 59, 30), duration: 60)]
        let hours = ReportBuilder.hourBuckets(start: date(8, 23, 30), end: date(9, 2, 15), events: events, calendar: calendar)
        #expect(hours.count == 4)  // 23:00, 00:00, 01:00, 02:00
        #expect(hours[1].activeSeconds == 30)
        #expect(hours[2].activeSeconds == 30)
        #expect(hours[1].eventCount == 1)
        #expect(hours[2].eventCount == 0)
    }

    @Test("Loudest and quietest hours")
    func loudestQuietest() {
        let events = [
            EventSample(category: .snoring, start: date(9, 2, 10), duration: 300, peakDB: -30),
            EventSample(category: .snoring, start: date(9, 2, 30), duration: 200, peakDB: -28),
            EventSample(category: .coughing, start: date(9, 4, 5), duration: 5, peakDB: -15),
        ]
        let report = ReportBuilder.build(start: date(9, 0), end: date(9, 6), events: events, calendar: calendar)
        #expect(report.loudestHour?.start == date(9, 2))
        #expect(report.quietestHour?.start == date(9, 0))
        #expect(report.peakEventIDs.contains(events[2].id))
    }

    @Test("A partial first hour is never the quietest")
    func partialHourNotQuietest() {
        let events = [
            EventSample(category: .snoring, start: date(9, 1, 10), duration: 120),
            EventSample(category: .snoring, start: date(9, 2, 10), duration: 60),
        ]
        // Starts at 23:48, so the 23:00 bucket covers only 12 minutes of the night.
        let report = ReportBuilder.build(start: date(8, 23, 48), end: date(9, 3, 30), events: events, calendar: calendar)
        #expect(abs((report.hours.first?.coverage ?? 0) - 12 * 60) < 0.001)
        #expect(report.quietestHour?.start == date(9, 0))
    }

    @Test("An empty night has no loudest hour")
    func emptyNight() {
        let report = ReportBuilder.build(start: date(9, 0), end: date(9, 6), events: [], calendar: calendar)
        #expect(report.totalEvents == 0)
        #expect(report.loudestHour == nil)
        #expect(report.categories.isEmpty)
    }

    @Test("Trend reports snoring and talking minutes per night, oldest first")
    func trend() {
        let nights = [
            ReportBuilder.NightInput(start: date(9, 23), events: [EventSample(category: .snoring, start: date(10, 1), duration: 120)]),
            ReportBuilder.NightInput(start: date(8, 23), events: [
                EventSample(category: .sleepTalking, start: date(9, 1), duration: 30),
                EventSample(category: .snoring, start: date(9, 2), duration: 60),
            ]),
        ]
        let points = ReportBuilder.trend(nights)
        #expect(points.map(\.night) == [date(8, 23), date(9, 23)])
        #expect(points[0].talkingMinutes == 0.5)
        #expect(points[0].snoringMinutes == 1)
        #expect(points[1].snoringMinutes == 2)
    }

    @Test("Nights group by calendar week, newest first")
    func weekGrouping() {
        var cal = calendar
        cal.firstWeekday = 2  // Monday
        let dates = [date(1, 23), date(2, 23), date(8, 23), date(10, 23)]
        let groups = ReportBuilder.groupByWeek(dates, date: { $0 }, calendar: cal)
        #expect(groups.count == 2)
        #expect(groups[0].items == [date(10, 23), date(8, 23)])
        #expect(groups[1].items == [date(2, 23), date(1, 23)])
    }
}
