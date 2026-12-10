import AVFoundation

/// What the video loupe's player shows (issue #369; video-editing-export
/// design §1, §10.4, PRD R13, R15).
public enum VideoLoupePicture: Hashable, Sendable {
    /// The frames as decoded, with no composition: a clip with no look,
    /// HDR clips staying HDR as before (R13's exception, ruled 2026-12-08).
    case source
    /// The look, in SDR, as it exports (`VideoLookRenderer`).
    case look(Adjustments)
    /// Show Original on a clip with a look: the look-less export's SDR
    /// picture, so the look is the only difference (design §10.4).
    case original

    /// The picture for a video with `look` (nil: none) while Show Original
    /// is on or off. Show Original means nothing without a look.
    public static func of(look: VideoLook?, showsOriginal: Bool) -> VideoLoupePicture {
        guard let look else { return .source }
        return showsOriginal ? .original : .look(look.adjustments)
    }
}

extension VideoLookRenderer {
    /// As below, for the range the loupe plays.
    public func composition(for range: VideoLoupeAsset.Range,
                            picture: VideoLoupePicture) async throws -> AVMutableVideoComposition? {
        try await composition(for: range.asset, picture: picture)
    }

    /// The composition the loupe's player item takes for `picture` of
    /// `asset` (the source, or its trimmed range from `VideoLoupeAsset`);
    /// nil for `.source`. The same composition the export reads frames
    /// through (`composition(for:look:)`), so what plays is what exports.
    public func composition(for asset: AVAsset, picture: VideoLoupePicture) async throws -> AVMutableVideoComposition? {
        switch picture {
        case .source: nil
        case .look(let look): try await composition(for: asset, look: look)
        case .original: try await composition(for: asset, look: nil)
        }
    }
}

/// The asset the video loupe plays (video-editing-export design §3, §11):
/// the whole clip, or a composition of the source's picture over the trimmed
/// range with the sound its audio edit gives (`VideoSound`, the export's),
/// so the player's timeline, times, duration and sound are the export's.
public enum VideoLoupeAsset {
    /// What the player holds and where it starts in the source.
    ///
    /// `@unchecked Sendable`: `asset` is an `AVURLAsset` (Sendable) or an
    /// `AVMutableComposition` (not), which `range(of:trim:)` builds whole and
    /// nothing mutates after it returns; AVFoundation's loading of a finished
    /// asset is safe from any thread. The loupe keeps the range on the main
    /// actor and builds compositions for it off it (`composition(for:picture:)`).
    public struct Range: @unchecked Sendable {
        public let asset: AVAsset
        /// The in point: the player's time zero in the source.
        public let start: CMTime
        public let duration: CMTime
        /// The sound's tracks in `asset` and the edit they were built for;
        /// nil when `asset` is the clip itself (no trim, no audio edit),
        /// which plays its own sound.
        public var sound: (tracks: VideoSound.Tracks, audio: VideoAudio)? = nil

        /// The player item's mix for `audio`'s levels; nil when the sound
        /// is the clip's own. Only the levels may differ from the edit the
        /// range was built for (`playsSameTracks`).
        public func audioMix(for audio: VideoAudio) -> AVAudioMix? {
            sound.map { VideoSound.mix($0.tracks, audio: audio) }
        }
    }

    /// A range built for `trim` and `built` plays `audio` too, with a new
    /// mix at most: the same parts are heard (the original on or off, the
    /// same file) and it is the same kind of asset (the clip itself only
    /// with no trim and no audio edit). Otherwise the loupe builds a new range.
    public static func playsSameTracks(_ audio: VideoAudio, as built: VideoAudio, trim: VideoTrim?) -> Bool {
        let plain = trim == nil && audio.isDefault
        let builtPlain = trim == nil && built.isDefault
        guard !plain, !builtPlain else { return plain == builtPlain }
        return audio.keepsOriginal == built.keepsOriginal && audio.added?.identifier == built.added?.identifier
    }

    /// `asset` over `trim` (nil: the whole clip) with `audio`'s sound;
    /// `added` is the added file's asset (nil: none, or its copy is
    /// missing, so the rest plays without it). Video tracks keep their
    /// preferred transform. With no trim and no audio edit the clip itself
    /// plays.
    public static func range(of asset: AVURLAsset, trim: VideoTrim?, audio: VideoAudio = .original,
                             added: AVAsset? = nil) async throws -> Range {
        let duration = try await asset.load(.duration)
        guard trim != nil || !audio.isDefault else { return Range(asset: asset, start: .zero, duration: duration) }
        let range = trim?.range(in: duration) ?? CMTimeRange(start: .zero, duration: duration)
        let composition = AVMutableComposition()
        for track in try await asset.loadTracks(withMediaType: .video) {
            let transform = try await track.load(.preferredTransform)
            guard let part = composition.addMutableTrack(withMediaType: .video,
                                                         preferredTrackID: kCMPersistentTrackID_Invalid) else { continue }
            try part.insertTimeRange(range, of: track, at: .zero)
            part.preferredTransform = transform
        }
        let tracks = try await VideoSound.insert(from: asset, range: range, audio: audio, added: added,
                                                 into: composition, at: .zero)
        return Range(asset: composition, start: range.start, duration: range.duration, sound: (tracks, audio))
    }
}
