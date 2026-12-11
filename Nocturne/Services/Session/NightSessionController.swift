import AVFoundation
import Foundation
import Observation
import SwiftData
import UserNotifications

enum SessionPhase: Equatable, Sendable {
    case idle
    /// Smart start: audio is running but nothing is analysed until `until`.
    case waiting(until: Date)
    case calibrating(progress: Double)
    case listening
    case interrupted
}

enum SessionError: LocalizedError, Equatable, Identifiable {
    case microphoneDenied
    case lowStorage
    case audioUnavailable(String)
    case classifierUnavailable(String)
    case interruptionNotResumed

    var id: String { title }

    var title: String {
        switch self {
        case .microphoneDenied: L("Microphone access is off")
        case .lowStorage: L("Not enough free space")
        case .audioUnavailable: L("Recording unavailable")
        case .classifierUnavailable: L("Sound recognition paused")
        case .interruptionNotResumed: L("Recording was interrupted")
        }
    }

    var errorDescription: String? {
        switch self {
        case .microphoneDenied:
            L("Nocturne needs the microphone to listen at night. You can turn it on in Settings › Privacy › Microphone.")
        case .lowStorage:
            L("Recording needs at least 500 MB free. Free up some space or shorten clip retention.")
        case .audioUnavailable(let detail):
            detail
        case .classifierUnavailable(let detail):
            L("Loud sounds are still captured, but categories may be missing. \(detail)")
        case .interruptionNotResumed:
            L("Another app took over the microphone and recording could not resume.")
        }
    }
}

/// Orchestrates a night: permissions, audio session, recorder, timers, persistence.
@MainActor
@Observable
final class NightSessionController {
    private(set) var phase: SessionPhase = .idle
    private(set) var activeNightID: UUID?
    private(set) var nightStart: Date?
    private(set) var eventCount = 0
    /// Farts heard so far tonight, for the bedside counter.
    private(set) var fartCount = 0
    private(set) var lastEventCategory: SoundCategory?
    private(set) var status: RecorderStatus?
    private(set) var plannedStop: Date?
    var error: SessionError?
    /// Set when a night finishes; the root view presents its Morning Report.
    var finishedNightID: UUID?
    /// True for the screenshot/demo bedside screen with no real audio.
    private(set) var isDemoSession = false

    var isActive: Bool { phase != .idle }

    @ObservationIgnored private var capture: AudioCaptureService?
    @ObservationIgnored private var recorder: NightRecorder?
    @ObservationIgnored private var context: ModelContext?
    @ObservationIgnored private var settings: AppSettings?
    @ObservationIgnored private var timers: [Task<Void, Never>] = []
    @ObservationIgnored private var observers: [any NSObjectProtocol] = []
    @ObservationIgnored private var resumeAttempts = 0

    static let wakeNotificationID = "nocturne.wake"

    // MARK: Start

    struct StartOptions {
        var delayMinutes: Int
        var stopAt: Date?
        var notifyAtStop: Bool
    }

