import Charts
import SwiftData
import SwiftUI

struct ReportView: View {
    let night: Night

    @Environment(\.modelContext) private var context
    @Environment(\.nocturneTheme) private var theme
    @Environment(ClipPlayer.self) private var player
    @Environment(AppSettings.self) private var settings
    @Query(sort: \Night.start, order: .reverse) private var allNights: [Night]
    @State private var filter: SoundCategory?
    @State private var favoritesOnly = false

    private var report: NightReport {
        ReportBuilder.build(start: night.start, end: night.effectiveEnd, events: night.samples)
    }

    private var visibleEvents: [SoundEvent] {
        night.sortedEvents.filter { event in
            (filter == nil || event.category == filter) && (!favoritesOnly || event.isFavorite)
        }
    }

    var body: some View {
        let report = report
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header(report)
                SummaryCard(report: report)
                if showsFartCounter {
                    FartCounterCard(stats: fartStats) {
                        withAnimation(.calm) {
                            favoritesOnly = false
                            filter = filter == .flatulence ? nil : .flatulence
                        }
                    }
                }
                TimelineCard(report: report, events: night.sortedEvents, showsSparkles: theme.isWinter)
                filterBar(report)
                eventsList
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
        .background(NightBackground(showsSnow: false))
        .navigationTitle("Morning report")
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear { player.stop() }
    }

    private var showsFartCounter: Bool {
        settings.enabledCategories.contains(.flatulence) || night.events.contains { $0.category == .flatulence }
    }

    private var fartStats: FartStats {
        func farts(_ night: Night) -> Int { night.events.count { $0.category == .flatulence } }
        let earlier = allNights.filter { $0.end != nil && $0.start < night.start && $0.isDemo == night.isDemo }
        return FartStats(tonight: farts(night), earlier: earlier.prefix(30).map(farts))
    }

    private func header(_ report: NightReport) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(Format.nightTitle(night.start))
                .font(.editorial(.largeTitle))
                .foregroundStyle(Palette.primaryText)
                .accessibilityAddTraits(.isHeader)
            Text("\(Format.time(report.start)) – \(Format.time(report.end)) · \(Format.duration(report.duration))")
                .font(.numeric(.subheadline, weight: .regular))
                .foregroundStyle(Palette.secondaryText)
            if night.isDemo {
                Label("Demo night · synthetic data", systemImage: "sparkles")
                    .font(.caption)
                    .foregroundStyle(Palette.gold.opacity(0.8))
            }
        }
        .padding(.top, 12)
    }

    private func filterBar(_ report: NightReport) -> some View {
        ScrollView(.horizontal) {
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    Button {
                        withAnimation(.calm) { filter = nil; favoritesOnly = false }
                    } label: {
                        Text("All \(report.totalEvents)")
                            .font(.footnote.weight(.medium))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                    }
                    .buttonStyle(.plain)
                    .glassSurface(in: Capsule(), tint: filter == nil && !favoritesOnly ? Palette.gold.opacity(0.2) : nil, interactive: true)
                    .accessibilityAddTraits(filter == nil && !favoritesOnly ? .isSelected : [])

                    Button {
                        withAnimation(.calm) { favoritesOnly.toggle() }
                    } label: {
                        Label("Favorites", systemImage: favoritesOnly ? "star.fill" : "star")
                            .font(.footnote.weight(.medium))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                    }
                    .buttonStyle(.plain)
                    .glassSurface(in: Capsule(), tint: favoritesOnly ? Palette.gold.opacity(0.2) : nil, interactive: true)
                    .accessibilityAddTraits(favoritesOnly ? .isSelected : [])

                    ForEach(report.categories) { summary in
                        Button {
                            withAnimation(.calm) { filter = filter == summary.category ? nil : summary.category }
                        } label: {
                            CategoryChip(category: summary.category, isSelected: filter == nil || filter == summary.category, compact: true)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(summary.category.title), \(summary.count)")
                        .accessibilityAddTraits(filter == summary.category ? .isSelected : [])
                    }
                }
                .foregroundStyle(Palette.primaryText)
            }
        }
        .scrollIndicators(.hidden)
    }

    @ViewBuilder
    private var eventsList: some View {
        let events = visibleEvents
        if events.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "moon.zzz")
                    .font(.largeTitle)
                    .foregroundStyle(Palette.gold.opacity(0.7))
                Text(night.events.isEmpty ? L("A perfectly quiet night.") : L("Nothing here with this filter."))
                    .font(.editorial(.title3))
                    .foregroundStyle(Palette.primaryText)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 40)
        } else {
            LazyVStack(spacing: 12) {
                ForEach(events) { event in
                    EventRow(event: event) {
                        withAnimation(.calm) {
                            if player.isCurrent(event.id) { player.stop() }
                            DataMaintenance.delete(event, in: context)
                        }
                    }
                }
            }
        }
    }
}

// MARK: Summary

private struct SummaryCard: View {
    let report: NightReport

