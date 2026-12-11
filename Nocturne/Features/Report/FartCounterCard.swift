import SwiftUI

/// Tonight's fart count compared with earlier nights.
struct FartStats: Equatable {
    let tonight: Int
    /// Counts from earlier nights, newest first.
    let earlier: [Int]

    var average: Double? {
        earlier.isEmpty ? nil : Double(earlier.reduce(0, +)) / Double(earlier.count)
    }

    var record: Int? { earlier.max() }

    enum Verdict: Equatable {
        case zero, firstNight, newRecord, more, usual, fewer
    }

    var verdict: Verdict {
        if tonight == 0 { return .zero }
        guard let average, let record else { return .firstNight }
        if tonight > record { return .newRecord }
        if Double(tonight) >= average + 1 { return .more }
        if Double(tonight) <= average - 1 { return .fewer }
        return .usual
    }
}

/// A playful counter for the farts category. Tapping it filters the list below.
struct FartCounterCard: View {
    let stats: FartStats
    var onTap: () -> Void

    @State private var bounce = 0

    private var tint: Color { SoundCategory.flatulence.color }

    var body: some View {
        Button {
            bounce += 1
            onTap()
        } label: {
            HStack(alignment: .center, spacing: 16) {
                ZStack {
                    Circle()
                        .fill(tint.opacity(0.16))
                    Image(systemName: SoundCategory.flatulence.symbol)
                        .font(.system(size: 26, weight: .medium))
                        .foregroundStyle(tint)
                        .symbolEffect(.bounce, value: bounce)
                }
                .frame(width: 58, height: 58)

                VStack(alignment: .leading, spacing: 4) {
                    Text("Farts tonight")
                        .font(.caption.weight(.semibold))
                        .tracking(1.0)
                        .foregroundStyle(tint.opacity(0.9))
                    Text(stats.tonight, format: .number)
                        .font(.numeric(.largeTitle, weight: .semibold))
                        .foregroundStyle(Palette.primaryText)
                        .contentTransition(.numericText())
                    Text(verdictText)
                        .font(.footnote)
                        .foregroundStyle(Palette.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                if let record = stats.record, stats.tonight > 0 {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("Record")
                            .font(.caption2)
                            .foregroundStyle(Palette.tertiaryText)
                        Text(max(record, stats.tonight), format: .number)
                            .font(.numeric(.title3))
                            .foregroundStyle(stats.verdict == .newRecord ? Palette.gold : Palette.secondaryText)
                    }
                }
            }
            .padding(18)
            .glassSurface(cornerRadius: 26, tint: tint.opacity(0.08), interactive: true)
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.impact(weight: .light), trigger: bounce)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(L("Farts tonight: \(stats.tonight)"))
        .accessibilityValue(verdictText)
        .accessibilityHint(L("Shows only these sounds"))
    }

    private var verdictText: String {
        switch stats.verdict {
        case .zero: L("Not a single one. Impeccable.")
        case .firstNight: L("The first count. Let’s see how the next nights go.")
        case .newRecord: L("A new record!")
        case .more: L("More than usual.")
        case .fewer: L("Fewer than usual.")
        case .usual: L("About as usual.")
        }
    }
}

#Preview {
    VStack(spacing: 16) {
        FartCounterCard(stats: FartStats(tonight: 4, earlier: [1, 2, 3])) {}
        FartCounterCard(stats: FartStats(tonight: 0, earlier: [1, 2])) {}
    }
    .padding()
    .background(NightBackground())
}
