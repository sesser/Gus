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

/// The asset the video loupe plays (video-editing-export design §3): the
/// whole clip, or a composition of the source's tracks over the trimmed
/// range, so the player's timeline, times and duration are the export's.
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
    }

    /// `asset` over `trim` (nil: the whole clip). Video tracks keep their
    /// preferred transform; only enabled audio tracks are kept (as the loupe
    /// has played a trim since issue #368).
    public static func range(of asset: AVURLAsset, trim: VideoTrim?) async throws -> Range {
        let duration = try await asset.load(.duration)
        guard let trim else { return Range(asset: asset, start: .zero, duration: duration) }
        let range = trim.range(in: duration)
        var sources: [(AVAssetTrack, CGAffineTransform)] = []
        for track in try await asset.loadTracks(withMediaType: .video) {
            sources.append((track, try await track.load(.preferredTransform)))
        }
        for track in try await asset.loadTracks(withMediaType: .audio) where try await track.load(.isEnabled) {
            sources.append((track, .identity))
        }
        let composition = AVMutableComposition()
        for (track, transform) in sources {
            guard let part = composition.addMutableTrack(withMediaType: track.mediaType,
                                                         preferredTrackID: kCMPersistentTrackID_Invalid) else { continue }
            try part.insertTimeRange(range, of: track, at: .zero)
            part.preferredTransform = transform
        }
        return Range(asset: composition, start: range.start, duration: range.duration)
    }
}
