import Foundation

/// An event that has been fully captured and written to disk.
struct CapturedEvent: Sendable {
    let id: UUID
    let nightID: UUID
    let category: SoundCategory
    let confidence: Double
    let startDate: Date
    let duration: TimeInterval
    let clipPath: String?
    let waveform: [Float]
    let peakDB: Double
}

/// Live state reported to the UI about once per second.
struct RecorderStatus: Sendable, Equatable {
    var levelDB: Double
    var noiseFloorDB: Double?
    var calibrationProgress: Double
    var isArmed: Bool
}

/// Glues capture → resampling → classification → segmentation → clip writing.
///
/// Everything runs on one private serial queue. Public methods are safe to call from any thread.
final class NightRecorder: @unchecked Sendable {
    struct Configuration: Sendable {
        var nightID: UUID
        var tuning: DetectionTuning
        var segmenter = SegmenterConfig()
        var calibrationDuration: TimeInterval = 60
        var clipSampleRate: Double = ClipStore.sampleRate
    }

    var onEvent: (@Sendable (CapturedEvent) -> Void)?
    var onStatus: (@Sendable (RecorderStatus) -> Void)?
    var onClassifierFailure: (@Sendable (ClassifierError) -> Void)?

    private let queue = DispatchQueue(label: "app.nocturne.recorder", qos: .userInitiated)
    private var config: Configuration
    private var segmenter: EventSegmenter
    private var calibrator: NoiseFloorCalibrator
    private var ring: SampleRingBuffer
    private var resampler: MonoResampler?
    private var classifier: SoundClassifierService?
    /// Session time at which the current classifier instance started.
    private var classifierTimeBase: TimeInterval = 0
    private var elapsed: TimeInterval = 0
    private var armed = false
    private var writer: (event: UUID, writer: ClipWriter, path: String)?
    private var lastStatusTime: TimeInterval = -10
    private var lastLevelDB: Double = -120
    private var classifierFailed = false

    init(configuration: Configuration) {
        self.config = configuration
        // Classifier results describe a window that ended slightly in the past, so the
        // pre-roll is widened by about one window to keep ~5 s of real lead-up.
        var segmenterConfig = configuration.segmenter
        segmenterConfig.preRoll += 1
        self.segmenter = EventSegmenter(config: segmenterConfig)
        self.calibrator = NoiseFloorCalibrator(duration: configuration.calibrationDuration)
        self.ring = SampleRingBuffer(capacity: Int(configuration.clipSampleRate * 12))
    }

    // MARK: Control

    /// While not armed (smart-start delay), audio flows but nothing is analysed or saved.
    func setArmed(_ value: Bool) {
        queue.async { self.armed = value }
    }

    func updateTuning(_ tuning: DetectionTuning) {
        queue.async { self.config.tuning = tuning }
    }

    var noiseFloorDB: Double? { queue.sync { calibrator.floorDB } }

    /// Called from the capture thread.
    func process(_ chunk: AudioChunk) {
        queue.async { self.handle(chunk) }
    }

    /// Ends any open event (e.g. on interruption). Recording can continue afterwards.
    func flushOpenEvent() {
        queue.async {
            self.deliver(self.apply(self.segmenter.flush(at: self.elapsed)))
        }
    }

    /// Stops and returns events finalised during shutdown.
    func stop() -> [CapturedEvent] {
        queue.sync {
            let finished = apply(segmenter.flush(at: elapsed))
            classifier?.finish()
            classifier = nil
            armed = false
            return finished
        }
    }

    // MARK: Pipeline (queue only)

    private func handle(_ chunk: AudioChunk) {
        if resampler?.inputRate != chunk.sampleRate {
            resampler = MonoResampler(inputRate: chunk.sampleRate, outputRate: config.clipSampleRate)
        }
        guard var resampler else { return }
        let samples = resampler.process(chunk.samples)
        self.resampler = resampler
        guard !samples.isEmpty else { return }

        elapsed += Double(samples.count) / config.clipSampleRate
        ring.append(samples)

        if let active = writer {
            do { try active.writer.append(samples) } catch { abandonWriter() }
        }

        let level = AudioMath.rmsDB(samples)
        lastLevelDB = level
        reportStatusIfNeeded()

        guard armed else { return }

        calibrator.add(levelDB: level, at: elapsed)
        classify(samples)

        var detections: [Detection] = []
        if config.tuning.isEnabled(.loudNoise), let floor = calibrator.provisionalFloorDB {
            let margin = config.tuning.loudnessMarginDB(noiseFloorDB: calibrator.floorDB)
            let excess = level - floor - margin
            if excess > 0 {
                detections.append(Detection(time: elapsed, category: .loudNoise, confidence: min(0.6 + excess / 25, 1)))
            }
        }
        deliver(apply(segmenter.advance(to: elapsed)))
        if !detections.isEmpty { deliver(apply(segmenter.ingest(detections))) }
    }

