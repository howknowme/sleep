import Charts
import SwiftData
import SwiftUI

struct HistoryView: View {
    @Query(sort: \Night.start, order: .reverse) private var nights: [Night]
    @Environment(\.modelContext) private var context
    @State private var isLoadingDemo = false

    private var finishedNights: [Night] { nights.filter { $0.end != nil } }

    var body: some View {
        let nights = finishedNights
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Text("Your nights")
                    .font(.editorial(.largeTitle))
                    .foregroundStyle(Palette.primaryText)
                    .padding(.top, 24)
                    .accessibilityAddTraits(.isHeader)

                if nights.isEmpty {
                    emptyState
                } else {
                    TrendCard(points: ReportBuilder.trend(nights.prefix(30).map {
                        ReportBuilder.NightInput(start: $0.start, events: $0.samples)
                    }))
                    ForEach(ReportBuilder.groupByWeek(nights, date: \.start)) { week in
                        VStack(alignment: .leading, spacing: 10) {
                            Text(weekTitle(week.weekStart))
                                .font(.caption.weight(.semibold))
                                .tracking(1.2)
                                .foregroundStyle(Palette.gold.opacity(0.85))
                                .accessibilityAddTraits(.isHeader)
                            ForEach(week.items) { night in
                                NavigationLink(value: night) { NightRow(night: night) }
                                    .buttonStyle(.plain)
                                    .contextMenu {
                                        Button("Delete night", systemImage: "trash", role: .destructive) {
                                            withAnimation(.calm) { DataMaintenance.delete(night, in: context) }
                                        }
                                    }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 32)
        }
        .scrollIndicators(.hidden)
        .background(NightBackground())
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(for: Night.self) { ReportView(night: $0) }
    }

    private var emptyState: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 12) {
                Image(systemName: "moon.stars")
                    .font(.largeTitle)
                    .foregroundStyle(Palette.gold)
                    .accessibilityHidden(true)
                Text("No nights yet")
                    .font(.editorial(.title2))
                    .foregroundStyle(Palette.primaryText)
                Text("Start a night from the Tonight tab. Your morning reports will gather here, week by week.")
                    .font(.subheadline)
                    .foregroundStyle(Palette.secondaryText)
                Button {
                    isLoadingDemo = true
                    Task {
                        await DemoMode.ensureDemoNight(in: context)
                        isLoadingDemo = false
                    }
                } label: {
                    Label(isLoadingDemo ? L("Preparing…") : L("Explore a demo night"), systemImage: "sparkles")
                }
                .buttonStyle(.glass)
                .disabled(isLoadingDemo)
            }
        }
    }

    private func weekTitle(_ start: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDate(start, equalTo: .now, toGranularity: .weekOfYear) { return L("This week").uppercased() }
        let end = calendar.date(byAdding: .day, value: 6, to: start) ?? start
        return "\(start.formatted(.dateTime.day().month(.abbreviated))) – \(end.formatted(.dateTime.day().month(.abbreviated)))".uppercased()
    }
}

private struct TrendCard: View {
    let points: [TrendPoint]

    private struct Value: Identifiable {
        let date: Date
        let minutes: Double
        var id: Date { date }
    }

    private struct Series: Identifiable {
        let id: String
        let name: String
        let values: [Value]
    }

    private var series: [Series] {
        [
            Series(id: "snoring", name: SoundCategory.snoring.title, values: points.map { Value(date: $0.night, minutes: $0.snoringMinutes) }),
            Series(id: "talking", name: SoundCategory.sleepTalking.title, values: points.map { Value(date: $0.night, minutes: $0.talkingMinutes) }),
        ]
    }

    var body: some View {
        GlassCard(title: "Trends", systemImage: "chart.line.uptrend.xyaxis") {
            Chart {
                ForEach(series) { line in
                    ForEach(line.values) { value in
                        LineMark(x: .value("Night", value.date, unit: .day), y: .value("Minutes", value.minutes))
                            .foregroundStyle(by: .value("Series", line.name))
                            .interpolationMethod(.catmullRom)
                            .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
                            .accessibilityLabel("\(line.name), \(value.date.formatted(date: .abbreviated, time: .omitted))")
                            .accessibilityValue("\(Int(value.minutes.rounded())) minutes")
                        PointMark(x: .value("Night", value.date, unit: .day), y: .value("Minutes", value.minutes))
                            .foregroundStyle(by: .value("Series", line.name))
                            .symbolSize(14)
                    }
                }
            }
            .chartForegroundStyleScale([SoundCategory.snoring.title: SoundCategory.snoring.color, SoundCategory.sleepTalking.title: SoundCategory.sleepTalking.color])
            .chartLegend(position: .bottom, alignment: .leading)
            .chartXAxis {
                AxisMarks(values: .stride(by: .day, count: 7)) { _ in
                    AxisGridLine().foregroundStyle(Palette.silver.opacity(0.07))
                    AxisValueLabel(format: .dateTime.day().month(.abbreviated))
                        .foregroundStyle(Palette.secondaryText)
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading) { _ in
                    AxisGridLine().foregroundStyle(Palette.silver.opacity(0.07))
                    AxisValueLabel().foregroundStyle(Palette.secondaryText)
                }
            }
            .chartYAxisLabel("min", position: .topLeading)
            .frame(height: 180)
            .accessibilityLabel("Minutes of snoring and sleep talking per night")

            if let last = points.last {
                HStack(spacing: 24) {
                    MetricView(value: "\(Int(last.snoringMinutes.rounded()))", caption: L("min snoring last night"), accent: SoundCategory.snoring.color)
                    MetricView(value: "\(Int(last.talkingMinutes.rounded()))", caption: L("min talking"), accent: SoundCategory.sleepTalking.color)
                }
            }
        }
    }
}

private struct NightRow: View {
    let night: Night

    var body: some View {
        let samples = night.samples
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(night.start.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))
                    .font(.editorial(.headline))
                    .foregroundStyle(Palette.primaryText)
                Text("\(Format.time(night.start)) – \(Format.time(night.effectiveEnd)) · \(samples.count) sounds")
                    .font(.footnote)
                    .foregroundStyle(Palette.secondaryText)
                CategoryBar(samples: samples)
                    .frame(height: 5)
                    .padding(.top, 4)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .foregroundStyle(Palette.tertiaryText)
                .accessibilityHidden(true)
        }
        .padding(16)
        .glassSurface(cornerRadius: 24, interactive: true)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens the morning report")
    }
}

/// Proportional strip of time per category.
private struct CategoryBar: View {
    let samples: [EventSample]

    private struct Share: Identifiable {
        let category: SoundCategory
        let total: TimeInterval
        var id: SoundCategory { category }
    }

    var body: some View {
        let totals = SoundCategory.allCases.compactMap { category -> Share? in
            let total = samples.filter { $0.category == category }.reduce(0) { $0 + $1.duration }
            return total > 0 ? Share(category: category, total: total) : nil
        }
        let sum = max(totals.reduce(0) { $0 + $1.total }, 1)
        GeometryReader { proxy in
            HStack(spacing: 2) {
                ForEach(totals) { share in
                    Capsule()
                        .fill(share.category.color.opacity(0.8))
                        .frame(width: max(proxy.size.width * share.total / sum - 2, 2))
                }
            }
        }
        .accessibilityHidden(true)
    }
}

#Preview(traits: .sampleData) {
    NavigationStack { HistoryView() }
}
