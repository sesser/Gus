import CoreGraphics
import Foundation

/// How videos are written (video-editing-export PRD R17, R20, R21; design §8).
/// Kept apart from `ExportSettings`, which export presets store: presets are
/// photo settings, and the last video choices are remembered on their own.
/// Every field decodes with its default when missing or unknown, so values a
/// later build saved (an ffmpeg choice, say) fall back instead of failing.
public struct VideoExportSettings: Codable, Hashable, Sendable {
    public enum Format: String, Codable, Hashable, Sendable, CaseIterable {
        case mp4, mov

        public var fileExtension: String {
            switch self {
            case .mp4: "mp4"
            case .mov: "mov"
            }
        }
    }

    public enum Codec: String, Codable, Hashable, Sendable, CaseIterable {
        case h264, hevc
    }

    /// The short side of the output, so a vertical video gets the same size
    /// as a horizontal one (R20).
    public enum Size: String, Codable, Hashable, Sendable, CaseIterable {
        case original
        case uhd2160
        case hd1080
        case hd720

        /// Pixels on the short side; nil: the source's.
        public var shortSide: Int? {
            switch self {
            case .original: nil
            case .uhd2160: 2160
            case .hd1080: 1080
            case .hd720: 720
            }
        }
    }

    public enum Quality: String, Codable, Hashable, Sendable, CaseIterable {
        case high, medium, small
    }

    public var format: Format = .mp4
    public var codec: Codec = .h264
    public var size: Size = .hd1080
    public var quality: Quality = .high

    public init(format: Format = .mp4, codec: Codec = .h264, size: Size = .hd1080, quality: Quality = .high) {
        self.format = format
        self.codec = codec
        self.size = size
        self.quality = quality
    }

    private enum CodingKeys: String, CodingKey {
        case format, codec, size, quality
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        func value<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T {
            ((try? container.decodeIfPresent(T.self, forKey: key)) ?? nil) ?? fallback
        }
        format = value(.format, .mp4)
        codec = value(.codec, .h264)
        size = value(.size, .hd1080)
        quality = value(.quality, .high)
    }

    public func jsonString() throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return String(decoding: try encoder.encode(self), as: UTF8.self)
    }

    public static func decode(from json: String) throws -> VideoExportSettings {
        try JSONDecoder().decode(VideoExportSettings.self, from: Data(json.utf8))
    }

    // MARK: Output

    /// The output's size for a source shown at `source` (oriented): the short
    /// side at `size`, the aspect ratio kept, never larger than the source,
    /// and even on both sides as the encoders need (R20, AC10).
    public func outputSize(for source: CGSize) -> CGSize {
        let width = max(1, abs(source.width)), height = max(1, abs(source.height))
        let short = min(width, height)
        let target = size.shortSide.map { min(CGFloat($0), short) } ?? short
        let scale = target / short
        func even(_ value: CGFloat) -> CGFloat { max(2, (value / 2).rounded() * 2) }
        return CGSize(width: even(width * scale), height: even(height * scale))
    }

    /// Average video bit rate for `size` at `framesPerSecond`: bits per pixel
    /// per frame by quality, HEVC at about 60% of H.264 for the same look,
    /// and never below a floor that keeps small clips watchable.
    public func videoBitRate(for size: CGSize, framesPerSecond: Double) -> Int {
        let bitsPerPixel: Double = switch quality {
        case .high: 0.16
        case .medium: 0.09
        case .small: 0.05
        }
        let codecFactor = codec == .hevc ? 0.6 : 1
        let rate = framesPerSecond.isFinite && framesPerSecond > 0 ? min(framesPerSecond, 240) : 30
        let bits = Double(size.width * size.height) * rate * bitsPerPixel * codecFactor
        return max(500_000, Int(bits.rounded()))
    }

    /// AAC bit rate for stereo; mono gets half.
    public var audioBitRate: Int {
        switch quality {
        case .high: 256_000
        case .medium: 192_000
        case .small: 128_000
        }
    }
}
