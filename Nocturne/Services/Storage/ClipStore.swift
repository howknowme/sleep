import AVFoundation
import Foundation

/// File locations and housekeeping for saved clips.
/// Clips live in Application Support, are excluded from iCloud backup and never leave the device.
enum ClipStore {
    static let sampleRate: Double = 22_050
    static let bitRate = 32_000
    /// Free space below which recording stops gracefully.
    static let minimumFreeBytes: Int64 = 500 * 1024 * 1024

    static var rootURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Clips", isDirectory: true)
    }

    static func url(forRelativePath path: String) -> URL {
        rootURL.appendingPathComponent(path, isDirectory: false)
    }

    static func relativePath(night: UUID, event: UUID) -> String {
        "\(night.uuidString)/\(event.uuidString).m4a"
    }

    /// Creates (if needed) the folder for a night's clips.
    /// Uses `completeUntilFirstUserAuthentication` so clips can be written while the phone is locked.
    @discardableResult
    static func prepareDirectory(for night: UUID) throws -> URL {
        let fm = FileManager.default
        var root = rootURL
        if !fm.fileExists(atPath: root.path) {
            try fm.createDirectory(at: root, withIntermediateDirectories: true,
                                   attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try root.setResourceValues(values)
        }
        let dir = root.appendingPathComponent(night.uuidString, isDirectory: true)
        if !fm.fileExists(atPath: dir.path) {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true,
                                   attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
        }
        return dir
    }

    static func deleteClip(relativePath: String?) {
        guard let relativePath else { return }
        try? FileManager.default.removeItem(at: url(forRelativePath: relativePath))
    }

    static func deleteNightFolder(_ night: UUID) {
        try? FileManager.default.removeItem(at: rootURL.appendingPathComponent(night.uuidString, isDirectory: true))
    }

    static func deleteAll() {
        try? FileManager.default.removeItem(at: rootURL)
    }

    /// Total bytes used by clips.
    static func usedBytes() -> Int64 {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(at: rootURL, includingPropertiesForKeys: [.fileSizeKey]) else { return 0 }
        var total: Int64 = 0
        for case let url as URL in enumerator {
            total += Int64((try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0)
        }
        return total
    }

    static func availableBytes() -> Int64 {
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage ?? 0
    }

    static var hasEnoughSpace: Bool { availableBytes() >= minimumFreeBytes }

    /// Rough size of one night of clips at 32 kbps AAC: (typical, busy).
    static func estimatedNightBytes() -> (typical: Int64, busy: Int64) {
        let bytesPerSecond = Int64(bitRate / 8)
        // Typical: ~40 events × 15 s. Busy night: ~120 events × 45 s.
        return (bytesPerSecond * 40 * 15, bytesPerSecond * 120 * 45)
    }

    static func audioSettings() -> [String: Any] {
        [
            AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: 1,
            AVEncoderBitRateKey: bitRate,
        ]
    }
}

/// Summary of a finished clip.
struct ClipSummary: Sendable {
    let duration: TimeInterval
    let waveform: [Float]
    let peakDB: Double
}

/// Writes mono Float32 samples to an AAC (.m4a) file.
/// Not thread-safe: owned by the recorder's serial queue.
final class ClipWriter {
    private var file: AVAudioFile?
    private let format: AVAudioFormat
    private let sampleRate: Double
    private(set) var framesWritten = 0
    private var envelope: [Float] = []
    private var envelopeAccumulator: Float = 0
    private var envelopeCount = 0
    private var peak: Float = 0
    private let envelopeWindow: Int

    init(url: URL, sampleRate: Double = ClipStore.sampleRate) throws {
        let file = try AVAudioFile(forWriting: url, settings: ClipStore.audioSettings(),
                                   commonFormat: .pcmFormatFloat32, interleaved: false)
        self.file = file
        self.format = file.processingFormat
        self.sampleRate = sampleRate
        self.envelopeWindow = max(Int(sampleRate / 20), 1)  // 50 ms
    }

    var duration: TimeInterval { Double(framesWritten) / sampleRate }

    func append(_ samples: [Float]) throws {
        guard let file, !samples.isEmpty else { return }
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
              let channel = buffer.floatChannelData?[0] else { return }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { pointer in
            if let base = pointer.baseAddress {
                channel.update(from: base, count: samples.count)
            }
        }
        try file.write(from: buffer)
        framesWritten += samples.count
        for s in samples {
            let a = abs(s)
            peak = max(peak, a)
            envelopeAccumulator = max(envelopeAccumulator, a)
            envelopeCount += 1
            if envelopeCount >= envelopeWindow {
                envelope.append(envelopeAccumulator)
                envelopeAccumulator = 0
                envelopeCount = 0
            }
        }
    }

    /// Closes the file and returns its summary.
    func finish(bars: Int = 48) -> ClipSummary {
        if envelopeCount > 0 { envelope.append(envelopeAccumulator) }
        file = nil  // AVAudioFile flushes and closes on release.
        let peakDB = peak > 0 ? Double(20 * log10(peak)) : -120
        return ClipSummary(duration: duration, waveform: AudioMath.bars(from: envelope, count: bars), peakDB: peakDB)
    }
}
