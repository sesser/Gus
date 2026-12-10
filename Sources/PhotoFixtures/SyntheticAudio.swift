import AVFoundation
import Foundation

/// Short generated audio files for tests and scripted checks of a video's
/// added sound (issue #370): a sine tone, mono, in the format the file
/// extension names (`wav`, `aif`, `caf`: 16-bit PCM; `m4a`: AAC).
public enum SyntheticAudio {
    public struct Options: Sendable {
        public var seconds: Double
        public var frequency: Double
        public var sampleRate: Double
        /// Peak level, 0 … 1.
        public var amplitude: Double
        /// Seconds where the tone sounds for `SyntheticVideo.Options.burstLength`,
        /// with silence between; nil: the tone throughout.
        public var bursts: [Double]?

        public init(seconds: Double = 2, frequency: Double = 3_000, sampleRate: Double = 44_100,
                    amplitude: Double = 0.25, bursts: [Double]? = nil) {
            self.seconds = seconds
            self.frequency = frequency
            self.sampleRate = sampleRate
            self.amplitude = amplitude
            self.bursts = bursts
        }
    }

    public static func write(to url: URL, options: Options = Options()) throws {
        try? FileManager.default.removeItem(at: url)
        var settings: [String: Any] = [
            AVSampleRateKey: options.sampleRate, AVNumberOfChannelsKey: 1,
        ]
        if url.pathExtension.lowercased() == "m4a" {
            settings[AVFormatIDKey] = kAudioFormatMPEG4AAC
            settings[AVEncoderBitRateKey] = 96_000
        } else {
            settings[AVFormatIDKey] = kAudioFormatLinearPCM
            settings[AVLinearPCMBitDepthKey] = 16
            settings[AVLinearPCMIsFloatKey] = false
            settings[AVLinearPCMIsBigEndianKey] = ["aif", "aiff"].contains(url.pathExtension.lowercased())
        }
        let file = try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32,
                                   interleaved: false)
        let total = Int(options.seconds * options.sampleRate)
        let burst = Int(SyntheticVideo.Options.burstLength * options.sampleRate)
        let bursts = options.bursts?.map { start -> Range<Int> in
            let first = Int((start * options.sampleRate).rounded())
            return first..<(first + burst)
        }
        let chunk = 4_096
        var written = 0
        while written < total {
            let frames = min(chunk, total - written)
            guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(frames)),
                  let channel = buffer.floatChannelData?[0] else { throw CocoaError(.fileWriteUnknown) }
            buffer.frameLength = AVAudioFrameCount(frames)
            for index in 0..<frames {
                let frame = written + index
                let sounds = bursts?.contains { $0.contains(frame) } ?? true
                channel[index] = sounds
                    ? Float(sin(2 * .pi * options.frequency * Double(frame) / options.sampleRate) * options.amplitude) : 0
            }
            try file.write(from: buffer)
            written += frames
        }
    }
}

extension SyntheticAudio {
    /// A QuickTime reference movie at `url` (any extension, `.m4a` say)
    /// holding no samples of its own: its audio track points at `source`'s
    /// samples by path. A player that follows the reference plays `source`;
    /// one that forbids references finds no sound (security review S1,
    /// issue #370).
    public static func writeReferenceMovie(to url: URL, referencing source: URL) async throws {
        try? FileManager.default.removeItem(at: url)
        // `source` must be a QuickTime or MPEG-4 file (`m4a`, `mov`): AVMovie doesn't read WAV.
        let asset = AVMovie(url: source, options: nil)
        let duration = try await asset.load(.duration)
        let movie = try AVMutableMovie(settingsFrom: asset, options: nil)
        movie.defaultMediaDataStorage = nil
        try movie.insertTimeRange(CMTimeRange(start: .zero, duration: duration), of: asset, at: .zero,
                                  copySampleData: false)
        try movie.makeMovieHeader(fileType: .mov).write(to: url)
    }

    /// A movie at `url` whose one audio track holds `local` (a QuickTime or
    /// MPEG-4 file) in the file itself, then `source`'s samples by
    /// reference, with the local part cut out of its edit list: what plays
    /// is only `source`'s sound, though decode order starts with the file's
    /// own samples (code review C3, issue #370).
    public static func writeEditedReferenceMovie(to url: URL, local: URL, referencing source: URL) async throws {
        try? FileManager.default.removeItem(at: url)
        // AVMutableMovie opens a `.mov` copy for editing, not an `.m4a` one.
        let work = url.deletingPathExtension().appendingPathExtension("work.mov")
        try? FileManager.default.removeItem(at: work)
        try FileManager.default.copyItem(at: local, to: work)
        let precise = [AVURLAssetPreferPreciseDurationAndTimingKey: true]
        let movie = try AVMutableMovie(url: work, options: precise)
        let localDuration = try await movie.load(.duration)
        // Held while its track is inserted: a track whose asset is gone can't be.
        let sourceMovie = AVMovie(url: source, options: precise)
        guard let track = try await movie.loadTracks(withMediaType: .audio).first,
              let other = try await sourceMovie.loadTracks(withMediaType: .audio).first else {
            throw CocoaError(.fileReadCorruptFile)
        }
        try track.insertTimeRange(try await other.load(.timeRange), of: other, at: track.timeRange.end,
                                  copySampleData: false)
        track.removeTimeRange(CMTimeRange(start: .zero, duration: localDuration))
        try movie.writeHeader(to: work, fileType: .mov, options: .addMovieHeaderToDestination)
        withExtendedLifetime(sourceMovie) {}
        try FileManager.default.moveItem(at: work, to: url)
    }
}
