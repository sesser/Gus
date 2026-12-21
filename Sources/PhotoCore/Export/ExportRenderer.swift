import CoreGraphics
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import ImageIO
import os
import UniformTypeIdentifiers

/// Renders one version for export and writes it: the master through its edit
/// stack at full resolution, resized, output sharpened, watermarked, then
/// encoded in the chosen format and color space.
public struct ExportRenderer: Sendable {
    public enum Failure: Error, Equatable {
        case renderFailed
        case writeFailed
        /// The settings name a watermark the store does not have.
        case missingWatermark
        /// An HDR export (issue #286): the HDR version could not be made, or
        /// its gain map could not be attached.
        case hdrFailed
        /// An HDR export: the original has no gain map that can be used now
        /// (the file changed since its HDR choice was made, say).
        case noUsableGainMap
        /// The photo can't be rendered as edited (issue #397, owner ruling
        /// 1): its look-up table is missing from the library, or a step's
        /// kernels can't run. Nothing is written.
        case notRenderedAsEdited(RenderDegradation)
    }

    /// A fault an HDR export is made to have (the debug script's `export
    /// hdrfail`, design §13.2): AC11 checks what a failed photo leaves.
    public enum HDRFault: Sendable, Equatable {
        case hdrFailed
        case noUsableGainMap
        /// The gain map is attached from this file instead of the one Core
        /// Image writes (tests only: AC19's refusal of a source built for the
        /// purpose, whatever the Mac running them writes).
        case gainMapSource(Data)
    }

    private static let log = Logger(subsystem: AppBranding.bundleIdentifier, category: "export")

    public let generator: PreviewGenerator
    public let watermarks: WatermarkStore?
    /// Makes every HDR export fail; nil in normal use.
    public var hdrFault: HDRFault?

    public init(generator: PreviewGenerator = PreviewGenerator(), watermarks: WatermarkStore? = nil,
                hdrFault: HDRFault? = nil) {
        self.generator = generator
        self.watermarks = watermarks
        self.hdrFault = hdrFault
    }

    /// The final image, at the origin, in the working space.
    func image(source: URL, stack: EditStack, settings: ExportSettings) throws -> CIImage {
        try rendering(source: source, stack: stack, settings: settings).image
    }

    /// The final image and what the decoder did with a machine learning request.
    func rendering(source: URL, stack: EditStack, settings: ExportSettings) throws -> PreviewGenerator.Rendering {
        let pictures = try pictures(source: source, stack: stack, settings: settings, gainMap: nil)
        return PreviewGenerator.Rendering(image: pictures.base, machineLearning: pictures.machineLearning)
    }

    /// An export's pictures, at the origin, in the working space: `base`,
    /// what the SDR export writes, and with a gain map the HDR version
    /// (issue #286, R5): the gain map placed over the same decode, taken
    /// through the same resize, applied last at its full brightening to the
    /// resized and output-sharpened base (`GainMap.fullHDR`), so resizing
    /// and sharpening reach both versions; the watermark is drawn over both
    /// (R6), so it keeps its SDR brightness. `base` is the same graph with a
    /// gain map or without, so an HDR file's base is the SDR export's.
    struct Pictures {
        var base: CIImage
        var hdr: CIImage?
        var machineLearning: MachineLearningNoiseReduction.Outcome
    }

    /// Throws `notRenderedAsEdited` for a render that left a step out
    /// (`RenderDegradation.allowsExport`), before anything is rendered; one
    /// made with LibRaw's demosaic after the GPU's failed goes ahead, logged.
    func pictures(source: URL, stack: EditStack, settings: ExportSettings, gainMap: GainMap?) throws -> Pictures {
        let rendering = try generator.rendering(source: source, stack: stack, longEdge: nil, draft: false,
                                                forSizeOnly: false, placing: gainMap)
        if let blocking = rendering.degradations.blockingExport {
            throw Failure.notRenderedAsEdited(blocking)
        }
        for case .demosaicFallback(let reason) in rendering.degradations {
            Self.log.notice("\(source.lastPathComponent, privacy: .private) exported with LibRaw's demosaic: \(reason, privacy: .public)")
        }
        let rendered = rendering.image
        let extent = rendered.extent
        let shift = CGAffineTransform(translationX: -extent.minX, y: -extent.minY)
        var image = rendered.transformed(by: shift)
        // The gain map keeps its metadata through every step: Core Image reads it from the map.
        var gain = rendering.placedGainMap.map { $0.transformed(by: shift).settingProperties($0.properties) }
        let size = ExportSizing.outputSize(for: extent.size, settings: settings)
        let target = CGRect(origin: .zero, size: size)
        if size != extent.size {
            image = image.resized(to: size)
            if let sharpen = Self.outputSharpening(settings) {
                image = AdjustmentRenderer.sharpen(image, sharpen, scale: 1, extent: target)
            }
            gain = gain.map { $0.resized(to: size).settingProperties($0.properties) }
        }
        var hdr: CIImage?
        if let gainMap, let gain {
            hdr = gainMap.fullHDR(image, placed: gain)
        }
        if let watermark = settings.activeWatermark {
            let mark = try placedWatermark(size: size, watermark: watermark)
            if let mark {
                image = mark.composited(over: image)
                hdr = hdr.map { mark.composited(over: $0) }
            }
        }
        return Pictures(base: image.cropped(to: target), hdr: hdr?.cropped(to: target),
                        machineLearning: rendering.machineLearning)
    }

