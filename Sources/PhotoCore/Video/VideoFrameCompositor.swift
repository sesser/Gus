import AVFoundation
import CoreImage
import Metal
import os
import VideoToolbox

/// Converts video frames to Rec. 709 SDR the same way for every reading of a
/// clip: a sequential read (export), a read started anywhere (a trimmed
/// export), a single frame (posters) and the player (issue #373).
///
/// AVFoundation's own conversion, in a composition with Rec. 709 color
/// properties, gives the first frame of every read a brighter picture than
/// the rest, and no setting turns that off (spike `hdr-video-sdr`, on its
/// branch `docs/spike-hdr-video-sdr`). So the composition this builds has no
/// color properties, and this compositor says it takes HDR frames: AVFoundation
/// then hands it every frame as decoded and converts nothing. HLG and PQ
/// frames are converted here by one VideoToolbox pixel transfer per frame,
/// the conversion AVFoundation used for every frame but the first (within 2
/// levels of it), into half float, so later work on a frame does not start
/// from 8 bits. Other frames go to Core Image as they are.
///
/// Each frame is turned upright, passed to its instruction's `finish` (where
/// issue #369 renders a look), made smaller for a poster (`fit`), and
/// written as 8-bit BGRA tagged Rec. 709.
final class VideoFrameCompositor: NSObject, AVVideoCompositing {
    enum Failure: Error {
        /// The request has no instruction of ours.
        case noSourceFrame
        /// The render context gave no buffer to draw into.
        case noOutputBuffer
        /// VideoToolbox could not convert the frame; its status.
        case conversion(OSStatus)
    }

    /// The decoder's own formats where it can (iPhone HEVC is 10-bit 4:2:0,
    /// ProRes 4:2:2 or 4:4:4), so no frame is converted before it gets here.
    let sourcePixelBufferAttributes: [String: any Sendable]? = [
        kCVPixelBufferPixelFormatTypeKey as String: [
            kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
            kCVPixelFormatType_420YpCbCr8BiPlanarFullRange, kCVPixelFormatType_422YpCbCr10BiPlanarVideoRange,
            kCVPixelFormatType_444YpCbCr10BiPlanarVideoRange, kCVPixelFormatType_64RGBAHalf,
            kCVPixelFormatType_32BGRA,
        ],
        kCVPixelBufferMetalCompatibilityKey as String: true,
    ]
    let requiredPixelBufferAttributesForRenderContext: [String: any Sendable] = [
        kCVPixelBufferPixelFormatTypeKey as String: [kCVPixelFormatType_32BGRA],
        kCVPixelBufferMetalCompatibilityKey as String: true,
    ]
    let supportsWideColorSourceFrames = true
    let supportsHDRSourceFrames = true

    /// The transfer session and the pool its half-float frames come from.
    /// AVFoundation makes one compositor per reader, generator or player
    /// item and may ask it for frames from more than one thread; a session
    /// converts one frame at a time, so it is used under this lock only. The
    /// state is not `Sendable` (VideoToolbox and CoreVideo objects), hence
    /// the unchecked lock; nothing else touches it.
    private let conversion = OSAllocatedUnfairLock(uncheckedState: Conversion())

    fileprivate struct Conversion {
        var session: VTPixelTransferSession?
        var pool: CVPixelBufferPool?
        var poolSize = CGSize.zero
    }

    /// The one context frames are drawn with: Metal, the photo working space
    /// and format (`RenderEngine`). Core Image contexts are safe to share
    /// between threads; each frame is drawn once, so nothing is cached.
    static let context: CIContext = {
        let options: [CIContextOption: Any] = [
            .workingColorSpace: RenderEngine.workingColorSpace,
            .workingFormat: CIFormat.RGBAh,
            .cacheIntermediates: false,
            .name: "video-frames",
        ]
        if let device = MTLCreateSystemDefaultDevice() { return CIContext(mtlDevice: device, options: options) }
        return CIContext(options: options)
    }()

