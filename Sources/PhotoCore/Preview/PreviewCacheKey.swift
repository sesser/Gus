import Foundation

/// Cached rendition sizes. Raw values are persisted in cache paths.
public enum PreviewTier: String, Sendable, Hashable, CaseIterable {
    /// Grid cells.
    case thumbnail = "thumb"
    /// Loupe at fit size.
    case preview = "preview"

    /// Long edge of the cached image in pixels.
    public var longEdge: Int {
        switch self {
        case .thumbnail: 512
        case .preview: 2560
        }
    }

    /// Thumbnails may use the RAW decoder's fast draft mode.
    var allowsDraftDecode: Bool { self == .thumbnail }
}

/// Identifies one cached rendition: which master, rendered with which edit stack,
/// at which tier, by which version of the pipeline.
///
/// Files live at `v<pipeline>/<tier>/<hash[0..<2]>/<contentHash>-<editHash[0..<16]>.jpg`,
/// so all renditions of a master sit next to each other, and bumping
/// `currentPipelineVersion` orphans every old file in one folder that can be deleted.
public struct PreviewCacheKey: Hashable, Sendable, CustomStringConvertible {
    /// Bump when rendering changes in a way that should invalidate cached previews,
    /// or when cached previews may be wrong (7: previews cached under an edit's
    /// hash before its catalog write landed, stale-preview-after-save; 8:
    /// previews of camera raws cached with their edges smeared, raw-edge-smear;
    /// nothing else looks different; 9: previews of raws LibRaw decodes,
    /// cached before their color step and baseline look,
    /// white-balance-across-decoders; no other file renders differently, but
    /// a key cannot say which decoder a file gets: that takes reading the
    /// file, which may be offline, and keys are made where nothing is read.
    /// So the version was bumped, and version 8's previews from before LibRaw
    /// decoded anything were carried over at launch; 10: a mask's Sharpness
    /// no longer sharpens while the Sharpening group is off,
    /// local-sharpen-group-off, issue #71; a plain bump, every preview is
    /// made again, and the carry-over from version 8 went with it; 11: the
    /// dehaze and local tone estimates are measured on the image with its
    /// edge pixels repeated, so the frame's edge no longer darkens with
    /// Shadows or Highlights or jumps with Dehaze, dehaze-above-white, issue
    /// #73; a plain bump, every preview is made again; 12: raws LibRaw
    /// decodes are demosaiced by our own GPU kernels and get the baseline
    /// color noise reduction, gpu-demosaic, issue #196; a plain bump, every
    /// preview is made again, those of photos that render as before too,
    /// since a key cannot say which decoder a file gets; 13: a stored Look
    /// (Neutral, Flat) no longer renders, remove-profile-group, issue #219;
    /// such a stack is kept, so its render hash is unchanged and its cached
    /// previews would show the old look; a plain bump, every preview is made
    /// again; 14: Exposure below 0 on a raw the system decoder reads is the
    /// decoder's, before its tone curve, and no longer turns on its extended
    /// range, raw-negative-exposure-brightens-highlights, issue #346; a plain
    /// bump, every preview is made again; 15: an HDR video's poster frame is
    /// converted to SDR as its export is, hdr-video-first-frame, issue #373;
    /// posters cached before were AVAssetImageGenerator's own conversion
    /// (mean 9 to 12 levels off on iPhone clips); a key cannot say which
    /// videos are HDR, which takes reading the file, so a plain bump, every
    /// preview is made again).
    public static let currentPipelineVersion = 15

    public let contentHash: String
    public let editStackHash: String
    public let tier: PreviewTier
    public let pipelineVersion: Int

    /// Returns nil unless both hashes are lowercase hex, which also keeps the
    /// derived path inside the cache directory.
    public init?(contentHash: String, editStackHash: String, tier: PreviewTier,
                 pipelineVersion: Int = PreviewCacheKey.currentPipelineVersion) {
        guard Self.isHex(contentHash), contentHash.count >= 16,
              Self.isHex(editStackHash), editStackHash.count >= 16,
              pipelineVersion > 0
        else { return nil }
        self.contentHash = contentHash
        self.editStackHash = editStackHash
        self.tier = tier
        self.pipelineVersion = pipelineVersion
    }

    public init?(item: CatalogItem, tier: PreviewTier) {
        self.init(contentHash: item.contentHash, editStackHash: item.editStackHash, tier: tier)
    }

    /// Path relative to the cache root.
    public var relativePath: String {
        "v\(pipelineVersion)/\(tier.rawValue)/\(contentHash.prefix(2))/\(contentHash)-\(editStackHash.prefix(16)).jpg"
    }

    /// Stable string for in-memory maps.
    public var description: String { relativePath }

    static func isHex(_ string: String) -> Bool {
        !string.isEmpty && string.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }
}
