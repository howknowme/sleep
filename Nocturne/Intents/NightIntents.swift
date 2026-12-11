import AppIntents
import Foundation
import Observation

/// Hands Siri / Shortcuts requests to the UI, which owns the model context and settings.
@MainActor
@Observable
final class IntentBridge {
    static let shared = IntentBridge()

    enum Request: Equatable {
        case startNight
        case stopNight
    }

    var pending: Request?
}

struct StartNightIntent: AppIntent {
    static let title: LocalizedStringResource = "Start night"
    static let description = IntentDescription("Opens Nocturne and starts listening with tonight's settings.")
    static let supportedModes: IntentModes = .foreground

    @MainActor
    func perform() async throws -> some IntentResult {
        IntentBridge.shared.pending = .startNight
        return .result()
    }
}

struct StopNightIntent: AppIntent {
    static let title: LocalizedStringResource = "Stop night"
    static let description = IntentDescription("Stops listening and opens the morning report.")
    static let supportedModes: IntentModes = .foreground

    @MainActor
    func perform() async throws -> some IntentResult {
        IntentBridge.shared.pending = .stopNight
        return .result()
    }
}

struct NocturneShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: StartNightIntent(),
            phrases: [
                "Start night in \(.applicationName)",
                "Start sleeping with \(.applicationName)",
            ],
            shortTitle: "Start night",
            systemImageName: "moon.stars"
        )
        AppShortcut(
            intent: StopNightIntent(),
            phrases: [
                "Stop night in \(.applicationName)",
                "Good morning \(.applicationName)",
            ],
            shortTitle: "Stop night",
            systemImageName: "sun.horizon"
        )
    }
}
