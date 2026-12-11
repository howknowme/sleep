import AVFoundation
import Foundation
import Observation

/// Plays one clip at a time, with variable speed.
@MainActor
@Observable
final class ClipPlayer: NSObject, AVAudioPlayerDelegate {
    static let rates: [Float] = [0.5, 1, 1.5, 2]

    private(set) var currentID: UUID?
    private(set) var isPlaying = false
    private(set) var progress: Double = 0
    var rate: Float = 1 {
        didSet { player?.rate = rate }
    }
    var lastError: String?

    /// True while `playAll` is working through its queue.
    private(set) var isPlayingAll = false

    @ObservationIgnored private var player: AVAudioPlayer?
    @ObservationIgnored private var queue: [(id: UUID, url: URL?)] = []
    @ObservationIgnored private var queueAllowsSessionChange = false
    @ObservationIgnored private var ticker: Task<Void, Never>?

    func isCurrent(_ id: UUID) -> Bool { currentID == id }

    func toggle(id: UUID, url: URL?, allowSessionChange: Bool) {
        clearQueue()
        if currentID == id, let player {
            if player.isPlaying { pause() } else { resume() }
            return
        }
        play(id: id, url: url, allowSessionChange: allowSessionChange)
    }

    /// Plays the clips one after another, skipping any that are missing.
    func playAll(_ items: [(id: UUID, url: URL?)], allowSessionChange: Bool) {
        halt()
        queue = items.filter { item in item.url.map { FileManager.default.fileExists(atPath: $0.path) } ?? false }
        queueAllowsSessionChange = allowSessionChange
        isPlayingAll = !queue.isEmpty
        playNextInQueue()
    }

    private func playNextInQueue() {
        guard !queue.isEmpty else {
            isPlayingAll = false
            return
        }
        let next = queue.removeFirst()
        play(id: next.id, url: next.url, allowSessionChange: queueAllowsSessionChange)
    }

    private func clearQueue() {
        queue.removeAll()
        isPlayingAll = false
    }

    private func play(id: UUID, url: URL?, allowSessionChange: Bool) {
        halt()
        guard let url, FileManager.default.fileExists(atPath: url.path) else {
            lastError = L("This clip is no longer on the device.")
            return
        }
        do {
            if allowSessionChange {
                // While a night is recording the session stays in .playAndRecord.
                try AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
                try AVAudioSession.sharedInstance().setActive(true)
            }
            let player = try AVAudioPlayer(contentsOf: url)
            player.enableRate = true
            player.rate = rate
            player.delegate = self
            player.prepareToPlay()
            player.play()
            self.player = player
            currentID = id
            isPlaying = true
            startTicker()
        } catch {
            lastError = L("The clip could not be played.")
        }
    }

    func pause() {
        player?.pause()
        isPlaying = false
        ticker?.cancel()
    }

    func resume() {
        player?.play()
        isPlaying = player != nil
        startTicker()
    }

    func stop() {
        clearQueue()
        halt()
    }

    private func halt() {
        ticker?.cancel()
        player?.stop()
        player = nil
        currentID = nil
        isPlaying = false
        progress = 0
    }

    func seek(to fraction: Double) {
        guard let player else { return }
        player.currentTime = player.duration * min(max(fraction, 0), 1)
        progress = fraction
    }

    private func startTicker() {
        ticker?.cancel()
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, let player = self.player else { return }
                self.progress = player.duration > 0 ? player.currentTime / player.duration : 0
                try? await Task.sleep(for: .milliseconds(50))
            }
        }
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            self.ticker?.cancel()
            self.isPlaying = false
            self.progress = 1
            if self.isPlayingAll { self.playNextInQueue() }
        }
    }
}
