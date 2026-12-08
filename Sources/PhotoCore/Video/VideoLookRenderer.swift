import AVFoundation
import CoreImage
import Metal

/// Renders a video's look on its frames (issue #369; status.md, "Spike
/// question"): one `AVVideoComposition` that the loupe's player, the export's
/// reader and single frames all use, so what plays is what is exported (R13,
/// AC7) to 8-bit rounding.
///
/// The composition's color properties are Rec. 709: AVFoundation converts an
/// HDR source to SDR before the look sees it, with the conversion a
/// look-less export uses (`VideoExporter.composition`), so the look is the
/// only difference between the two. Each frame then goes through the photo
/// pipeline (`AdjustmentRenderer.render`) in the photo working space
/// (`RenderEngine.workingColorSpace`, half float), as a photo that is not
/// RAW would (R7: a LUT looks on a video as it does on a photo).
public struct VideoLookRenderer: Sendable {
    public let renderer: AdjustmentRenderer

    public init(lookTables: LookTableStore?) {
        renderer = AdjustmentRenderer(lookTables: lookTables)
    }

    /// The one context every frame is finished with: Metal, the photo
    /// working space and format. Core Image contexts are safe to share
    /// between threads; intermediates are not cached, as for previews.
    static let context: CIContext = {
        let options: [CIContextOption: Any] = [
            .workingColorSpace: RenderEngine.workingColorSpace,
            .workingFormat: CIFormat.RGBAh,
            .cacheIntermediates: false,
            .name: "video-look",
        ]
        if let device = MTLCreateSystemDefaultDevice() { return CIContext(mtlDevice: device, options: options) }
        return CIContext(options: options)
    }()

    /// `asset`'s picture, upright, converted to Rec. 709 SDR, with `look`
    /// (nil: none, the picture Show Original shows, design §10.4), at the
    /// frame times of its first video track (variable frame rates kept).
    public func composition(for asset: AVAsset, look: Adjustments?) async throws -> AVMutableVideoComposition {
        let renderer = self.renderer
        let context = Self.context
        let composition = try await AVMutableVideoComposition.videoComposition(with: asset) { request in
            let source = request.sourceImage
            guard let look else { return request.finish(with: source, context: context) }
            let rendered = renderer.render(look, to: source, context: RenderContext()).cropped(to: source.extent)
            request.finish(with: rendered, context: context)
        }
        composition.colorPrimaries = AVVideoColorPrimaries_ITU_R_709_2
        composition.colorTransferFunction = AVVideoTransferFunction_ITU_R_709_2
        composition.colorYCbCrMatrix = AVVideoYCbCrMatrix_ITU_R_709_2
        if let track = try await asset.loadTracks(withMediaType: .video).first {
            composition.sourceTrackIDForFrameTiming = track.trackID
        }
        return composition
    }

    /// One frame of `asset` at `time` (exactly, not the nearest keyframe)
    /// through `composition`, upright, no larger than `longEdge` pixels.
    public static func frame(of asset: AVAsset, at time: CMTime, composition: AVVideoComposition?,
                             longEdge: Int? = nil) async throws -> CGImage {
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.videoComposition = composition
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        if let longEdge { generator.maximumSize = CGSize(width: longEdge, height: longEdge) }
        return try await generator.image(at: time).image
    }
}
