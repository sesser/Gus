import CoreGraphics
import CoreImage
import CoreVideo
import Foundation
import ImageIO

/// HEIC and JPEG files with HDR content, written by Core Image (issue #277).
///
/// Every file's SDR picture is `SyntheticImages.makeImage` for `seed` (so
/// each seed gives a file of its own), and its HDR picture is that picture's
/// light times `gain` everywhere, mid-tones and shadows included, as an
/// iPhone's gain map lifts much of the picture and not only what is above
/// SDR white (the owner's `IMG_0546.HEIC`: the HDR rendition's median
/// luminance is 1.65 times the SDR one's).
public enum HDRTestImages {
    public enum Container: Sendable { case heic, jpeg }

    public enum Transfer: Sendable {
        case pq, hlg

        var colorSpace: CGColorSpace {
            CGColorSpace(name: self == .pq ? CGColorSpace.displayP3_PQ : CGColorSpace.displayP3_HLG)!
        }
    }

    /// An SDR image with a gain map whose HDR rendition is the lifted picture.
    /// `gain` is linear (2 is one stop), at least 1. Throws when Core Image
    /// can't encode it.
    public static func writeGainMap(to url: URL, width: Int, height: Int, seed: UInt64, gain: Double,
                                    container: Container = .heic) throws {
        let (sdr, lifted) = try pictures(width: width, height: height, seed: seed, gain: gain)
        let options: [CIImageRepresentationOption: Any] = [.hdrImage: lifted]
        let space = CGColorSpace(name: CGColorSpace.displayP3)!
        let data: Data? = switch container {
        case .heic: context.heifRepresentation(of: sdr, format: .RGBA8, colorSpace: space, options: options)
        case .jpeg: context.jpegRepresentation(of: sdr, colorSpace: space, options: options)
        }
        guard let data else { throw CocoaError(.fileWriteUnknown) }
        try data.write(to: url)
    }

    /// An SDR image with a gain map that brightens one part of the picture
    /// more than the rest (issue #282): its HDR picture is the SDR one's
    /// light times `bright` in `brightRegion` (unit coordinates of the stored
    /// image, origin at the top left; by default the left half of its top
    /// third) and times `dim` elsewhere. Written with EXIF `orientation` (1 to
    /// 8), so a gain map applied without turning it as the photo is turned
    /// lands on the wrong picture content.
    ///
    /// `kind` chooses which gain map the file carries: an ISO 21496-1 one
    /// (written by Core Image) or only Apple's (`writeAppleGainMap`).
    public static func writePatternedGainMap(to url: URL, width: Int, height: Int, seed: UInt64,
                                             orientation: Int32 = 1, bright: Double = 4, dim: Double = 1.5,
                                             brightRegion: CGRect = CGRect(x: 0, y: 0, width: 0.5, height: 1.0 / 3),
                                             container: Container = .heic, kind: GainMapKind = .iso,
                                             metadata: [String: Any] = [:]) throws {
        precondition(metadata.isEmpty || kind != .apple, "metadata is written for ISO gain maps only")
        if kind == .apple {
            try writeAppleGainMap(to: url, width: width, height: height, seed: seed, orientation: orientation,
                                  bright: bright, dim: dim, brightRegion: brightRegion, container: container)
            return
        }
        let (sdr, _) = try pictures(width: width, height: height, seed: seed, gain: 1)
        // Core Image's y axis points up: the stored image's top is at the top of the extent.
        let region = CGRect(x: brightRegion.minX * Double(width), y: (1 - brightRegion.maxY) * Double(height),
                            width: brightRegion.width * Double(width), height: brightRegion.height * Double(height))
        let lifted = scaled(sdr, by: bright).cropped(to: region).composited(over: scaled(sdr, by: dim))
            .cropped(to: sdr.extent)
        // `metadata`: more of the file's properties (Exif, GPS, TIFF and IPTC dictionaries).
        let tagged = sdr.settingProperties(metadata.merging([kCGImagePropertyOrientation as String: orientation]) { $1 })
        let options: [CIImageRepresentationOption: Any] = [.hdrImage: lifted]
        let space = CGColorSpace(name: CGColorSpace.displayP3)!
        let data: Data? = switch container {
        case .heic: context.heifRepresentation(of: tagged, format: .RGBA8, colorSpace: space, options: options)
        case .jpeg: context.jpegRepresentation(of: tagged, colorSpace: space, options: options)
        }
        guard let data else { throw CocoaError(.fileWriteUnknown) }
        try data.write(to: url)
    }