    /// Renders and writes one file to `url`, replacing what is there only when
    /// `replacing`. The file appears complete or not at all. Returns what the
    /// decoder did with a machine learning request.
    ///
    /// `hdr` (issue #286): the photo is written as one JPEG with the base and
    /// a gain map in the form macOS writes (R2): the SDR export's file, unchanged, with
    /// the gain map attached (`GainMapAttachment`). Only for a JPEG in sRGB
    /// or Display P3 on macOS 26 or later (`HDRExportRule`); the caller
    /// decides. Throws `noUsableGainMap` or `hdrFailed` rather than write SDR
    /// (R11); nothing is written then.
    @discardableResult
    public func export(source: URL, stack: EditStack, values: SidecarValues, settings: ExportSettings,
                       to url: URL, replacing: Bool, hdr: Bool = false) throws -> MachineLearningNoiseReduction.Outcome {
        var gainMap: GainMap?
        if hdr {
            if hdrFault == .noUsableGainMap { throw Failure.noUsableGainMap }
            guard let map = try GainMap.read(source) else { throw Failure.noUsableGainMap }
            gainMap = map
        }
        let pictures = try pictures(source: source, stack: stack, settings: settings, gainMap: gainMap)
        guard let cgImage = generator.engine.makeCGImage(pictures.base, colorSpace: settings.colorSpace.cgColorSpace,
                                                         bitsPerComponent: settings.bitsPerComponent)
        else { throw Failure.renderFailed }
        var gainMapSource: Data?
        if let gainMap {
            if case .gainMapSource(let data) = hdrFault {
                gainMapSource = data
            } else {
                guard hdrFault == nil, let picture = pictures.hdr,
                      let data = Self.gainMapSource(base: pictures.base, hdr: picture, headroom: gainMap.headroom,
                                                    colorSpace: settings.colorSpace.cgColorSpace, engine: generator.engine)
                else { throw Failure.hdrFailed }
                gainMapSource = data
            }
        }
        let sourceProperties = CGImageSourceCreateWithURL(source as CFURL, nil)
            .flatMap { CGImageSourceCopyPropertiesAtIndex($0, 0, nil) as? [CFString: Any] } ?? [:]
        let metadata = ExportMetadata.make(source: sourceProperties, values: values, settings: settings)
        try Self.write(cgImage, metadata: metadata, settings: settings, to: url, replacing: replacing,
                       attaching: gainMapSource)
        return pictures.machineLearning
    }

    /// A JPEG Core Image writes for `base` with `hdr` as its HDR picture: the
    /// source of the gain map attached to the export (spike #311, "What was
    /// tried"). Core Image derives the gain map, one channel, as large as the
    /// base. The file states `headroom`, the original photo's (R5), so a
    /// display with less headroom fits the export as the loupe fits the
    /// photo. Its own base picture is not used. Nil before macOS 26
    /// (`settingContentHeadroom`) or when Core Image can't write it.
    static func gainMapSource(base: CIImage, hdr: CIImage, headroom: Float, colorSpace: CGColorSpace,
                              engine: RenderEngine) -> Data? {
        guard #available(macOS 26, *) else { return nil }
        let options: [CIImageRepresentationOption: Any] = [.hdrImage: hdr.settingContentHeadroom(headroom)]
        return engine.withContext { $0.jpegRepresentation(of: base, colorSpace: colorSpace, options: options) }
    }

    // MARK: Steps

    /// Unsharp mask settings for the output size and medium, or nil when off.
    /// Print gets a wider radius as the resolution goes up, since ink spreads
    /// over more pixels.
    static func outputSharpening(_ settings: ExportSettings) -> Sharpen? {
        let amount: Double
        switch (settings.sharpening, settings.sharpeningTarget) {
        case (.off, _): return nil
        case (.light, .screen): amount = 35
        case (.standard, .screen): amount = 60
        case (.strong, .screen): amount = 95
        case (.light, .print): amount = 50
        case (.standard, .print): amount = 85
        case (.strong, .print): amount = 125
        }
        let radius = settings.sharpeningTarget == .screen ? 0.6 : min(max(Double(settings.ppi) / 300, 0.6), 2)
        return Sharpen(amount: amount, radius: radius, detail: 30, masking: 15)
    }

