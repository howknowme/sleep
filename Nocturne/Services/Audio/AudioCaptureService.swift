import AVFoundation
import Foundation

/// A chunk of mono microphone samples.
struct AudioChunk: Sendable {
    let samples: [Float]
    let sampleRate: Double
}

enum CaptureError: LocalizedError {
    case noInputAvailable
    case sessionConfiguration(String)
    case engineStart(String)

    var errorDescription: String? {
        switch self {
        case .noInputAvailable: L("No microphone input is available.")
        case .sessionConfiguration(let detail): L("The audio session could not be configured. \(detail)")
        case .engineStart(let detail): L("Recording could not start. \(detail)")
        }
    }
}

/// Owns the AVAudioEngine and delivers microphone samples. Start/stop on the main thread;
/// the handler is called on an internal audio thread.
final class AudioCaptureService: @unchecked Sendable {
    private var engine = AVAudioEngine()
    private var handler: (@Sendable (AudioChunk) -> Void)?

    var isRunning: Bool { engine.isRunning }

    /// Configures the shared audio session for overnight background recording.
    static func activateRecordingSession() throws {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playAndRecord, mode: .measurement, options: [.mixWithOthers, .defaultToSpeaker])
            try session.setActive(true)
        } catch {
            throw CaptureError.sessionConfiguration(error.localizedDescription)
        }
    }

    static func deactivateSession() {
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    func start(handler: @escaping @Sendable (AudioChunk) -> Void) throws {
        self.handler = handler
        try installTapAndStart()
    }

    /// Restarts after an interruption, route change or engine configuration change.
    func restart() throws {
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        try installTapAndStart()
    }

    /// Rebuilds the engine, e.g. after the media services were reset.
    func rebuild() throws {
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        engine = AVAudioEngine()
        try installTapAndStart()
    }

    func stop() {
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        handler = nil
    }

    /// The engine whose configuration-change notifications should be observed.
    var observedEngine: AVAudioEngine { engine }

    private func installTapAndStart() throws {
        guard let handler else { return }
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw CaptureError.noInputAvailable }
        let sampleRate = format.sampleRate

        input.installTap(onBus: 0, bufferSize: 4096, format: format) { buffer, _ in
            guard let channels = buffer.floatChannelData else { return }
            let count = Int(buffer.frameLength)
            guard count > 0 else { return }
            let samples = Array(UnsafeBufferPointer(start: channels[0], count: count))
            handler(AudioChunk(samples: samples, sampleRate: sampleRate))
        }
        engine.prepare()
        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            throw CaptureError.engineStart(error.localizedDescription)
        }
    }
}
