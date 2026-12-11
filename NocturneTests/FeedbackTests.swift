import Foundation
import Testing
@testable import Nocturne

@Suite("Feedback tuning")
@MainActor
struct FeedbackTests {
    private func makeSettings() -> AppSettings {
        let suite = "nocturne.tests.\(UUID().uuidString)"
        return AppSettings(defaults: UserDefaults(suiteName: suite)!)
    }

    @Test("Reporting a false positive lowers that category's sensitivity only")
    func falsePositiveLowersSensitivity() {
        let settings = makeSettings()
        settings.recordFalsePositive(.snoring)
        #expect(abs(settings.sensitivity(for: .snoring) - (0.5 - AppSettings.feedbackStep)) < 1e-9)
        #expect(settings.sensitivity(for: .coughing) == 0.5)
        #expect(settings.tuning.threshold(for: .snoring, noiseFloorDB: nil) > SoundCategory.snoring.baseThreshold)
    }

    @Test("Sensitivity never drops below zero")
    func clampsAtZero() {
        let settings = makeSettings()
        for _ in 0..<40 { settings.recordFalsePositive(.movement) }
        #expect(settings.sensitivity(for: .movement) == 0)
    }

    @Test("Settings persist across instances")
    func persists() {
        let suite = "nocturne.tests.\(UUID().uuidString)"
        let first = AppSettings(defaults: UserDefaults(suiteName: suite)!)
        first.recordFalsePositive(.sleepTalking)
        first.setEnabled(false, for: .movement)
        let second = AppSettings(defaults: UserDefaults(suiteName: suite)!)
        #expect(second.sensitivity(for: .sleepTalking) < 0.5)
        #expect(!second.isEnabled(.movement))
    }
}
