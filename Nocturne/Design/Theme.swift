import SwiftUI

/// Visual theme. "Winter" adds snowfall, sparkles and a faint frost; "Night" is the neutral alternative.
struct NocturneTheme: Equatable, Sendable {
    let isWinter: Bool
    let backgroundTop: Color
    let backgroundBottom: Color
    let auroraPrimary: Color
    let auroraSecondary: Color

    static let winter = NocturneTheme(
        isWinter: true,
        backgroundTop: Color(red: 0.063, green: 0.090, blue: 0.227),
        backgroundBottom: Color(red: 0.024, green: 0.035, blue: 0.110),
        auroraPrimary: Palette.teal,
        auroraSecondary: Palette.violet
    )

    static let night = NocturneTheme(
        isWinter: false,
        backgroundTop: Color(red: 0.067, green: 0.075, blue: 0.137),
        backgroundBottom: Color(red: 0.027, green: 0.031, blue: 0.067),
        auroraPrimary: Color(red: 0.30, green: 0.40, blue: 0.62),
        auroraSecondary: Color(red: 0.34, green: 0.30, blue: 0.55)
    )
}

enum Palette {
    /// Champagne gold — the primary accent.
    static let gold = Color(red: 0.890, green: 0.800, blue: 0.620)
    /// Cool silver-white for text and quiet highlights.
    static let silver = Color(red: 0.900, green: 0.925, blue: 0.965)
    static let teal = Color(red: 0.310, green: 0.640, blue: 0.650)
    static let violet = Color(red: 0.520, green: 0.450, blue: 0.820)
    /// Deep wine red — used sparingly, only for rare highlights.
    static let wine = Color(red: 0.600, green: 0.180, blue: 0.290)
    static let ink = Color(red: 0.035, green: 0.050, blue: 0.130)
    /// Solid surface used when Reduce Transparency is on.
    static let solidSurface = Color(red: 0.095, green: 0.115, blue: 0.205)

    static let primaryText = silver
    static let secondaryText = silver.opacity(0.68)
    static let tertiaryText = silver.opacity(0.45)
}

extension SoundCategory {
    var color: Color {
        switch self {
        case .sleepTalking: Palette.gold
        case .snoring: Palette.violet
        case .coughing: Palette.teal
        case .sneezing: Color(red: 0.55, green: 0.78, blue: 0.90)
        case .laughterCrying: Color(red: 0.86, green: 0.62, blue: 0.74)
        case .breathing: Palette.wine.mix(with: .white, by: 0.18)
        case .movement: Color(red: 0.55, green: 0.60, blue: 0.75)
        case .doorFootsteps: Color(red: 0.80, green: 0.70, blue: 0.55)
        case .flatulence: Color(red: 0.93, green: 0.78, blue: 0.45)
        case .loudNoise: Palette.silver
        }
    }
}

extension EnvironmentValues {
    @Entry var nocturneTheme: NocturneTheme = .winter
}

// MARK: Typography

extension Font {
    /// New York serif for large, editorial headings. Scales with Dynamic Type.
    static func editorial(_ style: Font.TextStyle, weight: Font.Weight = .regular) -> Font {
        .system(style, design: .serif, weight: weight)
    }

    /// SF Pro Rounded for numbers.
    static func numeric(_ style: Font.TextStyle, weight: Font.Weight = .medium) -> Font {
        .system(style, design: .rounded, weight: weight).monospacedDigit()
    }
}

// MARK: Motion

extension Animation {
    /// Calm, slow spring with no overshoot.
    static let calm = Animation.spring(duration: 0.7, bounce: 0.05)
    static let slowMorph = Animation.spring(duration: 0.9, bounce: 0.08)
}

// MARK: Formatting

enum Format {
    static func duration(_ seconds: TimeInterval, style: DateComponentsFormatter.UnitsStyle = .abbreviated) -> String {
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = style
        formatter.allowedUnits = seconds >= 3600 ? [.hour, .minute] : seconds >= 60 ? [.minute, .second] : [.second]
        formatter.maximumUnitCount = 2
        return formatter.string(from: max(seconds, 0)) ?? "0s"
    }

    static func minutes(_ seconds: TimeInterval) -> String {
        let minutes = Int((seconds / 60).rounded())
        if seconds > 0 && minutes < 1 { return L("<1 min") }
        return L("\(minutes) min")
    }

    static func bytes(_ value: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: value, countStyle: .file)
    }

    static func time(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }

    static func hourRange(_ start: Date) -> String {
        let end = start.addingTimeInterval(3600)
        return "\(start.formatted(.dateTime.hour().minute())) – \(end.formatted(.dateTime.hour().minute()))"
    }

    /// "Thursday, December 10" / "Четверг, 10 декабря" — first letter capitalised for headings.
    static func nightTitle(_ start: Date) -> String {
        let text = start.formatted(.dateTime.weekday(.wide).day().month(.wide))
        return text.prefix(1).uppercased() + text.dropFirst()
    }
}
