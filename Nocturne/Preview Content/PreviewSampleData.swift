import SwiftData
import SwiftUI

/// In-memory sample data and environment for SwiftUI previews.
struct SampleData: PreviewModifier {
    static func makeSharedContext() throws -> ModelContainer {
        let schema = Schema([Night.self, SoundEvent.self])
        let container = try ModelContainer(for: schema, configurations: [ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)])
        let context = ModelContext(container)
        DemoDataGenerator.populate(context, history: 14, withAudio: false)
        return container
    }

    func body(content: Content, context: ModelContainer) -> some View {
        content
            .modelContainer(context)
            .environment(AppSettings(defaults: UserDefaults(suiteName: "preview") ?? .standard))
            .environment(NightSessionController())
            .environment(DeviceMonitor())
            .environment(ClipPlayer())
            .environment(\.nocturneTheme, .winter)
            .preferredColorScheme(.dark)
            .tint(Palette.gold)
    }
}

extension PreviewTrait where T == Preview.ViewTraits {
    @MainActor static var sampleData: Self = .modifier(SampleData())
}
