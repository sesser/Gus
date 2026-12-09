import AVFoundation
import CoreGraphics
import Foundation

/// Still frames from videos, for thumbnails and previews.
public enum VideoFrames {
    public enum Failure: Error {
        case noFrame(URL)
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
    /// A composition that renders in `VideoFrameCompositor` is made to render
    /// at the poster's size itself (`fit`), after the look: the image
    /// generator's own shrinking garbles that compositor's frames below about
    /// 150 pixels (#373, code review C1).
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
        if let composition {
            if let longEdge { VideoFrameCompositor.fit(composition, longEdge: longEdge) }
            generator.videoComposition = composition
        }
        if let longEdge {
            generator.maximumSize = CGSize(width: longEdge, height: longEdge)
        }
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
        do {
            return try await generator.image(at: time).image
        } catch {
            throw Failure.noFrame(url)
        }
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