    /// Which gain map a synthetic file carries.
    public enum GainMapKind: String, Sendable, CaseIterable, CustomStringConvertible {
        /// ISO 21496-1, whose metadata is on the gain map (Core Image writes it).
        case iso
        /// Only Apple's, as iPhone photos taken before ISO gain maps carry:
        /// its headroom is in the file's Apple maker dictionary (tags 33 and
        /// 48), not on the gain map (issue #282, QA Q1).
        case apple

        public var description: String { rawValue }
    }

    /// The headroom of `writeAppleGainMap`'s files: Apple maker tags 33 = 1
    /// and 48 = 1 give 2² (measured on macOS 27.2: the system's HDR decode
    /// reports a content headroom of exactly 4).
    public static let appleHeadroom = 4.0

    /// An SDR image with only Apple's kind of gain map (no ISO 21496-1
    /// one), written by ImageIO: the picture of `writePatternedGainMap`,
    /// brightened by about `bright` in `brightRegion` and `dim` elsewhere
    /// (at most `appleHeadroom`). The gains are approximate: Apple's map
    /// holds sRGB-encoded fractions of the headroom, gain ≈ 1 + (headroom − 1)
    /// × value (measured within 3%); tests compare with the system's HDR
    /// decode of the file, not with these numbers. The gain map is half the
    /// picture's size, as an iPhone's, and stored unturned under EXIF
    /// `orientation`.
    public static func writeAppleGainMap(to url: URL, width: Int, height: Int, seed: UInt64,
                                         orientation: Int32 = 1, bright: Double = 4, dim: Double = 1.5,
                                         brightRegion: CGRect = CGRect(x: 0, y: 0, width: 0.5, height: 1.0 / 3),
                                         container: Container = .heic) throws {
        guard let picture = SyntheticImages.makeImage(width: width, height: height, seed: seed) else {
            throw CocoaError(.fileWriteUnknown)
        }
        let type = container == .heic ? "public.heic" : "public.jpeg"
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, type as CFString, 1, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        let properties: [CFString: Any] = [
            kCGImagePropertyOrientation: orientation,
            kCGImagePropertyMakerAppleDictionary: ["33": 1.0, "48": 1.0],
        ]
        CGImageDestinationAddImage(destination, picture, properties as CFDictionary)

        let mapWidth = max(1, width / 2), mapHeight = max(1, height / 2)
        func value(gain: Double) -> UInt8 {
            let linear = min(1, max(0, (gain - 1) / (appleHeadroom - 1)))
            let encoded = linear <= 0.0031308 ? 12.92 * linear : 1.055 * pow(linear, 1 / 2.4) - 0.055
            return UInt8((encoded * 255).rounded())
        }
        let high = value(gain: bright), low = value(gain: dim)
        var bytes = [UInt8](repeating: low, count: mapWidth * mapHeight)
        for row in 0..<mapHeight {
            // Unit coordinates of the stored image, origin at the top left (row 0 is the top).
            let y = (Double(row) + 0.5) / Double(mapHeight)
            for column in 0..<mapWidth {
                let x = (Double(column) + 0.5) / Double(mapWidth)
                if brightRegion.contains(CGPoint(x: x, y: y)) { bytes[row * mapWidth + column] = high }
            }
        }
        let metadata = CGImageMetadataCreateMutable()
        CGImageMetadataRegisterNamespaceForPrefix(metadata, "http://ns.apple.com/HDRGainMap/1.0/" as CFString,
                                                  "HDRGainMap" as CFString, nil)
        CGImageMetadataSetValueWithPath(metadata, nil, "HDRGainMap:HDRGainMapVersion" as CFString, 65536 as CFNumber)
        let description: [String: Any] = [
            "Width": mapWidth, "Height": mapHeight, "BytesPerRow": mapWidth,
            "PixelFormat": kCVPixelFormatType_OneComponent8,
        ]
        let info: [CFString: Any] = [
            kCGImageAuxiliaryDataInfoData: Data(bytes),
            kCGImageAuxiliaryDataInfoDataDescription: description,
            kCGImageAuxiliaryDataInfoMetadata: metadata,
        ]
        CGImageDestinationAddAuxiliaryDataInfo(destination, kCGImageAuxiliaryDataTypeHDRGainMap, info as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
    }

    /// The picture of `writePatternedGainMap` with both kinds of gain map, as
    /// iPhone photos since iOS 18 carry them (issue #286, AC4): the ISO
    /// 21496-1 one Core Image writes for the picture and Apple's of
    /// `writeAppleGainMap`, with the Apple maker tags, in one file written by
    /// ImageIO.
    public static func writeBothGainMaps(to url: URL, width: Int, height: Int, seed: UInt64,
                                         orientation: Int32 = 1, bright: Double = 4, dim: Double = 1.5,
                                         brightRegion: CGRect = CGRect(x: 0, y: 0, width: 0.5, height: 1.0 / 3),
                                         container: Container = .heic) throws {
        try writePatternedGainMap(to: url, width: width, height: height, seed: seed, orientation: orientation,
                                  bright: bright, dim: dim, brightRegion: brightRegion, container: container, kind: .iso)
        guard let isoSource = CGImageSourceCreateWithData(try Data(contentsOf: url) as CFData, nil),
              let iso = CGImageSourceCopyAuxiliaryDataInfoAtIndex(isoSource, 0, kCGImageAuxiliaryDataTypeISOGainMap)
        else { throw CocoaError(.fileReadCorruptFile) }
        try writeAppleGainMap(to: url, width: width, height: height, seed: seed, orientation: orientation,
                              bright: bright, dim: dim, brightRegion: brightRegion, container: container)
        guard let appleSource = CGImageSourceCreateWithData(try Data(contentsOf: url) as CFData, nil),
              let picture = CGImageSourceCreateImageAtIndex(appleSource, 0, nil),
              let apple = CGImageSourceCopyAuxiliaryDataInfoAtIndex(appleSource, 0, kCGImageAuxiliaryDataTypeHDRGainMap),
              let destination = CGImageDestinationCreateWithURL(url as CFURL,
                                                                (container == .heic ? "public.heic" : "public.jpeg") as CFString,
                                                                1, nil)
        else { throw CocoaError(.fileWriteUnknown) }
        let properties: [CFString: Any] = [
            kCGImagePropertyOrientation: orientation,
            kCGImagePropertyMakerAppleDictionary: ["33": 1.0, "48": 1.0],
        ]
        CGImageDestinationAddImage(destination, picture, properties as CFDictionary)
        CGImageDestinationAddAuxiliaryDataInfo(destination, kCGImageAuxiliaryDataTypeHDRGainMap, apple)
        CGImageDestinationAddAuxiliaryDataInfo(destination, kCGImageAuxiliaryDataTypeISOGainMap, iso)
        guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
    }

    /// A 10-bit HEIC whose own encoding is HDR (PQ or HLG Display P3): the
    /// lifted picture itself, with a gain map toward the SDR picture when
    /// `gainMap` (Core Image writes one only when the encoder supports it).
    public static func writeHDREncoded(to url: URL, width: Int, height: Int, seed: UInt64, gain: Double,
                                       transfer: Transfer, gainMap: Bool = false) throws {
        let (sdr, lifted) = try pictures(width: width, height: height, seed: seed, gain: gain)
        let options: [CIImageRepresentationOption: Any] = gainMap ? [.hdrImage: lifted] : [:]
        let base = gainMap ? sdr : lifted
        let data = try context.heif10Representation(of: base, colorSpace: transfer.colorSpace, options: options)
        try data.write(to: url)
    }

    private static let context = CIContext(options: [
        .workingColorSpace: CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3)!,
        .workingFormat: CIFormat.RGBAh,
    ])

    private static func pictures(width: Int, height: Int, seed: UInt64, gain: Double) throws -> (sdr: CIImage, lifted: CIImage) {
        guard let pattern = SyntheticImages.makeImage(width: width, height: height, seed: seed) else {
            throw CocoaError(.fileWriteUnknown)
        }
        let sdr = CIImage(cgImage: pattern)
        // Scaled in linear light: the HDR picture is `gain` times the SDR one's light.
        return (sdr, scaled(sdr, by: gain))
    }

    /// `image`'s light times `gain` (the context works in linear light).
    private static func scaled(_ image: CIImage, by gain: Double) -> CIImage {
        image.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: gain, y: 0, z: 0, w: 0),
            "inputGVector": CIVector(x: 0, y: gain, z: 0, w: 0),
            "inputBVector": CIVector(x: 0, y: 0, z: gain, w: 0),
        ])
    }
}
