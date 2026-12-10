import Foundation

/// The Info tab's Format line, `4K/60p H.264/AC-3` (issue #381; design §3).
/// The structure, names and number rules live here so they are tested; the
/// few translated words come in through `Words`, filled by the app from its
/// String Catalog.
public enum VideoFormatText {
    /// The translated parts of the line (design §8).
    public struct Words: Sendable {
        /// "4K".
        public var fourK: String
        /// "no audio", after other parts.
        public var noAudio: String
        /// "No audio", alone.
        public var noAudioAlone: String
        /// "+1 audio track", "+2 audio tracks": the tracks after the first.
        public var moreTracks: @Sendable (Int) -> String
        /// "2 audio tracks": all of them, when the first one's codec can't be read.
        public var tracks: @Sendable (Int) -> String

        public init(fourK: String, noAudio: String, noAudioAlone: String,
                    moreTracks: @escaping @Sendable (Int) -> String, tracks: @escaping @Sendable (Int) -> String) {
            self.fourK = fourK
            self.noAudio = noAudio
            self.noAudioAlone = noAudioAlone
            self.moreTracks = moreTracks
            self.tracks = tracks
        }
    }

    /// The whole line; nil when nothing in it could be read (design §3.5:
    /// no Format row). Parts that can't be read are left out with the slash
    /// or space that went with them.
    public static func line(_ format: VideoFormat, words: Words, locale: Locale = .current) -> String? {
        let picture = [resolution(format, fourK: words.fourK), rate(format, locale: locale)]
            .compactMap(\.self).joined(separator: "/")
        var firstAudio: String?
        var suffix: String?
        switch format.audio {
        case .none:
            suffix = words.noAudio
        case .tracks(let count, let codec):
            firstAudio = codec.map(codecName)
            if count > 1 {
                suffix = codec == nil ? words.tracks(count) : words.moreTracks(count - 1)
            }
        }
        let codecs = [format.videoCodec.map(codecName), firstAudio].compactMap(\.self).joined(separator: "/")
        let main = [picture, codecs].filter { !$0.isEmpty }.joined(separator: " ")
        if main.isEmpty {
            // "No audio" alone; or "2 audio tracks" when that is all there is.
            if format.audio == .none { return words.noAudioAlone }
            return suffix
        }
        return [main, suffix].compactMap(\.self).joined(separator: ", ")
    }

    /// The HDR row's value (design §4); nil for SDR or an unknown kind.
    public static func hdr(_ format: VideoFormat) -> String? {
        format.hdr?.name
    }

    // MARK: Parts

    /// R6: 4K, 1080 and 720 by name in either orientation; any other size as
    /// shown, `2560×1440`, with no spaces or separators.
    public static func resolution(_ format: VideoFormat, fourK: String) -> String? {
        guard let width = format.width, let height = format.height, width > 0, height > 0 else { return nil }
        let long = max(width, height), short = min(width, height)
        switch (long, short) {
        case (3840, 2160), (4096, 2160): return fourK
        case (1920, 1080): return "1080"
        case (1280, 720): return "720"
        default: return "\(width)×\(height)"
        }
    }

    /// The rates cameras label with decimals: 24, 30, 60 and 120 × 1000/1001.
    static let fractionalRates: [(rate: Double, label: Double, digits: Int)] = [
        (24_000 / 1001, 23.976, 3), (30_000 / 1001, 29.97, 2), (60_000 / 1001, 59.94, 2), (120_000 / 1001, 119.88, 2),
    ]

    /// How close a rate must be to one of `fractionalRates` to take its
    /// label. A true 24 or 30 is 0.024 or 0.03 away, five times this; a
    /// file's own rate for 30000/1001 is within 1e-5 (Float).
    static let fractionalTolerance = 0.005

    /// The highest rate shown. The rate comes from an outside file, and a
    /// crafted one can claim any Float; above this it is not a real frame
    /// rate, and converting it to `Int` could trap (security review S1).
    static let maximumRate = 10_000.0

    /// R7, R8: "60p", "29.97p", "240p"; without the `p` for interlaced video
    /// ("1080/29.97"). The standard fractional rates keep their decimals;
    /// anything else is rounded to a whole number. Digits are always 0 to 9,
    /// as in the rest of the line, with the decimal separator `locale` uses
    /// for them (design §11.2: `29,97p` in German, `60p` in Arabic).
    public static func rate(_ format: VideoFormat, locale: Locale = .current) -> String? {
        guard let rate = format.frameRate, rate.isFinite, rate > 0, rate <= maximumRate else { return nil }
        let latin = latinDigits(locale)
        let number: String
        if let match = fractionalRates.first(where: { abs($0.rate - rate) < fractionalTolerance }) {
            number = match.label.formatted(.number.precision(.fractionLength(match.digits)).grouping(.never).locale(latin))
        } else {
            let whole = rate.rounded()
            guard whole >= 1 else { return nil }
            number = Int(whole).formatted(.number.grouping(.never).locale(latin))
        }
        return format.isInterlaced ? number : number + "p"
    }

