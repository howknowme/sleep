import SwiftData
import SwiftUI

enum AppTab: Hashable {
    case tonight, history, sounds, settings
}

struct RootView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(NightSessionController.self) private var session
    @Environment(DeviceMonitor.self) private var device
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase

    @State private var tab: AppTab = .tonight
    @State private var reportNight: Night?
    @State private var showBedside = false
    @State private var forceOnboarding = false

    var body: some View {
        ZStack {
            if !settings.hasCompletedOnboarding || forceOnboarding {
                OnboardingView {
                    withAnimation(.calm) {
                        settings.hasCompletedOnboarding = true
                        forceOnboarding = false
                    }
                }
                .transition(.opacity)
            } else if session.isActive && showBedside {
                RecordingView()
                    .transition(.opacity)
            } else {
                tabs
                    .transition(.opacity)
            }
        }
        .animation(.calm, value: showBedside)
        .animation(.calm, value: session.isActive)
        .fullScreenCover(item: $reportNight) { night in
            NavigationStack {
                ReportView(night: night)
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("Done", systemImage: "checkmark") { reportNight = nil }
                                .buttonStyle(.glassProminent)
                        }
                    }
            }
        }
        .onChange(of: session.isActive) { _, active in
            if active {
                // Let the Start button finish morphing into the status pill first.
                Task {
                    try? await Task.sleep(for: .seconds(1.4))
                    if session.isActive { showBedside = true }
                }
            } else {
                showBedside = false
            }
        }
        .onChange(of: session.finishedNightID) { _, id in
            guard let id else { return }
            session.finishedNightID = nil
            reportNight = fetchNight(id)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { device.refresh() }
        }
        .onChange(of: IntentBridge.shared.pending) { _, request in
            handleIntent(request)
        }
        .task { await launch() }
    }

    private var tabs: some View {
        TabView(selection: $tab) {
            Tab("Tonight", systemImage: "moon.stars", value: AppTab.tonight) {
                NavigationStack { TonightView() }
            }
            Tab("Nights", systemImage: "calendar", value: AppTab.history) {
                NavigationStack { HistoryView() }
            }
            Tab("Sounds", systemImage: "waveform", value: AppTab.sounds) {
                NavigationStack { SoundsLibraryView() }
            }
            Tab("Settings", systemImage: "gearshape", value: AppTab.settings) {
                NavigationStack { SettingsView() }
            }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
    }

    private func fetchNight(_ id: UUID) -> Night? {
        let descriptor = FetchDescriptor<Night>(predicate: #Predicate { $0.id == id })
        return try? context.fetch(descriptor).first
    }

    /// Siri / Shortcuts: start or stop a night with the current settings.
    private func handleIntent(_ request: IntentBridge.Request?) {
        guard let request, settings.hasCompletedOnboarding else { return }
        IntentBridge.shared.pending = nil
        switch request {
        case .startNight:
            guard !session.isActive else { return }
            let options = NightSessionController.StartOptions(
                delayMinutes: settings.startDelayMinutes,
                stopAt: settings.stopAtWakeTime ? settings.nextWakeDate() : nil,
                notifyAtStop: settings.notifyAtWake
            )
            Task { await session.start(options: options, settings: settings, context: context) }
        case .stopNight:
            session.stop()
        }
    }

    private func launch() async {
        device.start()
        DataMaintenance.closeOrphanedNights(in: context, except: session.activeNightID)
        DataMaintenance.applyRetention(days: settings.retentionDays, in: context)
        handleIntent(IntentBridge.shared.pending)

        let options = LaunchOptions.current
        guard options.isDemo else { return }
        settings.hasCompletedOnboarding = true
        let night = await DemoMode.ensureDemoNight(in: context)

        switch options.screen {
        case .onboarding:
            forceOnboarding = true
        case .tonight, .none:
            tab = .tonight
        case .history:
            tab = .history
        case .settings:
            tab = .settings
        case .sounds:
            tab = .sounds
        case .report:
            reportNight = night
        case .recording:
            session.startDemoSession(nightID: night?.id)
            showBedside = true
        }
    }
}

/// Demo-mode helpers: synthetic nights and synthetic audio only.
@MainActor
enum DemoMode {
    /// Returns the most recent demo night, creating a fortnight of demo data if there is none.
    @discardableResult
    static func ensureDemoNight(in context: ModelContext) async -> Night? {
        var descriptor = FetchDescriptor<Night>(predicate: #Predicate { $0.isDemo }, sortBy: [SortDescriptor(\.start, order: .reverse)])
        descriptor.fetchLimit = 1
        if let existing = try? context.fetch(descriptor).first { return existing }
        let result = DemoDataGenerator.populate(context)
        // Synthesise the audio in the background so the screens appear immediately.
        let jobs = result.jobs
        Task.detached(priority: .utility) { await DemoDataGenerator.writeClips(jobs) }
        await Task.yield()
        return result.night
    }

    static func removeDemoData(in context: ModelContext) {
        let descriptor = FetchDescriptor<Night>(predicate: #Predicate { $0.isDemo })
        for night in (try? context.fetch(descriptor)) ?? [] {
            DataMaintenance.delete(night, in: context)
        }
    }
}
