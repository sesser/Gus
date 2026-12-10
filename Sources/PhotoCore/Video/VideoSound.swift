import AVFoundation

/// The sound of a video with its audio edit (video-editing-export PRD R3 to
/// R5, R13; issue #370): which tracks play and how loud. The loupe's player
/// and the export are built by the same two functions here, `insert` and
/// `mix`, so what plays is what is written (R13); only where the range sits
/// in each one's timeline differs (the loupe's starts at zero, the export
/// reads the source's own times).
///
/// - The original sound is every enabled audio track of the source over the
///   range, each at the Original level; none when the original is off.
/// - The added file's enabled audio tracks start at the in point and last
///   as long as the range or the file, whichever is shorter (R5), at the
///   added level. After a shorter file there is the original only, or, with
///   the original off, nothing: the export's sound track then ends with the
///   file, and the picture goes on silent.
public enum VideoSound {
    /// The tracks of a composition that hold the sound, by part.
    public struct Tracks: Hashable, Sendable {
        public var original: [CMPersistentTrackID] = []
        public var added: [CMPersistentTrackID] = []

        public var isEmpty: Bool { original.isEmpty && added.isEmpty }
        public var all: [CMPersistentTrackID] { original + added }
    }

    /// Why the sound could not be put together.
    public enum Failure: Error, Equatable {
        /// The added file's copy is not in the library any more.
        case missingAddedFile
    }

    /// Adds the sound of `source` over `range`, with `audio`, to
    /// `composition`, starting at `start` of its timeline. `added` is the
    /// added file's asset, nil when the video has none.
    public static func insert(from source: AVAsset, range: CMTimeRange, audio: VideoAudio, added: AVAsset?,
                              into composition: AVMutableComposition, at start: CMTime) async throws -> Tracks {
        var tracks = Tracks()
        if audio.keepsOriginal {
            for track in try await AudioFileStore.enabledAudioTracks(of: source) {
                let part = range.intersection(try await track.load(.timeRange))
                guard part.duration > .zero,
                      let copy = composition.addMutableTrack(withMediaType: .audio,
                                                             preferredTrackID: kCMPersistentTrackID_Invalid) else { continue }
                try copy.insertTimeRange(part, of: track, at: start + (part.start - range.start))
                tracks.original.append(copy.trackID)
            }
        }
        if audio.added != nil, let added {
            let length = try await added.load(.duration)
            let heard = CMTimeRange(start: .zero, duration: min(length, range.duration))
            for track in try await AudioFileStore.enabledAudioTracks(of: added) {
                let part = heard.intersection(try await track.load(.timeRange))
                guard part.duration > .zero,
                      let copy = composition.addMutableTrack(withMediaType: .audio,
                                                             preferredTrackID: kCMPersistentTrackID_Invalid) else { continue }
                try copy.insertTimeRange(part, of: track, at: start + part.start)
                tracks.added.append(copy.trackID)
            }
        }
        return tracks
    }

    /// The clip has sound of its own: an enabled audio track (design §11:
    /// "This video has no sound." otherwise).
    public static func hasSound(_ asset: AVAsset) async throws -> Bool {
        try await !AudioFileStore.enabledAudioTracks(of: asset).isEmpty
    }

    /// The levels of `audio` on `tracks`: each original track at the
    /// Original level, each added one at the added level. Linear gains: 50 %
    /// is half the amplitude.
    public static func mix(_ tracks: Tracks, audio: VideoAudio) -> AVAudioMix {
        let mix = AVMutableAudioMix()
        var parameters: [AVAudioMixInputParameters] = []
        for (ids, gain) in [(tracks.original, audio.originalGain), (tracks.added, audio.added?.gain ?? 0)] {
            for id in ids {
                let input = AVMutableAudioMixInputParameters()
                input.trackID = id
                input.setVolume(gain, at: .zero)
                parameters.append(input)
            }
        }
        mix.inputParameters = parameters
        return mix
    }

    /// The added file's asset for `audio`, from `store`: nil when there is
    /// none; `missingAddedFile` when its copy is gone (or there is no store).
    public static func addedAsset(for audio: VideoAudio, in store: AudioFileStore?) throws -> AVURLAsset? {
        guard let added = audio.added else { return nil }
        guard let url = store?.url(for: added.identifier) else { throw Failure.missingAddedFile }
        return AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
    }

    /// The sound an export writes, read at the source's own times over
    /// `range`: a composition holding only the sound, with its mix. Nil when
    /// nothing is heard (the original removed and no file, or a clip with no
    /// sound): the export then has no audio track.
    ///
    /// `@unchecked Sendable`: the composition is built whole here and never
    /// changed after; the exporter only reads it.
    public struct Export: @unchecked Sendable {
        public let asset: AVComposition
        public let tracks: [AVAssetTrack]
        public let mix: AVAudioMix
    }

    public static func export(of source: AVAsset, range: CMTimeRange, audio: VideoAudio,
                              store: AudioFileStore?) async throws -> Export? {
        let added = try addedAsset(for: audio, in: store)
        let composition = AVMutableComposition()
        let ids = try await insert(from: source, range: range, audio: audio, added: added, into: composition,
                                   at: range.start)
        guard !ids.isEmpty else { return nil }
        let tracks = ids.all.compactMap { composition.track(withTrackID: $0) }
        return Export(asset: composition, tracks: tracks, mix: mix(ids, audio: audio))
    }
}
