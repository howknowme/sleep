import AVFoundation
import Foundation
import SoundAnalysis

/// One classifier window: label confidences and where the window ends (seconds since analysis start).
struct ClassificationWindow: Sendable {
    let labels: [LabelScore]
    let windowStart: TimeInterval
    let windowEnd: TimeInterval
}

struct LabelScore: Sendable, Equatable {
    let label: String
    let confidence: Double
}

enum ClassifierError: LocalizedError {
    case unavailable(String)
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .unavailable(let detail): L("Sound classification is unavailable. \(detail)")
        case .failed(let detail): L("Sound classification stopped. \(detail)")
        }
    }
}

/// Wraps `SNAudioStreamAnalyzer` with the built-in `.version1` classifier.
/// Call `analyze` from a single serial queue.
final class SoundClassifierService: @unchecked Sendable {
    private let analyzer: SNAudioStreamAnalyzer
    private let format: AVAudioFormat
    private let observer: Observer
    private var framePosition: AVAudioFramePosition = 0
    let windowDuration: TimeInterval

    init(sampleRate: Double,
         onWindow: @escaping @Sendable (ClassificationWindow) -> Void,
         onFailure: @escaping @Sendable (ClassifierError) -> Void) throws {
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1) else {
            throw ClassifierError.unavailable(L("Unsupported audio format."))
        }
        self.format = format
        let request: SNClassifySoundRequest
        do {
            request = try SNClassifySoundRequest(classifierIdentifier: .version1)
        } catch {
            throw ClassifierError.unavailable(error.localizedDescription)
        }
        request.overlapFactor = 0.5
        windowDuration = request.windowDuration.seconds.isFinite ? request.windowDuration.seconds : 1

        analyzer = SNAudioStreamAnalyzer(format: format)
        observer = Observer(onWindow: onWindow, onFailure: onFailure)
        do {
            try analyzer.add(request, withObserver: observer)
        } catch {
            throw ClassifierError.unavailable(error.localizedDescription)
        }
    }

    func analyze(_ samples: [Float]) {
        guard !samples.isEmpty,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
              let channel = buffer.floatChannelData?[0] else { return }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { pointer in
            if let base = pointer.baseAddress { channel.update(from: base, count: samples.count) }
        }
        analyzer.analyze(buffer, atAudioFramePosition: framePosition)
        framePosition += AVAudioFramePosition(samples.count)
    }

    func finish() {
        analyzer.completeAnalysis()
    }

    private final class Observer: NSObject, SNResultsObserving, @unchecked Sendable {
        let onWindow: @Sendable (ClassificationWindow) -> Void
        let onFailure: @Sendable (ClassifierError) -> Void

        init(onWindow: @escaping @Sendable (ClassificationWindow) -> Void,
             onFailure: @escaping @Sendable (ClassifierError) -> Void) {
            self.onWindow = onWindow
            self.onFailure = onFailure
        }

        func request(_ request: SNRequest, didProduce result: SNResult) {
            guard let result = result as? SNClassificationResult else { return }
            let labels = result.classifications.prefix(8).map {
                LabelScore(label: $0.identifier, confidence: $0.confidence)
            }
            let start = result.timeRange.start.seconds
            let end = start + result.timeRange.duration.seconds
            onWindow(ClassificationWindow(labels: Array(labels), windowStart: start, windowEnd: end))
        }

        func request(_ request: SNRequest, didFailWithError error: any Error) {
            onFailure(.failed(error.localizedDescription))
        }

        func requestDidComplete(_ request: SNRequest) {}
    }
}
