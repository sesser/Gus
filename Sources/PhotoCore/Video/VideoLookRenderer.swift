import AVFoundation
import CoreImage

/// Renders a video's look on its frames (issue #369; status.md, "Spike
/// question"): one `AVVideoComposition` that the loupe's player, the export's
/// reader and single frames all use, so what plays is what is exported (R13,
/// AC7) to 8-bit rounding.
///
/// Each frame is converted to Rec. 709 SDR as a look-less export converts it
/// (`VideoExporter.composition`), so the look is the only difference between
/// the two, then goes through the photo pipeline (`AdjustmentRenderer.render`)
/// in the photo working space (`RenderEngine.workingColorSpace`, half float),
/// as a photo that is not RAW would (R7: a LUT looks on a video as it does on
/// a photo):
/// - An HDR source (HLG, PQ) goes through `VideoFrameCompositor`, which
///   converts every frame the same way (issue #373) and renders the look as
///   the frame's `finish`.
/// - An SDR source with a look goes through a Core Image composition with
///   Rec. 709 color properties, which AVFoundation reads and writes without
///   a conversion.
public struct VideoLookRenderer: Sendable {
    public let renderer: AdjustmentRenderer

    public init(lookTables: LookTableStore?) {
        renderer = AdjustmentRenderer(lookTables: lookTables)
    }

    /// `asset`'s picture, upright, converted to Rec. 709 SDR, with `look`
    /// (nil: none, the picture Show Original shows, design §10.4, which is
    /// the look-less export's), at the frame times of its first video track
    /// (variable frame rates kept).
    public func composition(for asset: AVAsset, look: Adjustments?) async throws -> AVMutableVideoComposition {
        guard let track = try await asset.loadTracks(withMediaType: .video).first else {
            throw VideoExporter.Failure.noVideoTrack
        }
        guard let look else { return try await VideoExporter.composition(for: asset, track: track) }
        let renderer = self.renderer
        let composition: AVMutableVideoComposition
        if try await VideoFrameCompositor.isHDR(track) {
            composition = try await VideoFrameCompositor.composition(for: asset, track: track) { frame in
                renderer.render(look, to: frame, context: RenderContext())
            }
        } else {
            let context = VideoFrameCompositor.context
            composition = try await AVMutableVideoComposition.videoComposition(with: asset) { request in
                let source = request.sourceImage
                let rendered = renderer.render(look, to: source, context: RenderContext()).cropped(to: source.extent)
                request.finish(with: rendered, context: context)
            }
            composition.colorPrimaries = AVVideoColorPrimaries_ITU_R_709_2
            composition.colorTransferFunction = AVVideoTransferFunction_ITU_R_709_2
            composition.colorYCbCrMatrix = AVVideoYCbCrMatrix_ITU_R_709_2
            composition.sourceTrackIDForFrameTiming = track.trackID
        }
        try await VideoExporter.fillRenderSize(of: composition, track: track)
        return composition
    }

    /// One frame of `asset` at `time` (exactly, not the nearest keyframe)
    /// through `composition`, upright, no larger than `longEdge` pixels, made
    /// smaller after the look (`VideoFrames.limit`).
    public static func frame(of asset: AVAsset, at time: CMTime, composition: AVVideoComposition?,
                             longEdge: Int? = nil) async throws -> CGImage {
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        let shrink = VideoFrames.limit(generator, composition: composition, longEdge: longEdge)
        let image = try await generator.image(at: time).image
        guard let shrink else { return image }
        return try VideoFrames.smaller(image, longEdge: shrink)
    }
}
