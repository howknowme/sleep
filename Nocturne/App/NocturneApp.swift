import SwiftData
import SwiftUI

@main
struct NocturneApp: App {
    @State private var settings = AppSettings()
    @State private var session = NightSessionController()
    @State private var device = DeviceMonitor()
    @State private var player = ClipPlayer()
    private let container: ModelContainer

    init() {
        container = Self.makeContainer(inMemory: LaunchOptions.current.isDemo && LaunchOptions.current.useEphemeralStore)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(settings)
                .environment(session)
                .environment(device)
                .environment(player)
                .environment(\.nocturneTheme, settings.winterTheme ? .winter : .night)
                .preferredColorScheme(.dark)
                .tint(Palette.gold)
        }
        .modelContainer(container)
    }

    static func makeContainer(inMemory: Bool) -> ModelContainer {
        let schema = Schema([Night.self, SoundEvent.self])
        // SwiftData expects Application Support to exist on first launch.
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        let configuration = ModelConfiguration(schema: schema, isStoredInMemoryOnly: inMemory)
        do {
            return try ModelContainer(for: schema, configurations: [configuration])
        } catch {
            // Fall back to memory so the app still opens; data from this run will not persist.
            let fallback = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
            do {
                return try ModelContainer(for: schema, configurations: [fallback])
            } catch {
                fatalError("SwiftData is unavailable: \(error)")
            }
        }
    }
}

/// Launch arguments for demo mode and screenshots, e.g.
/// `-NocturneDemo YES -NocturneScreen report`.
struct LaunchOptions: Sendable {
    enum Screen: String, Sendable {
        case onboarding, tonight, recording, report, history, sounds, settings
    }

    let isDemo: Bool
    let screen: Screen?
    let useEphemeralStore: Bool

    static let current: LaunchOptions = {
        let defaults = UserDefaults.standard
        return LaunchOptions(
            isDemo: defaults.bool(forKey: "NocturneDemo"),
            screen: defaults.string(forKey: "NocturneScreen").flatMap(Screen.init(rawValue:)),
            useEphemeralStore: defaults.bool(forKey: "NocturneEphemeral")
        )
    }()
}
