import SwiftData
import SwiftUI

/// Every saved sound from every night in one place, with filters and "play all".
struct SoundsLibraryView: View {
    @Query(sort: \SoundEvent.start, order: .reverse) private var events: [SoundEvent]
    @Environment(ClipPlayer.self) private var player
    @Environment(NightSessionController.self) private var session
    @Environment(\.modelContext) private var context

    @State private var filter: Filter = .all

    enum Filter: Hashable {
        case all
        case favorites
        case category(SoundCategory)
    }

    private var filtered: [SoundEvent] {
        switch filter {
        case .all: events
        case .favorites: events.filter(\.isFavorite)
        case .category(let category): events.filter { $0.category == category }
        }
    }

    /// Categories that actually have sounds, in display order.
    private var presentCategories: [SoundCategory] {
        let present = Set(events.map(\.category))
        return SoundCategory.allCases.filter(present.contains)
    }

    var body: some View {
        let shown = filtered
        ScrollView {
            // Lazy: a library can hold hundreds of clips, so rows are built only as they scroll in.
            LazyVStack(alignment: .leading, spacing: 12) {
                header(shown)

                if events.isEmpty {
                    emptyState
                } else {
                    filterBar
                        .padding(.bottom, 4)
                    if shown.isEmpty {
                        Text("Nothing here yet.")
                            .font(.callout)
                            .foregroundStyle(Palette.secondaryText)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 40)
                    } else {
                        ForEach(groups(shown), id: \.key) { group in
                            Text(Format.nightTitle(group.key).uppercased())
                                .font(.caption.weight(.semibold))
                                .tracking(1.2)
                                .foregroundStyle(Palette.gold.opacity(0.85))
                                .padding(.top, 10)
                                .accessibilityAddTraits(.isHeader)
                            ForEach(group.events) { event in
                                EventRow(event: event) { delete(event) }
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
        .animation(.calm, value: filter)
        .onChange(of: presentCategories) { _, categories in
            if case .category(let category) = filter, !categories.contains(category) { filter = .all }
        }
    }

    // MARK: Header

    private func header(_ shown: [SoundEvent]) -> some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 6) {
                Text("All sounds")
                    .font(.editorial(.largeTitle))
                    .foregroundStyle(Palette.primaryText)
                    .accessibilityAddTraits(.isHeader)
                if !shown.isEmpty {
                    Text("\(shown.count) sounds · \(Format.minutes(shown.reduce(0) { $0 + $1.duration }))")
                        .font(.numeric(.subheadline, weight: .regular))
                        .foregroundStyle(Palette.secondaryText)
                }
            }
            Spacer()
            if !shown.isEmpty { playAllButton(shown) }
        }
        .padding(.top, 24)
    }

    private func playAllButton(_ shown: [SoundEvent]) -> some View {
        Button {
            if player.isPlayingAll {
                player.stop()
            } else {
                // Oldest first, so a night plays back in the order it happened.
                let queue = shown.reversed().map { (id: $0.id, url: $0.clipURL) }
                player.playAll(queue, allowSessionChange: !session.isActive || session.isDemoSession)
            }
        } label: {
            Label(player.isPlayingAll ? L("Stop") : L("Play all"),
                  systemImage: player.isPlayingAll ? "stop.fill" : "play.fill")
                .font(.callout.weight(.semibold))
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(.glassProminent)
        .tint(Palette.gold.opacity(0.85))
    }

    // MARK: Filters

    private var filterBar: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                filterButton(.all) {
                    Text("All").font(.footnote.weight(.medium))
                }
                if events.contains(where: \.isFavorite) {
                    filterButton(.favorites) {
                        Label("Favorites", systemImage: "star.fill").font(.footnote.weight(.medium))
                    }
                }
                ForEach(presentCategories) { category in
                    Button {
                        filter = .category(category)
                    } label: {
                        CategoryChip(category: category, isSelected: filter == .category(category), compact: true)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(filter == .category(category) ? .isSelected : [])
                }
            }
            .padding(.vertical, 2)
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
    }

    private func filterButton(_ value: Filter, @ViewBuilder label: () -> some View) -> some View {
        let selected = filter == value
        return Button {
            filter = value
        } label: {
            label()
                .foregroundStyle(selected ? Palette.primaryText : Palette.tertiaryText)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .glassSurface(in: Capsule(), tint: selected ? Palette.gold.opacity(0.18) : nil)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: Grouping & actions

    private struct NightGroup {
        let key: Date
        let events: [SoundEvent]
    }

    /// Groups sounds by the night they belong to, newest night first.
    private func groups(_ events: [SoundEvent]) -> [NightGroup] {
        var order: [Date] = []
        var buckets: [Date: [SoundEvent]] = [:]
        for event in events {
            let key = event.night?.start ?? Calendar.current.startOfDay(for: event.start)
            if buckets[key] == nil { order.append(key) }
            buckets[key, default: []].append(event)
        }
        return order.map { NightGroup(key: $0, events: buckets[$0] ?? []) }
    }

    private func delete(_ event: SoundEvent) {
        withAnimation(.calm) {
            if player.isCurrent(event.id) { player.stop() }
            DataMaintenance.delete(event, in: context)
        }
    }

    private var emptyState: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 12) {
                Image(systemName: "waveform")
                    .font(.largeTitle)
                    .foregroundStyle(Palette.gold)
                Text("No sounds yet")
                    .font(.editorial(.title2))
                    .foregroundStyle(Palette.primaryText)
                Text("Sounds from every night will gather here, so you can listen to them all in one place.")
                    .font(.callout)
                    .foregroundStyle(Palette.secondaryText)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

#Preview(traits: .sampleData) {
    NavigationStack { SoundsLibraryView() }
}