    /// Rec. 709 as CoreVideo reads it from a buffer's tags, so an SDR frame
    /// drawn into it comes out with the values it came in with.
    static let rec709: CGColorSpace = {
        CVImageBufferCreateColorSpaceFromAttachments(rec709Tags)?.takeRetainedValue()
            ?? CGColorSpace(name: CGColorSpace.itur_709)!
    }()

    private static var rec709Tags: CFDictionary {
        [
            kCVImageBufferColorPrimariesKey: kCVImageBufferColorPrimaries_ITU_R_709_2,
            kCVImageBufferTransferFunctionKey: kCVImageBufferTransferFunction_ITU_R_709_2,
            kCVImageBufferYCbCrMatrixKey: kCVImageBufferYCbCrMatrix_ITU_R_709_2,
        ] as CFDictionary
    }

    // MARK: Compositions

    /// Whether `track` holds HDR video (HLG, PQ, an iPhone's Dolby Vision on HLG).
    static func isHDR(_ track: AVAssetTrack) async throws -> Bool {
        try await track.load(.mediaCharacteristics).contains(.containsHDRVideo)
    }

    /// `asset`'s picture from `track`, upright, in Rec. 709 SDR, at the
    /// track's own frame times (variable frame rates kept), each frame
    /// passed through `finish` once upright. The composition's color
    /// properties stay nil: with any set, AVFoundation converts the frames
    /// before they get here, first-frame jump included.
    static func composition(for asset: AVAsset, track: AVAssetTrack,
                            finish: VideoFrameInstruction.Finish? = nil) async throws -> AVMutableVideoComposition {
        let composition = try await AVMutableVideoComposition.videoComposition(withPropertiesOf: asset)
        let instructions = composition.instructions
        // AVFoundation's instructions place the track upright in `renderSize`
        // (preferred transform, aperture); this keeps their transform.
        var transform = CGAffineTransform.identity
        let start = instructions.first?.timeRange.start ?? .zero
        let layer = (instructions.first as? AVVideoCompositionInstruction)?.layerInstructions
            .first { $0.trackID == track.trackID }
        if let layer {
            var end = CGAffineTransform.identity
            var range = CMTimeRange.zero
            _ = layer.getTransformRamp(for: start, start: &transform, end: &end, timeRange: &range)
        } else {
            transform = try await track.load(.preferredTransform)
        }
        var range = CMTimeRange(start: start, end: instructions.last?.timeRange.end ?? .zero)
        if instructions.isEmpty {
            range = CMTimeRange(start: .zero, duration: try await asset.load(.duration))
        }
        composition.customVideoCompositorClass = VideoFrameCompositor.self
        composition.instructions = [VideoFrameInstruction(timeRange: range, trackID: track.trackID,
                                                          transform: transform, finish: finish)]
        composition.sourceTrackIDForFrameTiming = track.trackID
        composition.colorPrimaries = nil
        composition.colorTransferFunction = nil
        composition.colorYCbCrMatrix = nil
        return composition
    }

    /// Makes `composition` (one of `composition(for:track:finish:)`'s) render
    /// no larger than `longEdge` pixels, for a poster: the frame is turned
    /// upright and finished (a look) at full size, then made smaller here
    /// with Lanczos, so a small poster shows the look a full-size frame has
    /// (a look's Clarity or Dehaze measures the frame it is given). Leaving it
    /// to `AVAssetImageGenerator.maximumSize` gave tiles of cyan and white
    /// once the short side was below about 150 pixels (code review C1), and
    /// rendered the full frame for every thumbnail.
    static func fit(_ composition: AVMutableVideoComposition, longEdge: Int) {
        let size = composition.renderSize
        let scale = Double(longEdge) / max(size.width, size.height)
        guard scale < 1, size.width >= 1, size.height >= 1,
              let instructions = composition.instructions as? [VideoFrameInstruction] else { return }
        let target = CGSize(width: max(1, (size.width * scale).rounded()), height: max(1, (size.height * scale).rounded()))
        let outputScale = CGSize(width: target.width / size.width, height: target.height / size.height)
        composition.renderSize = target
        composition.instructions = instructions.map { $0.scaled(by: outputScale) }
    }

