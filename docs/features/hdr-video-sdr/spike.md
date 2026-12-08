Issue: #374 · Complexity: Spike

# Spike: convert HDR video to SDR the same way everywhere

Status: Done (2026-12-08), with one check only the owner's eye can make (see
"By eye"). If that check picks the brighter conversion, the choice of
conversion reopens; the mechanism below stands either way.

Owner: swift-macos-engineer. Branch `docs/spike-hdr-video-sdr`. Time box: 40
tool calls; 33 used on experiments, 36 in all. Measured on an M4 Pro, macOS
27.2.1, Swift 6.4.2, on the owner's nine iPhone clips in
`~/gus-video-qa/shoot/iphone` (all HEVC Main 10, HLG, Dolby Vision profile
8.4; 1080p and 4K, 24 to 120 fps, four of them rotated), read only.

## Question

How should the app convert HDR video to SDR so that one frame comes out the
same in the paused loupe, playback, posters and export, with no first-frame
jump? Which conversion looks right beside QuickTime Player for iPhone HDR,
Dolby Vision included?

## Answer in short

1. **Mechanism (measured, settled).** One `AVVideoComposition` with a
   **custom compositor** and **no color properties**. The compositor says it
   supports HDR source frames, so AVFoundation hands it every frame as
   decoded (10-bit HLG, untouched) and converts nothing. The compositor
   converts to Rec. 709 itself, renders the look, and tags its output
   Rec. 709. The same composition object goes on the loupe's `AVPlayerItem`,
   the export's `AVAssetReaderVideoCompositionOutput` and the
   `AVAssetImageGenerator` for posters and single frames, as `bf824e3`
   already does. All of them then give the same pixels: difference 0 at
   every frame tried.
2. **Conversion (recommended).** A `VTPixelTransferSession` from the decoded
   frame to Rec. 709, into a half-float buffer, inside the compositor. It is
   the conversion slice 1's export already uses for every frame after its
   first (within 2 levels of 255), so shipped exports keep their look and
   lose only the bright first frame.
3. **Not settled by measurement.** Whether that conversion or AVFoundation's
   brighter one (today's first frame) looks right beside QuickTime Player.
   The owner can judge it with files that already exist (see "By eye"). No
   way was found to reproduce the brighter one for every frame.

## What was tried

A throwaway probe (`probe.swift`, Swift with AVFoundation, Core Image,
VideoToolbox; scratchpad, not committed) and an experiment in a scratch copy
of `feature/video-looks` (`bf824e3`): the compositor below put into
`VideoLookRenderer.composition` and `VideoExporter`, the video suites run,
three real clips exported.

Differences are 8-bit levels between two frames averaged over a 48 by 48
grid of blocks: mean (signed) and largest.

### 1. Where the two conversions come from

`avf` is slice 1's export composition (`videoComposition(withPropertiesOf:)`
with Rec. 709 color properties). IMG_0629, 1080p60:

| Reading | Result |
|---|---|
| Sequential read, frame 0 against the generator's single frame | mean -0.4, max 2 |
| Sequential read, frames 1, 2, 30, 60 against the generator | mean -30, max 61 to 63 |
| A read started at frame 30: its first frame against the sequential read's frame 30 | mean +30, max 60 |
| Player paused after a seek (frame time checked), against the generator | darker by 30 in seven of eight readings, equal in one |
| Player playing 1.5 s, 61 frames compared with the sequential read | largest difference 62 (which frames was not recorded) |

So the first frame out of any composition read is converted one way
(**A**, brighter) and every later frame another way (**B**, darker). The
paused player is not stable either: `status.md` on `feature/video-looks`
says the player gives the generator's values; with the frame's time checked
it mostly gives B.

The darker conversion B is VideoToolbox's ordinary pixel transfer:

