import Foundation
import Observation

/// User preferences, persisted in UserDefaults.
@MainActor
@Observable
final class AppSettings {
    @ObservationIgnored private let defaults: UserDefaults

    var hasCompletedOnboarding: Bool { didSet { defaults.set(hasCompletedOnboarding, forKey: Key.onboarding) } }
    var winterTheme: Bool { didSet { defaults.set(winterTheme, forKey: Key.winter) } }
    /// 0 keeps clips forever.
    var retentionDays: Int { didSet { defaults.set(retentionDays, forKey: Key.retention) } }
    var transcriptionEnabled: Bool { didSet { defaults.set(transcriptionEnabled, forKey: Key.transcription) } }
    /// "system", "en-US" or "ru-RU".
    var transcriptionLanguage: String { didSet { defaults.set(transcriptionLanguage, forKey: Key.language) } }
    var startDelayMinutes: Int { didSet { defaults.set(startDelayMinutes, forKey: Key.delay) } }
    var stopAtWakeTime: Bool { didSet { defaults.set(stopAtWakeTime, forKey: Key.wakeEnabled) } }
    var wakeMinutesSinceMidnight: Int { didSet { defaults.set(wakeMinutesSinceMidnight, forKey: Key.wakeTime) } }
    var notifyAtWake: Bool { didSet { defaults.set(notifyAtWake, forKey: Key.notify) } }
    var enabledCategories: Set<SoundCategory> {
        didSet { defaults.set(enabledCategories.map(\.rawValue).sorted(), forKey: Key.enabled) }
    }
    var sensitivities: [SoundCategory: Double] {
        didSet {
            let raw = Dictionary(uniqueKeysWithValues: sensitivities.map { ($0.key.rawValue, $0.value) })
            defaults.set(raw, forKey: Key.sensitivity)
        }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        hasCompletedOnboarding = defaults.bool(forKey: Key.onboarding)
        winterTheme = defaults.object(forKey: Key.winter) as? Bool ?? true
        retentionDays = defaults.object(forKey: Key.retention) as? Int ?? 30
        transcriptionEnabled = defaults.bool(forKey: Key.transcription)
        transcriptionLanguage = defaults.string(forKey: Key.language) ?? "system"
        startDelayMinutes = defaults.integer(forKey: Key.delay)
        stopAtWakeTime = defaults.bool(forKey: Key.wakeEnabled)
        wakeMinutesSinceMidnight = defaults.object(forKey: Key.wakeTime) as? Int ?? 7 * 60
        notifyAtWake = defaults.object(forKey: Key.notify) as? Bool ?? true
        if let raw = defaults.stringArray(forKey: Key.enabled) {
            var enabled = Set(raw.compactMap(SoundCategory.init(rawValue:)))
            // Categories added in an app update start switched on.
            let known = Set((defaults.stringArray(forKey: Key.known) ?? Self.originalCategories).compactMap(SoundCategory.init(rawValue:)))
            enabled.formUnion(Set(SoundCategory.allCases).subtracting(known))
            enabledCategories = enabled
        } else {
            enabledCategories = Set(SoundCategory.allCases)
        }
        defaults.set(SoundCategory.allCases.map(\.rawValue), forKey: Key.known)
        let rawSensitivity = defaults.dictionary(forKey: Key.sensitivity) as? [String: Double] ?? [:]
        var parsed: [SoundCategory: Double] = [:]
        for (key, value) in rawSensitivity {
            if let category = SoundCategory(rawValue: key) { parsed[category] = value }
        }
        sensitivities = parsed
    }

    /// Detection settings snapshot for the audio pipeline.
    var tuning: DetectionTuning {
        DetectionTuning(enabled: enabledCategories, sensitivity: sensitivities)
    }

    func sensitivity(for category: SoundCategory) -> Double { sensitivities[category] ?? 0.5 }

    func setSensitivity(_ value: Double, for category: SoundCategory) {
        sensitivities[category] = min(max(value, 0), 1)
    }

    func isEnabled(_ category: SoundCategory) -> Bool { enabledCategories.contains(category) }

    /// Step applied when the user says a detection was wrong.
    static let feedbackStep = 0.05

    /// The user said a sound was not really `category`: make that category a little less eager.
    func recordFalsePositive(_ category: SoundCategory) {
        setSensitivity(sensitivity(for: category) - Self.feedbackStep, for: category)
    }

    func setEnabled(_ enabled: Bool, for category: SoundCategory) {
        if enabled { enabledCategories.insert(category) } else { enabledCategories.remove(category) }
    }

    var resolvedTranscriptionLocale: String {
        TranscriptionService.resolvedLocaleIdentifier(for: transcriptionLanguage)
    }

    /// The next occurrence of the wake time after `date`.
    func nextWakeDate(after date: Date = .now, calendar: Calendar = .current) -> Date {
        let components = DateComponents(hour: wakeMinutesSinceMidnight / 60, minute: wakeMinutesSinceMidnight % 60)
        return calendar.nextDate(after: date, matching: components, matchingPolicy: .nextTime) ?? date.addingTimeInterval(8 * 3600)
    }

    var wakeTimeBinding: Date {
        get {
            let calendar = Calendar.current
            return calendar.date(bySettingHour: wakeMinutesSinceMidnight / 60, minute: wakeMinutesSinceMidnight % 60,
                                 second: 0, of: .now) ?? .now
        }
        set {
            let parts = Calendar.current.dateComponents([.hour, .minute], from: newValue)
            wakeMinutesSinceMidnight = (parts.hour ?? 7) * 60 + (parts.minute ?? 0)
        }
    }

    func resetAll() {
        for key in Key.all { defaults.removeObject(forKey: key) }
        winterTheme = true
        retentionDays = 30
        transcriptionEnabled = false
        transcriptionLanguage = "system"
        startDelayMinutes = 0
        stopAtWakeTime = false
        wakeMinutesSinceMidnight = 7 * 60
        notifyAtWake = true
        enabledCategories = Set(SoundCategory.allCases)
        sensitivities = [:]
        defaults.set(true, forKey: Key.onboarding)
    }

    /// The categories of version 1.0, before `Key.known` was stored.
    private static let originalCategories = ["sleepTalking", "snoring", "coughing", "sneezing", "laughterCrying",
                                             "breathing", "movement", "doorFootsteps", "loudNoise"]

    private enum Key {
        static let onboarding = "settings.onboardingDone"
        static let winter = "settings.winterTheme"
        static let retention = "settings.retentionDays"
        static let transcription = "settings.transcription"
        static let language = "settings.transcriptionLanguage"
        static let delay = "settings.startDelay"
        static let wakeEnabled = "settings.stopAtWake"
        static let wakeTime = "settings.wakeTime"
        static let notify = "settings.notifyAtWake"
        static let enabled = "settings.enabledCategories"
        static let sensitivity = "settings.sensitivity"
        static let known = "settings.knownCategories"
        static let all = [onboarding, winter, retention, transcription, language, delay, wakeEnabled, wakeTime, notify, enabled, sensitivity, known]
    }
}