    var body: some View {
        GlassCard {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("\(report.totalEvents)")
                    .font(.system(.largeTitle, design: .rounded, weight: .semibold).monospacedDigit())
                    .foregroundStyle(Palette.gold)
                Text(L("sounds captured"))
                    .font(.editorial(.title3))
                    .foregroundStyle(Palette.primaryText)
            }
            .accessibilityElement(children: .combine)

            if !report.categories.isEmpty {
                LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)], spacing: 14) {
                    ForEach(report.categories) { summary in
                        HStack(spacing: 10) {
                            Image(systemName: summary.category.symbol)
                                .foregroundStyle(summary.category.color)
                                .frame(width: 22)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(Format.minutes(summary.totalDuration))
                                    .font(.numeric(.callout))
                                    .foregroundStyle(Palette.primaryText)
                                Text("\(summary.category.shortTitle) · \(summary.count)×")
                                    .font(.caption)
                                    .foregroundStyle(Palette.secondaryText)
                            }
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("\(summary.category.title): \(summary.count) times, \(Format.minutes(summary.totalDuration))")
                    }
                }
            }

            Divider().overlay(Palette.silver.opacity(0.1))

            HStack(alignment: .top) {
                hourMetric(title: L("Quietest hour"), bucket: report.quietestHour, symbol: "moon")
                Spacer()
                hourMetric(title: L("Loudest hour"), bucket: report.loudestHour, symbol: "waveform")
            }
        }
    }

    private func hourMetric(title: String, bucket: HourBucket?, symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: symbol)
                .font(.caption)
                .foregroundStyle(Palette.secondaryText)
            Text(bucket.map { Format.hourRange($0.start) } ?? "—")
                .font(.numeric(.callout))
                .foregroundStyle(Palette.primaryText)
            if let bucket {
                Text("\(bucket.eventCount) sounds · \(Format.minutes(bucket.activeSeconds))")
                    .font(.caption2)
                    .foregroundStyle(Palette.tertiaryText)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: Timeline

private struct TimelineCard: View {
    let report: NightReport
    let events: [SoundEvent]
    let showsSparkles: Bool

    private var categories: [SoundCategory] {
        let present = Set(events.map(\.category))
        return SoundCategory.allCases.filter { present.contains($0) }
    }

    var body: some View {
        GlassCard(title: "Through the night", systemImage: "chart.bar.xaxis") {
            if events.isEmpty {
                Text("No sounds were detected.")
                    .font(.footnote)
                    .foregroundStyle(Palette.secondaryText)
            } else {
                Chart {
                    ForEach(events) { event in
                        // Short events get a minimum visible width.
                        let visualEnd = max(event.end, event.start.addingTimeInterval(report.duration / 160))
                        RectangleMark(
                            xStart: .value("Start", event.start),
                            xEnd: .value("End", visualEnd),
                            y: .value("Category", event.category.shortTitle),
                            height: .fixed(12)
                        )
                        .foregroundStyle(event.category.color.opacity(0.85))
                        .cornerRadius(6)
                        .annotation(position: .top, spacing: 1) {
                            if showsSparkles && report.peakEventIDs.contains(event.id) {
                                SparkleMark()
                            }
                        }
                        .accessibilityLabel(event.category.title)
                        .accessibilityValue("\(Format.time(event.start)), \(Format.duration(event.duration))")
                    }
                }
                .chartXScale(domain: report.start...max(report.end, report.start.addingTimeInterval(60)))
                .chartYScale(domain: categories.map(\.shortTitle))
                .chartXAxis {
                    AxisMarks(values: .stride(by: .hour, count: 2)) { _ in
                        AxisGridLine().foregroundStyle(Palette.silver.opacity(0.07))
                        AxisValueLabel(format: .dateTime.hour())
                            .foregroundStyle(Palette.secondaryText)
                    }
                }
                .chartYAxis {
                    AxisMarks { _ in
                        AxisValueLabel()
                            .foregroundStyle(Palette.secondaryText)
                    }
                }
                .frame(height: CGFloat(max(categories.count, 2)) * 30 + 30)
                .accessibilityLabel("Timeline of sounds through the night")

                ActivityStrip(hours: report.hours)
            }
        }
    }
}

/// A row of hour cells, brighter when the hour was busier.
private struct ActivityStrip: View {
    let hours: [HourBucket]

    var body: some View {
        let busiest = max(hours.map(\.activeSeconds).max() ?? 1, 1)
        HStack(spacing: 3) {
            ForEach(hours) { hour in
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(Palette.gold.opacity(0.08 + 0.6 * hour.activeSeconds / busiest))
                    .frame(height: 8)
                    .accessibilityElement()
                    .accessibilityLabel(Format.hourRange(hour.start))
                    .accessibilityValue("\(hour.eventCount) sounds, \(Format.minutes(hour.activeSeconds))")
            }
        }
    }
}

#Preview(traits: .sampleData) {
    @Previewable @Query(sort: \Night.start, order: .reverse) var nights: [Night]
    NavigationStack {
        if let night = nights.first { ReportView(night: night) }
    }
}
