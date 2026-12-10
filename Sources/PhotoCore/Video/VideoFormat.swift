import AVFoundation
import CoreMedia
import Foundation

/// What a video file is, as the Info tab's Format and HDR rows show it
/// (issue #381; docs/features/video-format-info/design.md §3, §4). Read from
/// the original file each time (never stored in the catalog, R4), so it
/// describes the file and not its edits (R13). Anything the file doesn't
/// say is nil and is left out of the line, never guessed (R12).
public struct VideoFormat: Hashable, Sendable {
    /// The picture's size as it is shown (the track's transform applied):
    /// a portrait clip is narrower than tall. Nil when the file has no video
    /// track or gives no size.
    public var width: Int?
    public var height: Int?
    /// The video track's average frame rate, frames a second (R7, R8).
    public var frameRate: Double?
    /// The file says its frames are two interlaced fields.
    public var isInterlaced: Bool
    /// The video track's four-character code ("avc1"), trailing spaces
    /// trimmed; nil when missing or not four printable ASCII characters.
    public var videoCodec: String?
    public var audio: Audio
    public var hdr: HDRKind?

    public enum Audio: Hashable, Sendable {
        /// The tracks were read and none is audio (R10).
        case none
        /// `count` audio tracks (at least one); the first one's code, as
        /// `videoCodec` (R11).
        case tracks(count: Int, firstCodec: String?)
    }

    /// R3: Dolby Vision wins over the HLG or PQ base it may carry.
    public enum HDRKind: String, Hashable, Sendable, CaseIterable {
        case hlg
        case hdr10
        case dolbyVision

        /// Not translated (design §8).
        public var name: String {
            switch self {
            case .hlg: "HLG"
            case .hdr10: "HDR10"
            case .dolbyVision: "Dolby Vision"
            }
        }
    }

    public init(width: Int? = nil, height: Int? = nil, frameRate: Double? = nil, isInterlaced: Bool = false,
                videoCodec: String? = nil, audio: Audio = .none, hdr: HDRKind? = nil) {
        self.width = width
        self.height = height
        self.frameRate = frameRate
        self.isInterlaced = isInterlaced
        self.videoCodec = videoCodec
        self.audio = audio
        self.hdr = hdr
    }
}

// MARK: Reading

extension VideoFormat {
    /// Reads `url`'s tracks with AVFoundation, off the caller's actor. Nil
    /// when the file can't be opened or its tracks can't be read (offline,
    /// missing, not a movie) or the task is cancelled; the loads stop when
    /// it is (`AVAsset.cancelLoading`).
    public static func read(_ url: URL) async -> VideoFormat? {
        let asset = AVURLAsset(url: url)
        return await withTaskCancellationHandler {
            await read(asset)
        } onCancel: {
            asset.cancelLoading()
        }
    }

    private static func read(_ asset: AVURLAsset) async -> VideoFormat? {
        guard let tracks = try? await asset.load(.tracks), !Task.isCancelled else { return nil }
        var format = VideoFormat()
        // The first video track, as `VideoMetadataReader` takes for the catalog's size.
        if let video = tracks.first(where: { $0.mediaType == .video }) {
            if let (size, transform) = try? await video.load(.naturalSize, .preferredTransform) {
                let shown = size.applying(transform)
                let width = Int(abs(shown.width).rounded()), height = Int(abs(shown.height).rounded())
                if width > 0, height > 0 {
                    format.width = width
                    format.height = height
                }
            }
            // AVFoundation's nominal rate is the track's average: its frames
            // over its duration, so a variable-rate clip gets its mean.
            if let rate = try? await video.load(.nominalFrameRate), rate.isFinite, rate > 0 {
                format.frameRate = Double(rate)
            }
            if let description = (try? await video.load(.formatDescriptions))?.first {
                format.videoCodec = codec(of: description)
                format.hdr = hdrKind(of: description)
                format.isInterlaced = isInterlaced(description)
            }
        }
        let audio = tracks.filter { $0.mediaType == .audio }
        if let first = audio.first {
            let description = (try? await first.load(.formatDescriptions))?.first
            format.audio = .tracks(count: audio.count, firstCodec: description.flatMap(codec(of:)))
        }
        guard !Task.isCancelled else { return nil }
        return format
    }

    /// The description's media subtype as four printable characters, trailing
    /// spaces trimmed ("aac "  → "aac"); nil for anything else, since the
    /// code comes from an outside file (design §3.3).
    static func codec(of description: CMFormatDescription) -> String? {
        codeText(CMFormatDescriptionGetMediaSubType(description))
    }

    static func codeText(_ code: FourCharCode) -> String? {
        let bytes = withUnsafeBytes(of: code.bigEndian, Array.init)
        guard bytes.allSatisfy({ (0x20...0x7E).contains($0) }) else { return nil }
        let text = String(decoding: bytes, as: UTF8.self)
        let trimmed = String(text.reversed().drop(while: { $0 == " " }).reversed())
        return trimmed.isEmpty ? nil : trimmed
    }

    /// Codes of Dolby Vision sample entries, and the configuration boxes a
    /// Dolby Vision stream on a compatible base (an iPhone's HEVC with HLG)
    /// carries in its sample description.
    static let dolbyVisionCodecs: Set<String> = ["dvh1", "dvhe", "dva1", "dvav", "dav1"]
    static let dolbyVisionBoxes: Set<String> = ["dvcC", "dvvC", "dvwC"]

    /// R3: Dolby Vision, whatever its base; otherwise the transfer function
    /// (HLG, or PQ as HDR10); nil for anything else.
    static func hdrKind(of description: CMFormatDescription) -> HDRKind? {
        let atoms = CMFormatDescriptionGetExtension(description,
                                                    extensionKey: kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms)
        let boxes = (atoms as? [String: Any]).map { Set($0.keys) } ?? []
        if let code = codec(of: description), dolbyVisionCodecs.contains(code) { return .dolbyVision }
        if !boxes.isDisjoint(with: dolbyVisionBoxes) { return .dolbyVision }
        let transfer = CMFormatDescriptionGetExtension(description, extensionKey: kCMFormatDescriptionExtension_TransferFunction)
            as? String
        if transfer == kCMFormatDescriptionTransferFunction_ITU_R_2100_HLG as String { return .hlg }
        if transfer == kCMFormatDescriptionTransferFunction_SMPTE_ST_2084_PQ as String { return .hdr10 }
        return nil
    }

    /// The description says two fields a frame. Files that don't say are
    /// taken as progressive.
    static func isInterlaced(_ description: CMFormatDescription) -> Bool {
        (CMFormatDescriptionGetExtension(description, extensionKey: kCMFormatDescriptionExtension_FieldCount)
            as? NSNumber)?.intValue == 2
    }
}