    func start(options: StartOptions, settings: AppSettings, context: ModelContext) async {
        guard phase == .idle else { return }
        error = nil

        guard await Self.requestMicrophone() else {
            error = .microphoneDenied
            return
        }
        guard ClipStore.hasEnoughSpace else {
            error = .lowStorage
            return
        }

        let night = Night(start: .now)
        context.insert(night)
        try? context.save()

        let recorder = NightRecorder(configuration: .init(nightID: night.id, tuning: settings.tuning))
        // The recorder is released in tearDown(), which breaks this reference cycle.
        recorder.onEvent = { event in
            Task { @MainActor in self.record(event) }
        }
        recorder.onStatus = { status in
            Task { @MainActor in self.update(status) }
        }
        recorder.onClassifierFailure = { failure in
            let message = failure.localizedDescription
            Task { @MainActor in self.error = .classifierUnavailable(message) }
        }

        let capture = AudioCaptureService()
        do {
            try AudioCaptureService.activateRecordingSession()
            try capture.start { chunk in recorder.process(chunk) }
        } catch {
            context.delete(night)
            try? context.save()
            AudioCaptureService.deactivateSession()
            self.error = .audioUnavailable(error.localizedDescription)
            return
        }

        self.capture = capture
        self.recorder = recorder
        self.context = context
        self.settings = settings
        activeNightID = night.id
        nightStart = night.start
        eventCount = 0
        fartCount = 0
        lastEventCategory = nil
        resumeAttempts = 0
        isDemoSession = false
        observeAudioSession()

        if options.delayMinutes > 0 {
            let armAt = Date.now.addingTimeInterval(TimeInterval(options.delayMinutes * 60))
            phase = .waiting(until: armAt)
            schedule(at: armAt) { $0.arm() }
        } else {
            arm()
        }

        if let stopAt = options.stopAt {
            plannedStop = stopAt
            schedule(at: stopAt) { $0.stop(reason: .wakeTime) }
            if options.notifyAtStop { await Self.scheduleWakeNotification(at: stopAt) }
        } else {
            plannedStop = nil
        }

        // Check free space every minute; stop gracefully when it runs low.
        timers.append(Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                guard let self, !Task.isCancelled else { return }
                if !ClipStore.hasEnoughSpace {
                    self.error = .lowStorage
                    self.stop(reason: .lowStorage)
                    return
                }
            }
        })
    }

    private func arm() {
        guard recorder != nil else { return }
        recorder?.setArmed(true)
        phase = .calibrating(progress: 0)
    }

    // MARK: Stop

    func stop(reason: NightEndReason = .userStopped) {
        if isDemoSession {
            finishDemoSession()
            return
        }
        guard phase != .idle else { return }
        let remaining = recorder?.stop() ?? []
        for event in remaining { record(event) }
        capture?.stop()
        AudioCaptureService.deactivateSession()

        let nightID = activeNightID
        if let night = fetchActiveNight() {
            night.end = .now
            night.endReason = reason
            night.noiseFloorDB = status?.noiseFloorDB
            try? context?.save()
        }

        if reason != .wakeTime {
            UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [Self.wakeNotificationID])
        }
        tearDown()
        finishedNightID = nightID
    }

    private func tearDown() {
        timers.forEach { $0.cancel() }
        timers.removeAll()
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers.removeAll()
        capture = nil
        recorder = nil
        phase = .idle
        activeNightID = nil
        nightStart = nil
        plannedStop = nil
        status = nil
    }

    // MARK: Events

    private func record(_ captured: CapturedEvent) {
        // Look the night up by ID: an event can arrive just after the session was torn down.
        guard let context, let night = fetchNight(captured.nightID) else { return }
        let event = SoundEvent(
            id: captured.id,
            category: captured.category,
            confidence: captured.confidence,
            start: captured.startDate,
            duration: captured.duration,
            clipPath: captured.clipPath,
            peakDB: captured.peakDB,
            waveform: captured.waveform
        )
        event.night = night
        context.insert(event)
        try? context.save()
        if captured.nightID == activeNightID {
            eventCount += 1
            if captured.category == .flatulence { fartCount += 1 }
            lastEventCategory = captured.category
        }

        if captured.category == .sleepTalking, let settings, settings.transcriptionEnabled, let url = event.clipURL {
            let locale = settings.resolvedTranscriptionLocale
            let eventID = captured.id
            Task { [weak self] in
                guard let text = await TranscriptionService.transcribe(fileAt: url, localeIdentifier: locale) else { return }
                self?.applyTranscript(text, to: eventID, in: context)
            }
        }
    }

    private func applyTranscript(_ text: String, to eventID: UUID, in context: ModelContext) {
        let descriptor = FetchDescriptor<SoundEvent>(predicate: #Predicate { $0.id == eventID })
        guard let event = try? context.fetch(descriptor).first else { return }
        event.transcript = text
        try? context.save()
    }

    private func update(_ status: RecorderStatus) {
        self.status = status
        switch phase {
        case .calibrating:
            if status.noiseFloorDB != nil {
                phase = .listening
            } else {
                phase = .calibrating(progress: status.calibrationProgress)
            }
        default:
            break
        }
    }

    private func fetchActiveNight() -> Night? {
        guard let id = activeNightID else { return nil }
        return fetchNight(id)
    }

    private func fetchNight(_ id: UUID) -> Night? {
        guard let context else { return nil }
        let descriptor = FetchDescriptor<Night>(predicate: #Predicate { $0.id == id })
        return try? context.fetch(descriptor).first
    }

    // MARK: Interruptions and route changes

    private func observeAudioSession() {
        let center = NotificationCenter.default
        let session = AVAudioSession.sharedInstance()

        observers.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: session, queue: .main) { [weak self] note in
            let rawType = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            MainActor.assumeIsolated { self?.handleInterruption(rawType: rawType) }
        })
        observers.append(center.addObserver(forName: AVAudioSession.routeChangeNotification, object: session, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.restartCapture() }
        })
        observers.append(center.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: session, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.rebuildCapture() }
        })
        if let engine = capture?.observedEngine {
            observers.append(center.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.restartCapture() }
            })
        }
    }

    private func handleInterruption(rawType: UInt?) {
        guard let rawType, let type = AVAudioSession.InterruptionType(rawValue: rawType), isActive else { return }
        switch type {
        case .began:
            phase = .interrupted
            recorder?.flushOpenEvent()
        case .ended:
            resumeAfterInterruption()
        @unknown default:
            break
        }
    }

    /// Resumes even when the system does not set `shouldResume` — a sleeping user cannot tap a button.
    private func resumeAfterInterruption() {
        guard isActive else { return }
        do {
            try AudioCaptureService.activateRecordingSession()
            try capture?.restart()
            resumeAttempts = 0
            phase = status?.noiseFloorDB != nil ? .listening : .calibrating(progress: status?.calibrationProgress ?? 0)
            if error == .interruptionNotResumed { error = nil }
        } catch {
            resumeAttempts += 1
            guard resumeAttempts <= 10 else {
                self.error = .interruptionNotResumed
                return
            }
            timers.append(Task { [weak self] in
                try? await Task.sleep(for: .seconds(5))
                guard !Task.isCancelled else { return }
                self?.resumeAfterInterruption()
            })
        }
    }

    private func restartCapture() {
        guard isActive, phase != .interrupted, let capture else { return }
        do {
            try capture.restart()
        } catch {
            resumeAfterInterruption()
        }
    }

    private func rebuildCapture() {
        guard isActive, let capture else { return }
        do {
            try AudioCaptureService.activateRecordingSession()
            try capture.rebuild()
            // The new engine posts its own configuration notifications.
            observers.forEach { NotificationCenter.default.removeObserver($0) }
            observers.removeAll()
            observeAudioSession()
        } catch {
            resumeAfterInterruption()
        }
    }

    // MARK: Timers and notifications

    private func schedule(at date: Date, _ action: @escaping @MainActor @Sendable (NightSessionController) -> Void) {
        timers.append(Task { [weak self] in
            let delay = max(date.timeIntervalSinceNow, 0)
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, let self else { return }
            action(self)
        })
    }

    private static func requestMicrophone() async -> Bool {
        switch AVAudioApplication.shared.recordPermission {
        case .granted: return true
        case .denied: return false
        default: return await AVAudioApplication.requestRecordPermission()
        }
    }

    static var microphoneDenied: Bool { AVAudioApplication.shared.recordPermission == .denied }

    private static func scheduleWakeNotification(at date: Date) async {
        let center = UNUserNotificationCenter.current()
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        guard granted else { return }
        let content = UNMutableNotificationContent()
        content.title = L("Good morning")
        content.body = L("Your night is ready to explore.")
        content.sound = .default
        content.interruptionLevel = .active
        let components = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        let request = UNNotificationRequest(identifier: wakeNotificationID, content: content, trigger: trigger)
        try? await center.add(request)
    }

    // MARK: Demo

    /// Shows the bedside screen with synthetic state, for the simulator and screenshots.
    func startDemoSession(nightID: UUID?) {
        guard phase == .idle else { return }
        isDemoSession = true
        activeNightID = nightID
        nightStart = Date.now.addingTimeInterval(-3 * 3600 - 17 * 60)
        eventCount = 14
        fartCount = 2
        lastEventCategory = .snoring
        status = RecorderStatus(levelDB: -52, noiseFloorDB: -58, calibrationProgress: 1, isArmed: true)
        phase = .listening
    }

    private func finishDemoSession() {
        let nightID = activeNightID
        isDemoSession = false
        phase = .idle
        activeNightID = nil
        nightStart = nil
        status = nil
        finishedNightID = nightID
    }
}
