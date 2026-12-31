import AVFoundation
import Observation
import TaggerCore

/// Plays one track at a time. Views read `time(of:)` inside a `TimelineView` while `isPlaying` is true.
@Observable @MainActor
final class PlayerModel {
    private(set) var current: URL?
    private(set) var isPlaying = false
    /// The track that could not be played, for a hint in its player card.
    private(set) var failed: URL?
    /// Where a seek moved the paused track; also makes views redraw after a seek.
    private var pausedAt: TimeInterval = 0

    @ObservationIgnored private var player: AVAudioPlayer?
    @ObservationIgnored private var end: EndObserver?
    @ObservationIgnored private var waveforms: [URL: Waveform] = [:]

    func isPlaying(_ url: URL) -> Bool { isPlaying && current == url }

    func time(of url: URL) -> TimeInterval {
        guard current == url, let player else { return 0 }
        return isPlaying ? player.currentTime : pausedAt
    }

    /// Plays the track, or pauses it if it is the one playing.
    func toggle(_ url: URL) {
        if isPlaying(url) { pause() } else { play(url) }
    }

    /// Plays from `time`, or from where the track was paused (the start for another track).
    func play(_ url: URL, from time: TimeInterval? = nil) {
        guard load(url), let player else { return }
        if let time { player.currentTime = min(max(0, time), max(0, player.duration - 0.05)) }
        isPlaying = player.play()
        if !isPlaying { fail(url) }
    }

    /// Moves the playhead without changing whether the track plays.
    func seek(_ url: URL, to time: TimeInterval) {
        guard load(url), let player else { return }
        player.currentTime = min(max(0, time), max(0, player.duration - 0.05))
        pausedAt = player.currentTime
    }

    func pause() {
        player?.pause()
        pausedAt = player?.currentTime ?? 0
        isPlaying = false
    }

    func stop() {
        player?.stop()
        player = nil
        current = nil
        isPlaying = false
        pausedAt = 0
    }

    /// The track's waveform, computed once per track and app start; `nil` if the audio can't be decoded.
    func waveform(for url: URL) async -> Waveform? {
        if let known = waveforms[url] { return known }
        let task = Task.detached(priority: .userInitiated) { try? Waveform.read(url, buckets: 140) }
        let result = await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
        if let result { waveforms[url] = result }
        return result
    }

    private func load(_ url: URL) -> Bool {
        if current == url, player != nil { return true }
        stop()
        failed = nil
        guard let player = try? AVAudioPlayer(contentsOf: url) else {
            fail(url)
            return false
        }
        let end = EndObserver { [weak self, weak player] in
            // The message arrives a moment later; ignore it if another track was started since.
            guard let self, let player, self.player === player else { return }
            finished()
        }
        player.delegate = end
        player.prepareToPlay()
        self.player = player
        self.end = end
        current = url
        return true
    }

    private func finished() {
        isPlaying = false
        player?.currentTime = 0
        pausedAt = 0
    }

    private func fail(_ url: URL) {
        stop()
        failed = url
    }
}

private final class EndObserver: NSObject, AVAudioPlayerDelegate {
    private let onEnd: @MainActor () -> Void

    init(onEnd: @escaping @MainActor () -> Void) { self.onEnd = onEnd }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let onEnd = onEnd
        Task { @MainActor in onEnd() }
    }
}
