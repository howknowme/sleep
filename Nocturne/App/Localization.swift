import Foundation

/// Looks up a localized string. Use for text passed around as `String`;
/// SwiftUI string literals (`Text("…")`, `Button("…")`) are localized automatically.
/// Translations live in `Resources/<lang>.lproj/Localizable.strings`.
func L(_ value: String.LocalizationValue) -> String {
    String(localized: value)
}