    // MARK: AVVideoCompositing

    func renderContextChanged(_ newRenderContext: AVVideoCompositionRenderContext) {}

    /// Every request is finished before `startRequest` returns, so none is
    /// ever pending.
    func cancelAllPendingVideoCompositionRequests() {}

    func startRequest(_ request: AVAsynchronousVideoCompositionRequest) {
        guard let instruction = request.videoCompositionInstruction as? VideoFrameInstruction else {
            request.finish(with: Failure.noSourceFrame)
            return
        }
        let context = request.renderContext
        guard let target = context.newPixelBuffer() else {
            request.finish(with: Failure.noOutputBuffer)
            return
        }
        let bounds = CGRect(origin: .zero, size: context.size)
        // The upright frame at full size: the render size before `fit`.
        let scale = instruction.outputScale
        let full = CGRect(x: 0, y: 0, width: bounds.width / scale.width, height: bounds.height / scale.height)
        var image: CIImage
        if let source = request.sourceFrame(byTrackID: instruction.trackID) {
            do {
                image = try upright(standardDynamicRange(source), instruction: instruction, context: context,
                                    height: full.height)
            } catch {
                request.finish(with: error)
                return
            }
        } else {
            // The track has no frame here (an empty edit): black, as
            // AVFoundation's own compositor draws (code review C2).
            image = CIImage(color: .black).cropped(to: full)
        }
        // Every frame is finished, an empty edit's black too (a look that
        // lifts black shows there as on the export's other frames), and at
        // full size, so a poster made smaller by `fit` shows the look a
        // full-size frame has (issue #369).
        if let finish = instruction.finish {
            image = finish(image).cropped(to: full)
        }
        if full.size != bounds.size {
            // Edge pixels repeated, so the filter doesn't darken the border.
            image = image.clampedToExtent()
                .applyingFilter("CILanczosScaleTransform", parameters: [
                    kCIInputScaleKey: scale.height, kCIInputAspectRatioKey: scale.width / scale.height,
                ])
                .cropped(to: bounds)
        }
        Self.context.render(image, to: target, bounds: bounds, colorSpace: Self.rec709)
        CVBufferSetAttachments(target, Self.rec709Tags, .shouldPropagate)
        request.finish(withComposedVideoFrame: target)
    }

    /// `image` (a source frame) turned upright to fill the full-size frame,
    /// `height` pixels high (the render size before `fit`), cropped to it.
    private func upright(_ image: CIImage, instruction: VideoFrameInstruction,
                         context: AVVideoCompositionRenderContext, height: CGFloat) -> CIImage {
        let scale = instruction.outputScale
        // AVFoundation's transforms have a top-left origin, Core Image's a bottom-left one.
        let flipIn = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: image.extent.height)
        let flipOut = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: height)
        let upright = image.transformed(by: flipIn.concatenating(instruction.transform)
            .concatenating(context.renderTransform).concatenating(flipOut))
        guard scale != CGSize(width: 1, height: 1) else { return upright }
        return upright.cropped(to: CGRect(x: 0, y: 0, width: context.size.width / scale.width, height: height))
    }

    /// An HLG or PQ frame converted to Rec. 709 by VideoToolbox; any other
    /// frame as it is (Core Image reads its tags).
    private func standardDynamicRange(_ source: CVPixelBuffer) throws -> CIImage {
        let function = CVBufferCopyAttachment(source, kCVImageBufferTransferFunctionKey, nil) as? String
        guard function == kCVImageBufferTransferFunction_ITU_R_2100_HLG as String
            || function == kCVImageBufferTransferFunction_SMPTE_ST_2084_PQ as String else {
            return CIImage(cvPixelBuffer: source)
        }
        let converted = try conversion.withLockUnchecked { state -> CVPixelBuffer in
            try state.convert(source)
        }
        return CIImage(cvPixelBuffer: converted)
    }
}