    /// `locale` with its numbering system set to Latin digits, which also
    /// gives the decimal separator that goes with them.
    static func latinDigits(_ locale: Locale) -> Locale {
        var components = Locale.Components(locale: locale)
        components.numberingSystem = Locale.NumberingSystem("latn")
        return Locale(components: components)
    }

    /// R9: the usual name for a file's four-character code; the code itself
    /// for one without (design §3.3). Not translated.
    public static func codecName(_ code: String) -> String {
        if code.hasPrefix("aac") { return "AAC" }
        return names[code] ?? code
    }

    private static let names: [String: String] = [
        "avc1": "H.264", "avc3": "H.264",
        "dva1": "H.264", "dvav": "H.264",
        "hvc1": "HEVC", "hev1": "HEVC", "dvh1": "HEVC", "dvhe": "HEVC",
        "apco": "ProRes", "apcs": "ProRes", "apcn": "ProRes", "apch": "ProRes", "ap4h": "ProRes", "ap4x": "ProRes",
        "aprn": "ProRes RAW", "aprh": "ProRes RAW",
        "av01": "AV1", "dav1": "AV1",
        "vp09": "VP9",
        "jpeg": "Motion JPEG",
        "mp4v": "MPEG-4",
        "ac-3": "AC-3",
        "ec-3": "E-AC-3",
        ".mp3": "MP3",
        "lpcm": "PCM",
        "alac": "Apple Lossless",
    ]
}

/// The grid's size mark on a video (issue #381, R15 to R18; design §6.1),
/// from the pixel size the catalog stores, so it shows offline and needs no
/// file read.
public enum VideoSizeClass: String, Hashable, Sendable, CaseIterable {
    case fourK
    case hd
    case sd

    /// R16, with the longer side L and shorter side S: 4K when L ≥ 3840 or
    /// S ≥ 2160 (8K included); HD when L ≥ 1280 or S ≥ 720; SD below. Nil
    /// when either side is unknown (R17).
    public init?(width: Int, height: Int) {
        guard width > 0, height > 0 else { return nil }
        let long = max(width, height), short = min(width, height)
        if long >= 3840 || short >= 2160 {
            self = .fourK
        } else if long >= 1280 || short >= 720 {
            self = .hd
        } else {
            self = .sd
        }
    }
}

extension CatalogItem {
    /// A video's size mark; nil for a photo or a video of unknown size.
    /// The catalog's size is the original file's, so edits never change it (R20).
    public var videoSizeClass: VideoSizeClass? {
        isVideo ? VideoSizeClass(width: pixelWidth, height: pixelHeight) : nil
    }
}

/// What the Info tab shows for the Format and HDR rows (design §5), from
/// the video the section describes, the focused one, and the last read.
public enum VideoFormatRows: Equatable, Sendable {
    /// Neither row: a photo, an offline video, or a read that found nothing.
    case hidden
    /// The Format label with an empty value, holding the row's place.
    case reading
    /// The line (nil: no Format row) and the HDR kind (nil: no HDR row).
    case shown(line: String?, hdr: String?)

    /// One read, tagged with the version it was made for, so another
    /// video's result is never shown (AC11).
    public struct Read: Equatable, Sendable {
        public var versionID: Int64
        /// Nil: the read failed (not remembered: a new selection reads again).
        public var format: VideoFormat?

        public init(versionID: Int64, format: VideoFormat?) {
            self.versionID = versionID
            self.format = format
        }
    }

    /// - Parameters:
    ///   - shownVersionID, shownIsVideo: the version the Info section describes
    ///     (its details can trail the focus while they load).
    ///   - focusedVersionID, focusedIsOnline: the focused version and whether
    ///     its original's volume is connected.
    ///   - read: the latest finished read, for whichever version.
    public static func rows(shownVersionID: Int64, shownIsVideo: Bool, focusedVersionID: Int64?, focusedIsOnline: Bool,
                            read: Read?, words: VideoFormatText.Words, locale: Locale = .current) -> VideoFormatRows {
        guard shownIsVideo else { return .hidden }
        // An offline focus never shows a row, even while the section still
        // describes the previous video (design review F1: no flash between
        // two offline videos).
        guard focusedIsOnline else { return .hidden }
        // The section still describes the previous video: hold the place.
        guard focusedVersionID == shownVersionID else { return .reading }
        guard let read, read.versionID == shownVersionID else { return .reading }
        guard let format = read.format else { return .hidden }
        let line = VideoFormatText.line(format, words: words, locale: locale)
        let hdr = VideoFormatText.hdr(format)
        return line == nil && hdr == nil ? .hidden : .shown(line: line, hdr: hdr)
    }
}