| Candidate, against B, same frame | IMG_0629 | IMG_0634 | IMG_0628 (4K) |
|---|---|---|---|
| `VTPixelTransferSession` to Rec. 709 (**V**) | mean +0.4, max 2 | mean +0.4, max 1 | mean +0.4, max 2 |
| `AVAssetReaderTrackOutput` asked for Rec. 709 | mean +0.4, max 2 | (rotated, not compared) | mean +0.4, max 2 |

The reader's track output asked for Rec. 709 has no first-frame jump (first
frame of a read started at frame 30 equals the sequential read's, max 0). The
jump belongs to compositions with Rec. 709 color properties only.

A is 19 to 30 levels brighter than V on average across the nine clips
(largest block difference 44 to 60).

### 2. A setting that turns the jump off: none found

- `AVPlayerItem.appliesPerFrameHDRDisplayMetadata = false`: no change. The
  reader outputs and the image generator have no such property.
- A custom compositor on a composition that keeps its Rec. 709 color
  properties: no help. Even with `supportsHDRSourceFrames` true the source
  frames arrive already converted (tagged Rec. 709), with the jump in them.
- Decoded frames carry `DolbyVisionRPUData` and `AmbientViewingEnvironment`
  attachments. The VideoToolbox transfer gives the same picture with them
  removed (both within 3 levels of B, means 0.3 and 0.4), so they do not
  explain A against B.

### 3. The mechanism that works

Composition color properties left nil, custom compositor with
`supportsHDRSourceFrames` and `supportsWideColorSourceFrames` true. The
compositor then receives `x420` buffers tagged ITU_R_2020 and
ITU_R_2100_HLG (Core Image reads a content headroom of 4.93 and values up
to 10.5 in linear Rec. 2020). With the VideoToolbox transfer inside it,
IMG_0629 (1080p60) and IMG_0633 (4K60):

| Reading | Result |
|---|---|
| Sequential read, frames 0, 1, 2, 30, 60 against the generator | max 0 |
| A read started at frame 30, first frame, against the sequential read | max 0 |
| Player paused after a seek, frames 0 and 30, against the generator | max 0 |
| Player playing 1.5 s (61 frames compared of 83 to 84 delivered, 4K60 included) against the sequential read | max 0 |
| A 512-pixel poster frame (`maximumSize`) against the full frame | mean within 0.1 (the generator renders full size and scales after) |

In the scratch copy of the real code (compositor in
`VideoLookRenderer.composition`, `VideoExporter` using it with and without a
look), `swift test --filter "VideoLook|VideoExport|VideoFrames|VideoPoster|VideoTrim"`:
51 tests, two reported, both as expected:

- `anHDRClipWithALookExportsAsTheLoupeShowsIt`: "Known issue was not
  recorded". The export now matches the loupe within its 4 levels, so the
  `withKnownIssue` comes off.
- `theOriginalOfAnHDRClipIsItsSDRExport`: fails. It compares the look
  composition with slice 1's `VideoExporter.composition`, which this change
  deletes; the test needs rewriting against a decoded frame of the export.