    /// The watermark faded and placed for an image of `size`, to draw over
    /// it; nil when it has no area there.
    private func placedWatermark(size: CGSize, watermark: Watermark) throws -> CIImage? {
        guard let watermarks, watermarks.contains(watermark.identifier),
              let mark = CIImage(contentsOf: watermarks.fileURL(for: watermark.identifier)), !mark.extent.isEmpty
        else { throw Failure.missingWatermark }
        let rect = WatermarkLayout.rect(imageSize: size, watermarkSize: mark.extent.size, watermark: watermark)
        guard rect.width > 0, rect.height > 0 else { return nil }
        let fade = CIFilter.colorMatrix()
        fade.inputImage = mark
        let opacity = CGFloat(min(max(watermark.opacity, 0), 1))
        // Premultiplied: fading scales every component.
        fade.rVector = CIVector(x: opacity, y: 0, z: 0, w: 0)
        fade.gVector = CIVector(x: 0, y: opacity, z: 0, w: 0)
        fade.bVector = CIVector(x: 0, y: 0, z: opacity, w: 0)
        fade.aVector = CIVector(x: 0, y: 0, z: 0, w: opacity)
        return (fade.outputImage ?? mark)
            .transformed(by: CGAffineTransform(translationX: -mark.extent.minX, y: -mark.extent.minY))
            .resized(to: CGSize(width: max(1, rect.width.rounded()), height: max(1, rect.height.rounded())))
            .transformed(by: CGAffineTransform(translationX: rect.minX.rounded(), y: rect.minY.rounded()))
    }

    /// `attaching`: a JPEG Core Image wrote with the gain map for this
    /// picture (`gainMapSource`). The export is then encoded to memory as it
    /// would be to the file, the gain map attached there (`GainMapAttachment`),
    /// and the result written once to the hidden name with
    /// `.withoutOverwriting` (an exclusive create, so never through a link
    /// planted at that name) before it is moved into place. Nothing is read
    /// back from the destination folder (security review L1), and a write or
    /// move that fails reports the system's reason, as an SDR export's does
    /// (code review C3). A failure to attach throws `hdrFailed` and leaves
    /// nothing.
    static func write(_ image: CGImage, metadata: ExportMetadata, settings: ExportSettings, to url: URL,
                      replacing: Bool, attaching gainMapSource: Data? = nil) throws {
        let fileManager = FileManager.default
        // A hidden name next to the target, so the move is a rename on the same volume.
        let temporary = url.deletingLastPathComponent()
            .appending(path: ".\(url.lastPathComponent).\(UUID().uuidString).partial", directoryHint: .notDirectory)
        defer { try? fileManager.removeItem(at: temporary) }

        let type = (settings.format == .jpeg ? UTType.jpeg : UTType.tiff).identifier as CFString
        var properties = metadata.properties
        switch settings.format {
        case .jpeg:
            properties[kCGImageDestinationLossyCompressionQuality] = min(max(settings.jpegQuality, 0), 1)
        case .tiff:
            var tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any] ?? [:]
            tiff[kCGImagePropertyTIFFCompression] = settings.tiffCompression.tagValue
            properties[kCGImagePropertyTIFFDictionary] = tiff
        }
        func encode(into destination: CGImageDestination?) throws {
            guard let destination else { throw Failure.writeFailed }
            CGImageDestinationAddImageAndMetadata(destination, image, metadata.xmp, properties as CFDictionary)
            guard CGImageDestinationFinalize(destination) else { throw Failure.writeFailed }
        }

        if let gainMapSource {
            let encoded = NSMutableData()
            try encode(into: CGImageDestinationCreateWithData(encoded as CFMutableData, type, 1, nil))
            let combined: Data
            do {
                combined = try GainMapAttachment.attach(base: encoded as Data, from: gainMapSource)
            } catch {
                log.error("Attaching a gain map failed: \(String(describing: error), privacy: .public)")
                throw Failure.hdrFailed
            }
            try combined.write(to: temporary, options: .withoutOverwriting)
        } else {
            try encode(into: CGImageDestinationCreateWithURL(temporary as CFURL, type, 1, nil))
        }

        if replacing, fileManager.fileExists(atPath: url.path) {
            _ = try fileManager.replaceItemAt(url, withItemAt: temporary)
        } else {
            try fileManager.moveItem(at: temporary, to: url)
        }
    }
}
