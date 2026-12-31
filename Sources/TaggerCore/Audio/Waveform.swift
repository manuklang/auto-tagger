import AVFoundation

/// Peak levels of a track, evenly spaced over its length, for drawing a waveform.
public struct Waveform: Sendable, Equatable {
    /// 0...1, scaled so the loudest bucket is 1 (all 0 for silence).
    public let peaks: [Float]
    public let duration: TimeInterval

    public init(peaks: [Float], duration: TimeInterval) {
        self.peaks = peaks
        self.duration = duration
    }

    /// Decodes the whole file in chunks; call it off the main actor. Stops with `CancellationError` when the
    /// surrounding task is cancelled.
    public static func read(_ url: URL, buckets: Int) throws -> Waveform {
        let file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        let total = file.length
        guard buckets > 0, total > 0, format.sampleRate > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 65_536)
        else { return Waveform(peaks: [], duration: 0) }

        var peaks = [Float](repeating: 0, count: buckets)
        var frame: AVAudioFramePosition = 0
        while frame < total {
            try Task.checkCancellation()
            try file.read(into: buffer)
            let count = Int(buffer.frameLength)
            guard count > 0, let channels = buffer.floatChannelData else { break }
            for channel in 0..<Int(format.channelCount) {
                let samples = channels[channel]
                // Every 4th sample is plenty for a peak display.
                for i in stride(from: 0, to: count, by: 4) {
                    let bucket = min(buckets - 1, Int((frame + Int64(i)) * Int64(buckets) / total))
                    let level = abs(samples[i])
                    if level > peaks[bucket] { peaks[bucket] = level }
                }
            }
            frame += Int64(count)
        }
        if let loudest = peaks.max(), loudest > 0 { peaks = peaks.map { $0 / loudest } }
        return Waveform(peaks: peaks, duration: Double(total) / format.sampleRate)
    }
}