Every other video test passed unchanged (SDR match, orientation, frame
times, posters, trims, slice 1's export suite).

SDR sources have no jump (today's first and later frames differ by 0). Sent
through the compositor anyway, against today's composition, on two natural
H.264 clips and a saturated test pattern:

| How the compositor reads an SDR frame | Natural clips | Test pattern |
|---|---|---|
| VideoToolbox transfer to 8-bit BGRA | max 0 | max 0 |
| Core Image reads the buffer directly (what the experiment does) | mean +0.2 to +0.3, max 1 to 3 | mean +0.2, max 10 |
| VideoToolbox transfer to half float | mean +0.6 to +1.0, max 1 to 3 | mean +0.6, max 8 |

So an SDR picture through the compositor is today's to within about a level
on real footage (rounding, and colors outside the legal range on the
pattern), but not bit for bit unless it takes the 8-bit transfer.

Real exports, average luma of frames 0, 1, 2, 3, 30, 60 (ffmpeg
`signalstats`):

| Clip | Shipped export (`~/gus-video-qa/out`) | Export through the compositor |
|---|---|---|
| IMG_0634 | 113.1, 91.8, 91.8, 91.9, 92.3, 92.7 | 91.8, 91.9, 91.8, 91.9, 92.5, 92.7 |
| IMG_0629 | 156.9, 131.1, 131.0, 131.3, 132.5, 132.9 | 130.9, 131.4, 131.3, 131.4, 132.8, 132.7 |
| IMG_0628 | 145.2, 121.9, 121.7, 122.1, 122.0, 124.3 | 121.4, 121.8, 121.7, 121.8, 121.9, 124.1 |

The first column is bug #373 in the owner's own exports: frame 0 is 21 to 26
luma levels above the rest. Through the compositor frame 0 matches the rest,
and the rest is the shipped picture (within 0.3). The exported file is
tagged bt709 for primaries, transfer and matrix, as before.

### 4. Other conversions tried

Against A and B on IMG_0629 (daylight) and IMG_0634 (indoor); "clipped" is
the share of pixels with a channel at 254 or more on IMG_0629.

| Conversion | Against A | Against B | Clipped | Verdict |
|---|---|---|---|---|
| A, AVFoundation first frame | 0 | +25 to +31 | 0.3% | not reproducible per frame |
| B and V, VideoToolbox transfer | -25 to -31 | 0 | 1.9% | **recommended** |
| `CIToneMapHeadroom`, target headroom 1.0 (what `status.md` proposed) | +2 to +12 | +27 to +43 | 54% | blown out; unusable as given |
| `CIImageOption.toneMapHDRtoSDR` on the pixel buffer | -42 to -47 | -16 to -17 | 1.3% | no effect: identical to no tone mapping |
| No tone mapping (Core Image's HLG reading, clipped at 1.0) | -42 to -47 | -16 to -17 | 1.3% | dull |
| HLG signal read as SDR Rec. 2020 | -13 to -16 | +9 to +18 | 1.9% | neither |
| Core Graphics tone mapping, default and reference white (same result) | -22 to -28 | -3 to +8 | 7.5% | close to B, clips more |
| Core Graphics ITU recommended (also with the legacy option) | -42 to -47 | -17 | 1.3% | dull |
| Core Graphics ITU, 100 nit HLG OOTF | -34 to -40 | -9 | 1.7% | darker than B |

Nothing matched A. The nearest by mean, `CIToneMapHeadroom`, is blown out
(largest block difference 59 to 64); the next, the SDR reading of the HLG
signal, is 13 to 16 levels darker.

### 5. Speed at 4K

Frames per second through `AVAssetReader` to 8-bit 4:2:0, no encode.
IMG_0633 is 4K60, IMG_0628 4K24, both 10-bit HEVC.

Probe (conversion only):

| Path | IMG_0628 | IMG_0633 |
|---|---|---|
| Decode only (track output) | 269 | 284 |
| Slice 1's composition | 167 | 164 |
| Compositor, VideoToolbox transfer to 8-bit BGRA | 254 | 298 |
| Compositor, VideoToolbox transfer to half float | 148 | 195 |

Real code in the scratch copy (compositor with a half-float transfer, then
`AdjustmentRenderer.render`):

| Look | IMG_0628 | IMG_0633 |
|---|---|---|
| None | 308 | 203 |
| Color (Exposure, relative white balance, Saturation) | 316 | 249 |
| Color plus Clarity and Dehaze | 46 | 48 |

Whole exports through the compositor, H.264 at original size, encode
included: IMG_0628 (4K24, 525 frames) 9.0 s, 58 fps; IMG_0629 (1080p60, 1111
frames) 5.0 s; IMG_0634 (1080p30, 211 frames) 1.2 s.

The player delivered 83 distinct frames in the first 1.5 s of the 4K60 clip
(start-up included), all equal to the export's. So the conversion costs
nothing that matters: 4K plays above real time with any color look; a look
with Clarity and Dehaze holds 24 and 30 fps and drops frames at 60, which
design §10.4 allows. The look's own cost is as `status.md` measured;
Shadows and Highlights were not re-measured here.

### 6. ffmpeg (slice 4, #371)

Frames read through the same composition, written raw (NV12) to ffmpeg's
standard input, 61 frames of IMG_0634:

| What | Average luma, frames 0 to 3, 30, 60 |
|---|---|
| Raw frames as piped | 91.76, 91.78, 91.76, 91.79, 92.30, 92.61 |
| Built-in export (H.264) | 91.78, 91.88, 91.84, 91.91, 92.48, 92.71 |
| ffmpeg SVT-AV1 MKV, input declared Rec. 709 | 91.86, 91.97, 91.89, 91.98, 92.42, 92.69 |
| ffmpeg SVT-AV1 or x264 MKV, input not declared | 89.95, 90.05, 89.97, 90.06, 90.52, 90.79 |

So ffmpeg can take the same frames and only encode (R22): the two encoders
agree to compression (PSNR 41.5 dB between the AV1 and H.264 files). One
trap: the raw input must be declared (`-colorspace bt709 -color_primaries
bt709 -color_trc bt709 -color_range tv` before `-i`). Without it ffmpeg
converts the frames (1.9 levels darker) and leaves transfer and primaries
untagged in the MKV.

## Findings

1. **The jump is AVFoundation's, in compositions with Rec. 709 color
   properties**, and no setting removes it. It is in the source frames
   before any compositor or Core Image handler sees them.
2. **Leaving the composition's color properties nil with a custom
   compositor that supports HDR frames gives decoded frames untouched**,
   identically for the generator, a sequential read, a read from any start,
   and the player paused or playing.
3. **VideoToolbox's transfer is the darker of the two conversions** the app
   produces today, and is deterministic. The brighter one is AVFoundation's
   alone.
4. **Dolby Vision:** the clips' base layer is HLG and decodes as HLG; the
   per-frame Dolby Vision data rides on each frame but the transfer does
   not use it. Whether QuickTime Player's picture on an SDR display uses it
   is exactly the by-eye check.
5. **What changes in slice 1's shipped export output:** frame 0 of an HDR
   export gets 20 to 30 levels darker and matches the rest (fixes #373).
   Later frames change by at most 2 levels (mean 0.4). SDR exports do not
   change at all if SDR sources with no look stay on slice 1's composition
   (recommended); through the compositor they would change by about a
   level (section 3).
6. **What changes on `feature/video-looks`:** posters and paused frames of
   an HDR clip with a look become the darker conversion (they were A).
   Show Original for such a clip is the same conversion without the look.
   An HDR clip with no look still plays in HDR with no composition (R13's
   exception), so its paused frame is the system's picture, not the
   export's, as the PRD already accepts.

## Recommendation

Build the compositor and use it for every HDR source (look or no look) and
for every look, with the VideoToolbox transfer for HDR frames, unless the
by-eye check says the brighter conversion is the right one. An SDR source
with no look stays on slice 1's composition: it has no jump, and its
shipped output then does not change by even a level.

- `VideoLookRenderer.composition(for:look:)` returns the composition with
  the custom compositor and one instruction carrying the track, the upright
  transform, the look and the renderer. `VideoExporter` asks it for a
  video with a look or an HDR source (`VideoFrames.isHDR`) and keeps
  `VideoExporter.composition` for an SDR source with no look. `Transcode`,
  the poster path and the loupe keep their shape: they already take a
  composition.
- This is the fix for #373 on its own (PhotoCore only, no UI), and it
  unblocks #369. Doing #373 first on `bug/hdr-video-first-frame` keeps the
  shipped-output change in its own review; #369 then rebases onto it.
- Tests the implementation needs: an HDR export's first frame against its
  second on a still synthetic HLG ramp (fails on `develop` today); the
  known-issue wrapper removed from
  `anHDRClipWithALookExportsAsTheLoupeShowsIt`;
  `theOriginalOfAnHDRClipIsItsSDRExport` rewritten against a decoded export
  frame; a generator frame against a sequential-read frame at a late time
  for an HDR source; a rotated HDR source; an SDR source unchanged.

Things the implementation must get right (each seen in the experiment):

1. Never set the composition's color properties. With them set the frames
   arrive converted, jump included.
2. The compositor tags its output buffers Rec. 709 (primaries, transfer,
   matrix) and renders into the color space CoreVideo makes from those tags
   (`kCGColorSpaceCoreMedia709`), not `CGColorSpace.itur_709`, so an SDR
   frame passes through unchanged.
3. Orientation is the compositor's job: the layer instruction's transform
   and the render context's `renderTransform` have a top-left origin, Core
   Image a bottom-left one.
4. Convert into half float (or 10 bits), not 8-bit BGRA, so a strong look
   does not start from 8 bits. Half float matched the 8-bit result within
   rounding. Take the buffer from a pool; the experiment allocates one per
   frame.
5. Convert only HLG and PQ frames; pass others straight to Core Image
   (within about a level of today's SDR picture, section 3; a look's
   export and loupe share the composition, so they agree regardless).
6. AVFoundation creates the compositor; per-composition state reaches it
   only through the instruction. The transfer session is one per compositor
   behind a lock, which is the written reason for `@unchecked Sendable`.
7. ffmpeg (slice 4) reads the same composition's frames and declares its
   raw input Rec. 709.

Not tried, to check in the implementation:

- A PQ (HDR10) source: no clip here. A synthetic one should go through the
  same test as HLG.
- The loupe's trimmed playback builds an `AVMutableComposition`; the video
  composition must be made for that asset (its track ID). Expected to work,
  not measured.
- All of this is macOS 27.2.1. The compositor removes the dependence on
  AVFoundation's composition conversion, but the picture is still
  VideoToolbox's and could shift with a macOS release (consistently for
  every frame). Owning the math in a Core Image kernel would remove that
  too; it would also mean choosing a curve by eye, and is not proposed.

Proposed Complexity for the implementation: **Hard** (export output
changes, rendering off the main actor, an `@unchecked Sendable` type).

## By eye

Measurement cannot say which conversion looks right beside QuickTime
Player; the screen's picture of the original is the system's, not a file.
The owner's shipped exports already hold both conversions, so no new build
is needed:

1. In QuickTime Player open the original
   `~/gus-video-qa/shoot/iphone/IMG_0629.MOV` and the shipped export
   `~/gus-video-qa/out/IMG_0629.mov` side by side, both paused at the start.
2. The export's first frame is conversion **A** (brighter, flatter, less
   saturated, more highlight detail kept). Press the right arrow once: that
   frame and all after it are conversion **V**, the recommendation (darker,
   more contrast and saturation, bright areas clip sooner). Step the
   original the same way.
3. Say which of the two the original looks like: the brightness of the
   grass and leaves, the dog's white fur, how deep the shadows are. Repeat
   with `IMG_0634` (indoor: A is flatter and more neutral, V darker and
   warmer in the corners) and `IMG_0633` (the darkest clip).

If V looks right, or neither is objectionable, the recommendation stands.
If A looks right and V looks wrong (dull, too dark), say so: the mechanism
stays, but matching A needs a second spike (a fitted tone curve in a Core
Image kernel, checked against A on these clips; roughly 25 to 30 tool
calls), because nothing public reproduced it.

Strips with A on the left and V on the right for all nine clips, and three
exports through the compositor (no bright first frame), were written to the
session scratchpad; the report names them. They are conveniences: the check
above needs only the files in `~/gus-video-qa`.

## The experiment's compositor

The scratchpad is per session, so this is the code a later session starts
from. It is the experiment, not the implementation (no buffer pool, no
tests of its own).

```swift
import AVFoundation
import CoreImage
import Foundation
import VideoToolbox

/// What one frame needs, carried by the composition's instruction.
final class VideoLookInstruction: NSObject, AVVideoCompositionInstructionProtocol, @unchecked Sendable {
    let timeRange: CMTimeRange
    let enablePostProcessing = false
    let containsTweening = false
    let requiredSourceTrackIDs: [NSValue]?
    let passthroughTrackID: CMPersistentTrackID = kCMPersistentTrackID_Invalid
    let trackID: CMPersistentTrackID
    /// The source frame to the upright render rectangle, top-left origin.
    let transform: CGAffineTransform
    let look: Adjustments?
    let renderer: AdjustmentRenderer

    init(timeRange: CMTimeRange, trackID: CMPersistentTrackID, transform: CGAffineTransform, look: Adjustments?,
         renderer: AdjustmentRenderer) {
        self.timeRange = timeRange
        self.trackID = trackID
        requiredSourceTrackIDs = [NSNumber(value: trackID)]
        self.transform = transform
        self.look = look
        self.renderer = renderer
    }
}

/// Takes frames as decoded (the composition has no color properties and this
/// says it supports HDR frames, so AVFoundation converts nothing), converts
/// HDR to Rec. 709 itself with one VideoToolbox transfer per frame, renders
/// the look, and tags its output Rec. 709.
final class VideoLookCompositor: NSObject, AVVideoCompositing, @unchecked Sendable {
    let sourcePixelBufferAttributes: [String: any Sendable]? = [
        kCVPixelBufferPixelFormatTypeKey as String: [kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange,
                                                     kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange],
        kCVPixelBufferMetalCompatibilityKey as String: true,
    ]
    let requiredPixelBufferAttributesForRenderContext: [String: any Sendable] = [
        kCVPixelBufferPixelFormatTypeKey as String: [kCVPixelFormatType_32BGRA],
        kCVPixelBufferMetalCompatibilityKey as String: true,
    ]
    var supportsWideColorSourceFrames: Bool { true }
    var supportsHDRSourceFrames: Bool { true }

    private let lock = NSLock()
    private var session: VTPixelTransferSession?

    static let rec709: CGColorSpace = {
        let tags: [CFString: Any] = [
            kCVImageBufferColorPrimariesKey: kCVImageBufferColorPrimaries_ITU_R_709_2,
            kCVImageBufferTransferFunctionKey: kCVImageBufferTransferFunction_ITU_R_709_2,
            kCVImageBufferYCbCrMatrixKey: kCVImageBufferYCbCrMatrix_ITU_R_709_2,
        ]
        return CVImageBufferCreateColorSpaceFromAttachments(tags as CFDictionary)?.takeRetainedValue()
            ?? CGColorSpace(name: CGColorSpace.itur_709)!
    }()

    func renderContextChanged(_ newRenderContext: AVVideoCompositionRenderContext) {}
    func cancelAllPendingVideoCompositionRequests() {}

    func startRequest(_ request: AVAsynchronousVideoCompositionRequest) {
        guard let instruction = request.videoCompositionInstruction as? VideoLookInstruction,
              let source = request.sourceFrame(byTrackID: instruction.trackID),
              let target = request.renderContext.newPixelBuffer() else {
            request.finish(with: CocoaError(.fileReadCorruptFile))
            return
        }
        var image = standardRange(source)
        let context = request.renderContext
        let bounds = CGRect(origin: .zero, size: context.size)
        // AVFoundation's transforms have a top-left origin, Core Image a bottom-left one.
        let flipIn = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: image.extent.height)
        let flipOut = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: bounds.height)
        image = image.transformed(by: flipIn.concatenating(instruction.transform).concatenating(context.renderTransform)
            .concatenating(flipOut))
        if let look = instruction.look {
            image = instruction.renderer.render(look, to: image, context: RenderContext()).cropped(to: bounds)
        }
        VideoLookRenderer.context.render(image, to: target, bounds: bounds, colorSpace: Self.rec709)
        CVBufferSetAttachment(target, kCVImageBufferColorPrimariesKey, kCVImageBufferColorPrimaries_ITU_R_709_2, .shouldPropagate)
        CVBufferSetAttachment(target, kCVImageBufferTransferFunctionKey, kCVImageBufferTransferFunction_ITU_R_709_2,
                              .shouldPropagate)
        CVBufferSetAttachment(target, kCVImageBufferYCbCrMatrixKey, kCVImageBufferYCbCrMatrix_ITU_R_709_2, .shouldPropagate)
        request.finish(withComposedVideoFrame: target)
    }

    /// An HLG or PQ frame converted to Rec. 709 by VideoToolbox (half float, so
    /// the look does not start from 8 bits); any other frame as it is.
    private func standardRange(_ source: CVPixelBuffer) -> CIImage {
        let function = CVBufferCopyAttachment(source, kCVImageBufferTransferFunctionKey, nil) as? String
        guard function == (kCVImageBufferTransferFunction_ITU_R_2100_HLG as String)
            || function == (kCVImageBufferTransferFunction_SMPTE_ST_2084_PQ as String) else {
            return CIImage(cvPixelBuffer: source)
        }
        lock.lock()
        defer { lock.unlock() }
        if session == nil {
            VTPixelTransferSessionCreate(allocator: nil, pixelTransferSessionOut: &session)
            if let session {
                VTSessionSetProperty(session, key: kVTPixelTransferPropertyKey_DestinationColorPrimaries,
                                     value: kCVImageBufferColorPrimaries_ITU_R_709_2)
                VTSessionSetProperty(session, key: kVTPixelTransferPropertyKey_DestinationTransferFunction,
                                     value: kCVImageBufferTransferFunction_ITU_R_709_2)
                VTSessionSetProperty(session, key: kVTPixelTransferPropertyKey_DestinationYCbCrMatrix,
                                     value: kCVImageBufferYCbCrMatrix_ITU_R_709_2)
            }
        }
        var converted: CVPixelBuffer?
        CVPixelBufferCreate(nil, CVPixelBufferGetWidth(source), CVPixelBufferGetHeight(source), kCVPixelFormatType_64RGBAHalf,
                            [kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary, &converted)
        guard let session, let converted, VTPixelTransferSessionTransferImage(session, from: source, to: converted) == noErr else {
            return CIImage(cvPixelBuffer: source)
        }
        return CIImage(cvPixelBuffer: converted)
    }
}
```

`VideoLookRenderer.composition` in the experiment:

```swift
public func composition(for asset: AVAsset, look: Adjustments?) async throws -> AVMutableVideoComposition {
    let composition = try await AVMutableVideoComposition.videoComposition(withPropertiesOf: asset)
    guard let track = try await asset.loadTracks(withMediaType: .video).first else { return composition }
    var transform = CGAffineTransform.identity
    if let layer = (composition.instructions.first as? AVVideoCompositionInstruction)?.layerInstructions.first {
        var end = CGAffineTransform.identity
        var range = CMTimeRange.zero
        _ = layer.getTransformRamp(for: .zero, start: &transform, end: &end, timeRange: &range)
    }
    let duration = try await asset.load(.duration)
    let range = composition.instructions.first?.timeRange ?? CMTimeRange(start: .zero, duration: duration)
    composition.customVideoCompositorClass = VideoLookCompositor.self
    composition.instructions = [VideoLookInstruction(timeRange: range, trackID: track.trackID, transform: transform,
                                                     look: look, renderer: renderer)]
    composition.sourceTrackIDForFrameTiming = track.trackID
    return composition
}
```

`VideoExporter.export` then takes
`try await looks.composition(for: asset, look: edits.look?.adjustments)` for
every video, SDR included (the recommendation keeps slice 1's composition
for an SDR source with no look). The experiment left out the zero-size
`renderSize` guard `VideoExporter.composition` has; the implementation
should keep it.