    private func classify(_ samples: [Float]) {
        guard !classifierFailed else { return }
        if classifier == nil {
            do {
                classifierTimeBase = elapsed - Double(samples.count) / config.clipSampleRate
                classifier = try SoundClassifierService(
                    sampleRate: config.clipSampleRate,
                    onWindow: { [weak self] window in
                        guard let self else { return }
                        self.queue.async { self.handleWindow(window) }
                    },
                    onFailure: { [weak self] error in
                        guard let self else { return }
                        self.queue.async { self.failClassifier(error) }
                    }
                )
            } catch let error as ClassifierError {
                failClassifier(error)
                return
            } catch {
                failClassifier(.unavailable(error.localizedDescription))
                return
            }
        }
        classifier?.analyze(samples)
    }

    private func failClassifier(_ error: ClassifierError) {
        guard !classifierFailed else { return }
        classifierFailed = true
        classifier = nil
        onClassifierFailure?(error)
    }

    private func handleWindow(_ window: ClassificationWindow) {
        guard armed else { return }
        let floor = calibrator.provisionalFloorDB
        let scores = CategoryMapping.categoryScores(from: window.labels.map { (label: $0.label, confidence: $0.confidence) })
        let time = classifierTimeBase + window.windowEnd
        let detections = scores.compactMap { category, confidence -> Detection? in
            guard config.tuning.isEnabled(category),
                  category != .loudNoise || lastLevelDB > (floor ?? -60) + 10,
                  confidence >= config.tuning.threshold(for: category, noiseFloorDB: floor)
            else { return nil }
            return Detection(time: time, category: category, confidence: confidence)
        }
        guard !detections.isEmpty else { return }
        deliver(apply(segmenter.ingest(detections)))
    }

    /// Applies segmenter output to the clip writer and returns events that finished.
    private func apply(_ outputs: [SegmenterOutput]) -> [CapturedEvent] {
        var finished: [CapturedEvent] = []
        for output in outputs {
            switch output {
            case .started(let event):
                startWriter(for: event)
            case .finished(let event):
                if let captured = finishWriter(for: event) { finished.append(captured) }
            }
        }
        return finished
    }

    private func deliver(_ events: [CapturedEvent]) {
        guard let onEvent else { return }
        for event in events { onEvent(event) }
    }

    private func startWriter(for event: SegmentedEvent) {
        abandonWriter()
        let path = ClipStore.relativePath(night: config.nightID, event: event.id)
        do {
            try ClipStore.prepareDirectory(for: config.nightID)
            let clip = try ClipWriter(url: ClipStore.url(forRelativePath: path), sampleRate: config.clipSampleRate)
            let preRollFrames = Int((elapsed - event.start) * config.clipSampleRate)
            try clip.append(ring.last(preRollFrames))
            writer = (event.id, clip, path)
        } catch {
            writer = nil
        }
    }

    private func finishWriter(for event: SegmentedEvent) -> CapturedEvent? {
        let startDate = Date().addingTimeInterval(-(elapsed - event.start))
        var summary: ClipSummary?
        var path: String?
        if let active = writer, active.event == event.id {
            summary = active.writer.finish()
            path = active.path
            writer = nil
        }
        let duration = summary?.duration ?? event.duration
        guard duration >= 0.5 else {
            ClipStore.deleteClip(relativePath: path)
            return nil
        }
        return CapturedEvent(
            id: event.id,
            nightID: config.nightID,
            category: event.category,
            confidence: event.confidence,
            startDate: startDate,
            duration: duration,
            clipPath: path,
            waveform: summary?.waveform ?? [],
            peakDB: summary?.peakDB ?? lastLevelDB
        )
    }

    private func abandonWriter() {
        guard let active = writer else { return }
        _ = active.writer.finish()
        ClipStore.deleteClip(relativePath: active.path)
        writer = nil
    }

    private func reportStatusIfNeeded() {
        guard elapsed - lastStatusTime >= 1 else { return }
        lastStatusTime = elapsed
        let status = RecorderStatus(
            levelDB: lastLevelDB,
            noiseFloorDB: calibrator.floorDB,
            calibrationProgress: armed ? calibrator.progress(at: elapsed) : 0,
            isArmed: armed
        )
        onStatus?(status)
    }
}