extension VideoFrameCompositor.Conversion {
    /// `source` in Rec. 709, half float, in a buffer from the pool.
    fileprivate mutating func convert(_ source: CVPixelBuffer) throws -> CVPixelBuffer {
        if session == nil {
            var created: VTPixelTransferSession?
            let status = VTPixelTransferSessionCreate(allocator: nil, pixelTransferSessionOut: &created)
            guard status == noErr, let created else { throw VideoFrameCompositor.Failure.conversion(status) }
            VTSessionSetProperty(created, key: kVTPixelTransferPropertyKey_DestinationColorPrimaries,
                                 value: kCVImageBufferColorPrimaries_ITU_R_709_2)
            VTSessionSetProperty(created, key: kVTPixelTransferPropertyKey_DestinationTransferFunction,
                                 value: kCVImageBufferTransferFunction_ITU_R_709_2)
            VTSessionSetProperty(created, key: kVTPixelTransferPropertyKey_DestinationYCbCrMatrix,
                                 value: kCVImageBufferYCbCrMatrix_ITU_R_709_2)
            session = created
        }
        let size = CGSize(width: CVPixelBufferGetWidth(source), height: CVPixelBufferGetHeight(source))
        if pool == nil || poolSize != size {
            let attributes: [CFString: Any] = [
                kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_64RGBAHalf,
                kCVPixelBufferWidthKey: Int(size.width), kCVPixelBufferHeightKey: Int(size.height),
                kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary,
                kCVPixelBufferMetalCompatibilityKey: true,
            ]
            var created: CVPixelBufferPool?
            let status = CVPixelBufferPoolCreate(nil, nil, attributes as CFDictionary, &created)
            guard status == kCVReturnSuccess, let created else { throw VideoFrameCompositor.Failure.conversion(status) }
            pool = created
            poolSize = size
        }
        var buffer: CVPixelBuffer?
        let created = CVPixelBufferPoolCreatePixelBuffer(nil, pool!, &buffer)
        guard created == kCVReturnSuccess, let buffer, let session else {
            throw VideoFrameCompositor.Failure.conversion(created)
        }
        let status = VTPixelTransferSessionTransferImage(session, from: source, to: buffer)
        guard status == noErr else { throw VideoFrameCompositor.Failure.conversion(status) }
        return buffer
    }
}

/// What the compositor needs for one composition, which reaches it only
/// through its instruction (AVFoundation creates the compositor): the
/// track, the transform that turns its frames upright, and what is done to
/// each upright frame.
final class VideoFrameInstruction: NSObject, AVVideoCompositionInstructionProtocol {
    /// Work on each upright SDR frame at full size (extended linear Rec. 2020,
    /// the photo working space), an empty edit's black included: its result
    /// is drawn, cropped to the frame, then made smaller for a poster.
    /// Issue #369 renders a look here.
    typealias Finish = @Sendable (CIImage) -> CIImage

    let timeRange: CMTimeRange
    let enablePostProcessing = false
    let containsTweening = false
    let passthroughTrackID = kCMPersistentTrackID_Invalid
    let trackID: CMPersistentTrackID
    /// The source frame to the upright render rectangle, top-left origin.
    let transform: CGAffineTransform
    let finish: Finish?
    /// The render size against the upright frame's (`fit`); 1 by 1: full size.
    let outputScale: CGSize

    var requiredSourceTrackIDs: [NSValue]? { [NSNumber(value: trackID)] }

    init(timeRange: CMTimeRange, trackID: CMPersistentTrackID, transform: CGAffineTransform, finish: Finish?,
         outputScale: CGSize = CGSize(width: 1, height: 1)) {
        self.timeRange = timeRange
        self.trackID = trackID
        self.transform = transform
        self.finish = finish
        self.outputScale = outputScale
    }

    /// This instruction rendering at `outputScale` of the upright frame.
    func scaled(by outputScale: CGSize) -> VideoFrameInstruction {
        VideoFrameInstruction(timeRange: timeRange, trackID: trackID, transform: transform, finish: finish,
                              outputScale: outputScale)
    }
}
