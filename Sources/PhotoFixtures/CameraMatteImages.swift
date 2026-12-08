import CoreGraphics
import CoreVideo
import Foundation
import ImageIO
import PhotoCore

/// Synthetic photos with camera mattes (issue #332): what an iPhone writes
/// into a Portrait-mode HEIC, written by ImageIO so tests never depend on
/// real photos. Each matte is 8-bit gray (`L008`) with the XMP version tag
/// the camera writes, stored as the picture's pixels are (before its EXIF
/// orientation), at any size (an iPhone's are a third of the photo's width).
///
/// Both containers store the mattes lossily (HEVC or JPEG, measured on
/// macOS 27.2): levels come back a few steps off near edges and in flat
/// areas, so tests compare with tolerances or use mattes made of flat
/// blocks. A matte of all zeros reads back as all zeros.
public enum CameraMatteImages {
    public enum Container: Sendable { case heic, jpeg }

    /// One matte: `levels` row-major, top row first, in the stored frame.
    public struct Matte: Sendable {
        public var width: Int
        public var height: Int
        public var levels: [UInt8]

        public init(width: Int, height: Int, levels: [UInt8]) {
            self.width = width
            self.height = height
            self.levels = levels
        }

        /// A matte of `width` × `height` whose level at each pixel center
        /// (unit coordinates of the stored frame, origin top left) is `level`.
        public init(width: Int, height: Int, _ level: (_ x: Double, _ y: Double) -> UInt8) {
            self.width = width
            self.height = height
            levels = (0..<(width * height)).map { index in
                level((Double(index % width) + 0.5) / Double(width), (Double(index / width) + 0.5) / Double(height))
            }
        }

        /// 255 inside `region` (unit coordinates of the stored frame), 0 elsewhere.
        public static func region(_ region: CGRect, width: Int, height: Int) -> Matte {
            Matte(width: width, height: height) { region.contains(CGPoint(x: $0, y: $1)) ? 255 : 0 }
        }

        /// Nothing set: what a photo with no teeth showing holds for Teeth.
        public static func empty(width: Int, height: Int) -> Matte {
            Matte(width: width, height: height, levels: [UInt8](repeating: 0, count: width * height))
        }
    }

    /// Writes a `width` × `height` picture (the seed's, or `picture`) with
    /// `mattes`, under EXIF `orientation`.
    public static func write(to url: URL, width: Int, height: Int, seed: UInt64 = 1, orientation: Int = 1,
                             container: Container = .heic, mattes: [CameraMatteKind: Matte],
                             picture: CGImage? = nil) throws {
        guard let picture = picture ?? SyntheticImages.makeImage(width: width, height: height, seed: seed),
              picture.width == width, picture.height == height else {
            throw CocoaError(.fileWriteUnknown)
        }
        let type = container == .heic ? "public.heic" : "public.jpeg"
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, type as CFString, 1, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        CGImageDestinationAddImage(destination, picture, [kCGImagePropertyOrientation: orientation] as CFDictionary)
        for kind in CameraMatteKind.allCases {
            guard let matte = mattes[kind] else { continue }
            CGImageDestinationAddAuxiliaryDataInfo(destination, CameraMattes.auxiliaryType(kind),
                                                   info(matte, portrait: kind == .portrait) as CFDictionary)
        }
        guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
    }

    /// The auxiliary data dictionary ImageIO writes a matte from, with the
    /// camera's version tag (portrait effects matte 65537, segmentation 65536).
    static func info(_ matte: Matte, portrait: Bool) -> [CFString: Any] {
        let metadata = CGImageMetadataCreateMutable()
        let (namespace, prefix, tag, version) = portrait
            ? ("http://ns.apple.com/portraitEffectsMatte/1.0/", "portraitEffectsMatte", "PortraitEffectsMatteVersion", 65537)
            : ("http://ns.apple.com/semanticSegmentationMatte/1.0/", "semanticSegmentationMatte",
               "SemanticSegmentationMatteVersion", 65536)
        CGImageMetadataRegisterNamespaceForPrefix(metadata, namespace as CFString, prefix as CFString, nil)
        CGImageMetadataSetValueWithPath(metadata, nil, "\(prefix):\(tag)" as CFString, version as CFNumber)
        let description: [String: Any] = [
            "Width": matte.width, "Height": matte.height, "BytesPerRow": matte.width,
            "PixelFormat": kCVPixelFormatType_OneComponent8,
        ]
        return [
            kCGImageAuxiliaryDataInfoData: Data(matte.levels),
            kCGImageAuxiliaryDataInfoDataDescription: description,
            kCGImageAuxiliaryDataInfoMetadata: metadata,
        ]
    }
}
