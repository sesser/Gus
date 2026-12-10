import AVFoundation
import CoreGraphics
import CoreImage
import Foundation

/// Still frames from videos, for thumbnails and previews.
public enum VideoFrames {
    public enum Failure: Error {
        case noFrame(URL)
        /// Core Image could not make the frame smaller.
        case notScaled
    }

    /// A representative frame (one second in, or a tenth of the way through a
    /// shorter clip), upright, no larger than `longEdge` pixels. With a trim,
    /// the same rule inside the trimmed range (video-editing-export design §6).
    ///
    /// The frame is the one export writes and the loupe shows:
    /// - Through `looks`, the look's composition (issue #369, R14): in SDR,
    ///   with `look` (nil: none, the SDR original Show Original shows).
    /// - Otherwise an HDR clip's frame is in SDR as its export has it, through
    ///   the export's composition (issue #373).
    /// - Otherwise, an SDR clip with no look, the frame as decoded.
    ///
    /// With a composition, the frame is made smaller after the look, so a
    /// small poster shows the look the full-size frame has (`limit`).
    public static func poster(of url: URL, longEdge: Int?, trim: VideoTrim? = nil,
                              through looks: VideoLookRenderer? = nil, look: Adjustments? = nil) async throws -> CGImage {
        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        var composition: AVMutableVideoComposition?
        if let looks {
            composition = try await looks.composition(for: asset, look: look)
        } else if let track = try await asset.loadTracks(withMediaType: .video).first,
                  try await VideoFrameCompositor.isHDR(track) {
            composition = try await VideoExporter.composition(for: asset, track: track)
        }
        let shrink = limit(generator, composition: composition, longEdge: longEdge)
        // Any nearby frame will do; exact seeking decodes from the previous keyframe.
        generator.requestedTimeToleranceBefore = CMTime(seconds: 1, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 1, preferredTimescale: 600)
        let duration = try await asset.load(.duration)
        var time = posterTime(in: CMTimeRange(start: .zero, duration: duration))
        if let trim, duration.isNumeric {
            let range = trim.range(in: duration)
            time = posterTime(in: range)
            // Never a frame from outside the range.
            generator.requestedTimeToleranceBefore = min(time - range.start, generator.requestedTimeToleranceBefore)
            generator.requestedTimeToleranceAfter = min(max(.zero, range.end - time - CMTime(value: 1, timescale: 600)),
                                                        generator.requestedTimeToleranceAfter)
        }
        let image: CGImage
        do {
            image = try await generator.image(at: time).image
        } catch {
            throw Failure.noFrame(url)
        }
        guard let shrink else { return image }
        return try smaller(image, longEdge: shrink)
    }

    /// Sets `generator` to give frames through `composition`, no larger than
    /// `longEdge` pixels, with the composition's work on a frame (a look) done
    /// at full size: a look's Clarity, Dehaze, Shadows and Highlights measure
    /// the frame they are given, so a look rendered on a shrunk frame differs
    /// from the full-size one (issue #369). Returns the long edge the caller
    /// still has to make the image (`smaller`), or nil.
    ///
    /// - No composition (frames as decoded): the generator shrinks them.
    /// - A `VideoFrameCompositor` composition: a copy renders at that size
    ///   itself (`VideoFrameCompositor.fit`), after the look. The generator's
    ///   own shrinking garbles that compositor's frames below about 150
    ///   pixels (#373, code review C1).
    /// - Any other composition (an SDR look's Core Image handler, which the
    ///   generator would hand a shrunk frame): rendered at full size, to be
    ///   made smaller after.
    static func limit(_ generator: AVAssetImageGenerator, composition: AVVideoComposition?, longEdge: Int?) -> Int? {
        generator.videoComposition = composition
        guard let longEdge else { return nil }
        if let composition {
            guard composition.customVideoCompositorClass == VideoFrameCompositor.self,
                  let fitted = composition.mutableCopy() as? AVMutableVideoComposition else { return longEdge }
            VideoFrameCompositor.fit(fitted, longEdge: longEdge)
            generator.videoComposition = fitted
        }
        generator.maximumSize = CGSize(width: longEdge, height: longEdge)
        return nil
    }

    /// `image` no larger than `longEdge` pixels, made smaller as
    /// `VideoFrameCompositor.fit` does: Lanczos in the photo working space,
    /// edge pixels repeated so the border doesn't darken.
    static func smaller(_ image: CGImage, longEdge: Int) throws -> CGImage {
        let width = Double(image.width), height = Double(image.height)
        let scale = Double(longEdge) / max(width, height)
        guard scale < 1 else { return image }
        let target = CGRect(x: 0, y: 0, width: max(1, (width * scale).rounded()), height: max(1, (height * scale).rounded()))
        let scaleX = target.width / width, scaleY = target.height / height
        let space = image.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)!
        let output = CIImage(cgImage: image).clampedToExtent()
            .applyingFilter("CILanczosScaleTransform", parameters: [
                kCIInputScaleKey: scaleY, kCIInputAspectRatioKey: scaleX / scaleY,
            ])
            .cropped(to: target)
        guard let scaled = VideoFrameCompositor.context.createCGImage(output, from: target, format: .RGBA8,
                                                                      colorSpace: space) else { throw Failure.notScaled }
        return scaled
    }

    /// One second into `range`, or a tenth of the way through a shorter one.
    static func posterTime(in range: CMTimeRange) -> CMTime {
        let seconds = range.duration.seconds
        let offset = seconds.isFinite ? min(1, max(0, seconds * 0.1)) : 0
        return range.start + CMTime(seconds: offset, preferredTimescale: 600)
    }

    /// Whether the clip at `url` holds HDR video (HLG, PQ, Dolby Vision, as an
    /// iPhone records by default): the Export sheet says it is written in
    /// SDR (issue #368, R23). False when it can't be read.
    public static func isHDR(_ url: URL) async -> Bool {
        let asset = AVURLAsset(url: url)
        let tracks = try? await asset.loadTracks(withMediaCharacteristic: .containsHDRVideo)
        return !(tracks?.isEmpty ?? true)
    }
}
