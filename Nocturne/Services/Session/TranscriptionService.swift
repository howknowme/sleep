import Foundation
import Speech

/// Optional on-device transcription of sleep talking.
/// Never uses the network: if on-device recognition is unavailable for the language, it quietly returns nil.
enum TranscriptionService {
    static var supportedLanguages: [(id: String, name: String)] {
        [
            ("system", L("System language")),
            ("en-US", "English"),
            ("ru-RU", "Русский"),
        ]
    }

    /// Resolves "system" to a supported locale (Russian or English, defaulting to English).
    static func resolvedLocaleIdentifier(for setting: String) -> String {
        if setting != "system" { return setting }
        let code = Locale.preferredLanguages.first.map { Locale(identifier: $0).language.languageCode?.identifier ?? "en" } ?? "en"
        return code == "ru" ? "ru-RU" : "en-US"
    }

    static var isAuthorized: Bool { SFSpeechRecognizer.authorizationStatus() == .authorized }

    static func requestAuthorization() async -> Bool {
        if isAuthorized { return true }
        return await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status == .authorized)
            }
        }
    }

    static func isOnDeviceAvailable(localeIdentifier: String) -> Bool {
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: localeIdentifier)) else { return false }
        return recognizer.supportsOnDeviceRecognition
    }

    static func transcribe(fileAt url: URL, localeIdentifier: String) async -> String? {
        guard isAuthorized,
              FileManager.default.fileExists(atPath: url.path),
              let recognizer = SFSpeechRecognizer(locale: Locale(identifier: localeIdentifier)),
              recognizer.isAvailable,
              recognizer.supportsOnDeviceRecognition
        else { return nil }

        let request = SFSpeechURLRecognitionRequest(url: url)
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = false
        request.addsPunctuation = true

        let once = ResumeOnce()
        let text: String? = await withCheckedContinuation { continuation in
            once.store(continuation)
            _ = recognizer.recognitionTask(with: request) { result, error in
                if let result, result.isFinal {
                    once.resume(result.bestTranscription.formattedString)
                } else if error != nil {
                    once.resume(nil)
                }
            }
        }
        withExtendedLifetime(recognizer) {}
        let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    /// Resumes a continuation exactly once, whichever callback arrives first.
    private final class ResumeOnce: @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: CheckedContinuation<String?, Never>?

        func store(_ continuation: CheckedContinuation<String?, Never>) {
            lock.withLock { self.continuation = continuation }
        }

        func resume(_ value: String?) {
            let pending: CheckedContinuation<String?, Never>? = lock.withLock {
                defer { continuation = nil }
                return continuation
            }
            pending?.resume(returning: value)
        }
    }
}
