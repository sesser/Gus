import AVFoundation
import CoreGraphics
import CoreImage
import CoreVideo
import Foundation
import os
import PhotoFixtures
import Testing
@testable import PhotoCore

/// HDR video to SDR is one conversion everywhere (issue #373,
/// docs/features/hdr-video-first-frame/status.md): an export's first frame
/// is converted as every later one, and a single frame (posters, the
/// offline loupe) is the export's frame. Every export, read and poster runs
/// under a deadline (`Deadline`), and the suite under a time limit, so a hang
/// fails here with a name instead of stalling the run (PR #377's CI).
@Suite("HDR video to SDR", .timeLimit(.minutes(10)), .videoWork)
struct HDRVideoTests {
    /// One frame as 8-bit RGBA in sRGB: every reading is drawn into the same
    /// space, so two frames compare by their pixels whatever they are tagged.
    struct Frame {
        let width: Int
        let height: Int
        let pixels: [UInt8]

        /// `image`, drawn at `size` (its own when nil) with Core Graphics'
        /// best interpolation.
        init?(_ image: CGImage, size: (width: Int, height: Int)? = nil) {
            let width = size?.width ?? image.width, height = size?.height ?? image.height
            self.width = width
            self.height = height
            var pixels = [UInt8](repeating: 0, count: width * height * 4)
            let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
                guard let context = CGContext(data: buffer.baseAddress, width: width, height: height,
                                              bitsPerComponent: 8, bytesPerRow: width * 4,
                                              space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
                context.interpolationQuality = .high
                context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
                return true
            }
            guard drawn else { return nil }
            self.pixels = pixels
        }

        /// A BGRA pixel buffer in the color space its attachments name.
        init?(_ buffer: CVPixelBuffer) {
            guard let image = Self.image(buffer) else { return nil }
            self.init(image)
        }

        static func image(_ buffer: CVPixelBuffer) -> CGImage? {
            CVPixelBufferLockBaseAddress(buffer, .readOnly)
            defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
            guard CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_32BGRA,
                  let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }
            let attachments = CVBufferCopyAttachments(buffer, .shouldPropagate) ?? [:] as CFDictionary
            let space = CVImageBufferCreateColorSpaceFromAttachments(attachments)?.takeRetainedValue()
                ?? CGColorSpace(name: CGColorSpace.itur_709)!
            let length = CVPixelBufferGetBytesPerRow(buffer) * CVPixelBufferGetHeight(buffer)
            guard let provider = CGDataProvider(data: Data(bytes: base, count: length) as CFData) else { return nil }
            return CGImage(width: CVPixelBufferGetWidth(buffer), height: CVPixelBufferGetHeight(buffer),
                           bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                           space: space,
                           bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue
                               | CGBitmapInfo.byteOrder32Little.rawValue),
                           provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        }

        /// The mean and largest difference of the color channels, in 8-bit levels.
        func difference(_ other: Frame) -> (mean: Double, max: Int) {
            guard width == other.width, height == other.height else { return (.infinity, .max) }
            var total = 0, largest = 0, count = 0
            for index in stride(from: 0, to: pixels.count, by: 4) {
                for channel in 0..<3 {
                    let delta = abs(Int(pixels[index + channel]) - Int(other.pixels[index + channel]))
                    total += delta
                    largest = max(largest, delta)
                    count += 1
                }
            }
            return (Double(total) / Double(max(count, 1)), largest)
        }

        /// The green value at `x`, `y` (top-left origin).
        func green(_ x: Int, _ y: Int) -> Int { Int(pixels[(y * width + x) * 4 + 1]) }
    }

    /// The frames of `url`'s first video track from `start`, in order,
    /// decoded to BGRA. Through `composition`, the frames it makes; without,
    /// the file's own (an exported SDR file's). The reader runs on a thread
    /// of its own under a deadline (`Deadline.blocking`), never blocking a
    /// cooperative pool thread.
    static func frames(of url: URL, through composition: AVVideoComposition? = nil,
                       from start: CMTime = .zero) async throws -> [Frame] {
        let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        let track = try #require(try await asset.loadTracks(withMediaType: .video).first)
        let reader = try AVAssetReader(asset: asset)
        reader.timeRange = CMTimeRange(start: start, end: .positiveInfinity)
        let settings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        let output: AVAssetReaderOutput
        if let composition {
            let compositionOutput = AVAssetReaderVideoCompositionOutput(videoTracks: [track], videoSettings: settings)
            compositionOutput.videoComposition = composition
            output = compositionOutput
        } else {
            output = AVAssetReaderTrackOutput(track: track, outputSettings: settings)
        }
        reader.add(output)
        #expect(reader.startReading())
        let read = ReadingSession(reader: reader, output: output)
        let label = "reading \(url.lastPathComponent)\(composition == nil ? "" : " through the compositor")"
        let result = try await Deadline.blocking(label, onTimeout: { read.cancel() }) { read.readAll() }
        #expect(result.undecodable == 0, "frames that are not BGRA")
        #expect(result.completed, "\(result.error ?? "")")
        return result.frames
    }

    /// One reader and its output, used by one Dispatch thread (`readAll`)
    /// after it is handed off; only `cancel` comes from another, and it only
    /// sets a locked flag: AVFoundation forbids `cancelReading` while
    /// `copyNextSampleBuffer` runs on another thread (issue #376), so
    /// `readAll` cancels the reader itself. Hence `@unchecked Sendable`.
    final class ReadingSession: @unchecked Sendable {
        private let reader: AVAssetReader
        private let output: AVAssetReaderOutput
        private let cancelled = OSAllocatedUnfairLock(initialState: false)

        init(reader: AVAssetReader, output: AVAssetReaderOutput) {
            self.reader = reader
            self.output = output
        }

        func readAll() -> (frames: [Frame], undecodable: Int, completed: Bool, error: String?) {
            var frames: [Frame] = []
            var undecodable = 0
            while !cancelled.withLock({ $0 }), let sample = output.copyNextSampleBuffer() {
                guard let buffer = CMSampleBufferGetImageBuffer(sample) else { continue }
                if let frame = Frame(buffer) { frames.append(frame) } else { undecodable += 1 }
            }
            if cancelled.withLock({ $0 }) { reader.cancelReading() }
            return (frames, undecodable, reader.status == .completed, reader.error.map { "\($0)" })
        }

        func cancel() { cancelled.withLock { $0 = true } }
    }

    static func export(_ source: URL, trim: VideoTrim? = nil, codec: VideoExportSettings.Codec = .h264,
                       to name: String) async throws -> URL {
        let url = source.deletingLastPathComponent().appending(path: name)
        try await Deadline.run("exporting \(source.lastPathComponent) to \(name)") {
            try await VideoExporter().export(source: source, edits: VideoEdits(trim: trim), values: SidecarValues(),
                                             settings: .init(codec: codec, size: .original), metadata: .none, to: url,
                                             replacing: false)
        }
        return url
    }

    /// `VideoFrames.poster` under a deadline.
    static func poster(of url: URL, longEdge: Int?) async throws -> CGImage {
        try await Deadline.run("the poster of \(url.lastPathComponent) at \(longEdge.map(String.init) ?? "full size")") {
            try await VideoFrames.poster(of: url, longEdge: longEdge)
        }
    }

    /// `gap.mov` in `root`: a 256 by 64 ramp clip of 1 s (HLG when `hdr`)
    /// whose video starts 0.5 s in, after an empty edit (as tools write
    /// when the first frame's time is above zero). Written with passthrough,
    /// so an HDR clip stays HDR.
    static func clipAfterAnEmptyEdit(in root: URL, hdr: Bool) async throws -> URL {
        let clip = root.appending(path: "clip.mov")
        try await SyntheticVideo.write(to: clip, options: .init(width: 256, height: 64, seconds: 1, hdr: hdr))
        let asset = AVURLAsset(url: clip)
        let track = try #require(try await asset.loadTracks(withMediaType: .video).first)
        let duration = try await asset.load(.duration)
        let gap = CMTime(value: 300, timescale: 600)
        let edited = AVMutableComposition()
        let part = try #require(edited.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid))
        try part.insertTimeRange(CMTimeRange(start: .zero, duration: duration), of: track, at: gap)
        #expect(try await part.load(.segments).first?.isEmpty == true)
        let source = root.appending(path: "gap.mov")
        let session = try #require(AVAssetExportSession(asset: edited, presetName: AVAssetExportPresetPassthrough))
        try await session.export(to: source, as: .mov)
        return source
    }

    /// The composition an export reads `url` through.
    static func exportComposition(_ url: URL) async throws -> AVVideoComposition {
        let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        let track = try #require(try await asset.loadTracks(withMediaType: .video).first)
        return try await VideoExporter.composition(for: asset, track: track)
    }

    /// The bug (issue #373) end to end: a still HDR picture exports as a
    /// still picture. Before the fix the first frame of every export, and of
    /// every trimmed export (a read started at the in point), came out
    /// brighter than the rest: mean 22 to 31 levels on this PQ ramp (status.md).
    /// The synthetic HLG ramp does not show the jump (mean 0.1 before the
    /// fix; it shows on real iPhone clips, status.md), so its case guards
    /// against one appearing. The mean is checked, not the largest
    /// difference: one still frame coded as a key frame and as a predicted
    /// one differs by up to 19 levels at single pixels, fix or not.
    @Test(arguments: [false, true])
    func anHDRExportOpensOnTheSamePictureItContinuesWith(pq: Bool) async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let source = root.appending(path: "hdr.mov")
            try await SyntheticVideo.write(to: source, options: .init(width: 512, height: 64, seconds: 1, hdr: true,
                                                                      pq: pq))
            for trim in [nil, VideoTrim(timescale: 600, start: 180, end: nil)] {
                let output = try await Self.export(source, trim: trim, to: "out-\(trim == nil ? "whole" : "trimmed").mov")
                let frames = try await Self.frames(of: output)
                #expect(frames.count >= 3)
                guard let first = frames.first else { continue }
                for (index, frame) in frames.enumerated().dropFirst() where [1, 2, frames.count - 1].contains(index) {
                    let difference = first.difference(frame)
                    #expect(difference.mean < 1,
                            "\(pq ? "PQ" : "HLG"), \(trim == nil ? "whole" : "trimmed"): frame 0 against \(index): \(difference)")
                }
            }
        }
    }

    /// Every reading of an HDR clip gives the same pixels for a frame: the
    /// export's sequential read (its first frame and later ones), a read
    /// started at an in point, a poster (also the loupe's frame of an
    /// offline clip) and a single frame through the export's composition.
    /// Before the fix the poster was AVFoundation's single-frame conversion
    /// (HLG mean 7, PQ mean 8 levels off) and the sequential read's first
    /// frame another (PQ mean 31). Bound: two 8-bit color matches into the
    /// compared space, each rounding by up to one level.
    @Test(arguments: [false, true])
    func everyReadingOfAnHDRClipIsTheExportsPicture(pq: Bool) async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let source = root.appending(path: "hdr.mov")
            try await SyntheticVideo.write(to: source, options: .init(width: 512, height: 64, seconds: 2, hdr: true,
                                                                      pq: pq))
            let label = pq ? "PQ" : "HLG"
            let composition = try await Self.exportComposition(source)
            let sequential = try await Self.frames(of: source, through: composition)
            #expect(sequential.count == 20)
            guard sequential.count == 20 else { return }
            for index in [1, 2, 19] {
                let difference = sequential[0].difference(sequential[index])
                #expect(difference.max <= 2, "\(label) frame 0 against \(index): \(difference)")
            }

            let fromInPoint = try await Self.frames(of: source, through: composition,
                                                    from: CMTime(value: 360, timescale: 600))
            let inPoint = try #require(fromInPoint.first).difference(sequential[6])
            #expect(inPoint.max <= 2, "\(label) read from frame 6: \(inPoint)")

            // The poster is one second in: frame 10 of a still clip at 10 fps.
            let poster = try #require(Frame(try await Self.poster(of: source, longEdge: nil)))
            let posterDifference = poster.difference(sequential[10])
            #expect(posterDifference.max <= 2, "\(label) poster: \(posterDifference)")

            let lateImage = try await Deadline.run("frame 17 of \(label) through the compositor") {
                let generator = AVAssetImageGenerator(asset: AVURLAsset(url: source))
                generator.videoComposition = composition
                generator.requestedTimeToleranceBefore = .zero
                generator.requestedTimeToleranceAfter = .zero
                return try await generator.image(at: CMTime(value: 1_050, timescale: 600)).image
            }
            let late = try #require(Frame(lateImage))
            let lateDifference = late.difference(sequential[17])
            #expect(lateDifference.max <= 2, "\(label) single frame 17: \(lateDifference)")
        }
    }

    /// What issue #369 builds on: the instruction's `finish` sees every
    /// upright frame and its result is what is written. Exposure -1 EV
    /// halves linear light: in the sRGB levels compared (`Frame`) a level v
    /// becomes about 0.73 v (0.5 to the power 1 / 2.2), so every frame
    /// comes out below 0.85 v (about half that drop, for rounding and the
    /// curve's linear foot), and black stays black.
    @Test func eachFrameIsFinishedByItsInstruction() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let source = root.appending(path: "hdr.mov")
            try await SyntheticVideo.write(to: source, options: .init(width: 256, height: 32, seconds: 0.5, hdr: true))
            let asset = AVURLAsset(url: source)
            let track = try #require(try await asset.loadTracks(withMediaType: .video).first)
            let plain = try await Self.frames(of: source, through: VideoFrameCompositor.composition(for: asset, track: track))
            let finished = try await Self.frames(of: source, through: VideoFrameCompositor.composition(
                for: asset, track: track, finish: { $0.applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: -1]) }))
            #expect(plain.count == 5 && finished.count == plain.count)
            for (plain, finished) in zip(plain, finished) {
                #expect(abs(plain.green(1, 16) - finished.green(1, 16)) <= 1)
                for x in [64, 128, 192] {
                    #expect(Double(finished.green(x, 16)) < 0.85 * Double(plain.green(x, 16)),
                            "at \(x): \(plain.green(x, 16)) to \(finished.green(x, 16))")
                }
            }
        }
    }

    /// The conversion happens in the app's compositor, on frames as decoded:
    /// an HDR source's composition has no color properties (with them,
    /// AVFoundation converts before any compositor sees a frame, first-frame
    /// jump included). An SDR source keeps slice 1's composition, so its
    /// export does not change at all.
    @Test func onlyHDRSourcesTakeTheCompositor() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let hdr = root.appending(path: "hdr.mov")
            try await SyntheticVideo.write(to: hdr, options: .init(width: 64, height: 32, seconds: 0.5, hdr: true))
            let sdr = root.appending(path: "sdr.mov")
            try await SyntheticVideo.write(to: sdr, options: .init(width: 64, height: 32, seconds: 0.5))

            let hdrComposition = try await Self.exportComposition(hdr)
            #expect(hdrComposition.customVideoCompositorClass != nil)
            #expect(hdrComposition.colorPrimaries == nil && hdrComposition.colorTransferFunction == nil
                && hdrComposition.colorYCbCrMatrix == nil)
            let sdrComposition = try await Self.exportComposition(sdr)
            #expect(sdrComposition.customVideoCompositorClass == nil)
            #expect(sdrComposition.colorPrimaries == AVVideoColorPrimaries_ITU_R_709_2)
            #expect(sdrComposition.colorTransferFunction == AVVideoTransferFunction_ITU_R_709_2)
            #expect(sdrComposition.colorYCbCrMatrix == AVVideoYCbCrMatrix_ITU_R_709_2)
        }
    }

    /// A rotated HDR clip exports upright, neither turned the other way nor
    /// mirrored: each marked point of the source lands where the track's
    /// transform puts it. The ramp tells left from right, the black band at
    /// its top tells top from bottom.
    @Test func aRotatedHDRClipExportsUpright() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let source = root.appending(path: "rotated.mov")
            let width = 256, height = 128
            try await SyntheticVideo.write(to: source, options: .init(width: width, height: height, seconds: 0.5,
                                                                      rotated: true, hdr: true, marked: true))
            let track = try #require(try await AVURLAsset(url: source).loadTracks(withMediaType: .video).first)
            let transform = try await track.load(.preferredTransform)
            let shown = CGRect(x: 0, y: 0, width: width, height: height).applying(transform)
            /// Where a source pixel (top-left origin) is shown, upright.
            func shownAt(_ x: Int, _ y: Int) -> (Int, Int) {
                let point = CGPoint(x: Double(x) + 0.5, y: Double(y) + 0.5).applying(transform)
                return (Int(point.x - shown.minX), Int(point.y - shown.minY))
            }

            let output = try await Self.export(source, to: "upright.mov")
            let frame = try #require(try await Self.frames(of: output).last)
            #expect(frame.width == height && frame.height == width)
            let band = shownAt(width / 2, height / 8)
            let belowBand = shownAt(width / 2, height * 7 / 8)
            let bright = shownAt(width - 6, height * 5 / 8)
            let dark = shownAt(5, height * 5 / 8)
            #expect(frame.green(band.0, band.1) < 30, "the band, at \(band)")
            #expect(frame.green(belowBand.0, belowBand.1) > 60, "mid ramp opposite the band, at \(belowBand)")
            #expect(frame.green(bright.0, bright.1) > 200, "the ramp's bright end, at \(bright)")
            #expect(frame.green(dark.0, dark.1) < 30, "the ramp's dark end, at \(dark)")
        }
    }

    /// Code review C1: a poster no larger than `longEdge` (the import
    /// window asks for its cells' size in pixels, the grid for 512) is the
    /// full poster made smaller, and upright. Before the fix the image
    /// generator shrank the compositor's frame itself, which came out as
    /// tiles of cyan and white once the short side was below about 150
    /// pixels (mean 65 to 137 levels off here). Bound: two different
    /// resampling filters, Lanczos against Core Graphics, which differ most
    /// at the black band's hard edge (mean 0.2 to 1.7 measured).
    @Test(arguments: [false, true])
    func smallPostersOfAnHDRClipAreTheFullPosterMadeSmaller(rotated: Bool) async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let source = root.appending(path: "hdr.mov")
            try await SyntheticVideo.write(to: source, options: .init(width: 640, height: 360, seconds: 1,
                                                                      rotated: rotated, hdr: true, marked: true))
            let full = try await Self.poster(of: source, longEdge: nil)
            #expect((full.width, full.height) == (rotated ? (360, 640) : (640, 360)))
            for longEdge in [96, 160, 256, 512, 1_000] {
                let poster = try await Self.poster(of: source, longEdge: longEdge)
                let scale = min(1, Double(longEdge) / 640)
                let expected = (Int((Double(full.width) * scale).rounded()), Int((Double(full.height) * scale).rounded()))
                #expect((poster.width, poster.height) == expected, "long edge \(longEdge)")
                let small = try #require(Frame(poster))
                let reference = try #require(Frame(full, size: (poster.width, poster.height)))
                let difference = small.difference(reference)
                #expect(difference.mean < 3, "\(rotated ? "rotated, " : "")long edge \(longEdge): \(difference)")
            }
        }
    }

    /// Code review C2: an HDR file whose video starts after an empty edit
    /// (as tools write when the first frame's time is above zero) exports:
    /// black where the track has no frame, as AVFoundation's own compositor
    /// draws, then the picture. Before the fix the compositor failed the
    /// request there and so the whole export.
    @Test func anHDRClipAfterAnEmptyEditExports() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let source = try await Self.clipAfterAnEmptyEdit(in: root, hdr: true)
            let sourceTrack = try #require(try await AVURLAsset(url: source).loadTracks(withMediaType: .video).first)
            #expect(try await VideoFrameCompositor.isHDR(sourceTrack))

            let output = try await Self.export(source, to: "out.mov")
            let frames = try await Self.frames(of: output)
            let first = try #require(frames.first), last = try #require(frames.last)
            #expect(first.green(200, 32) < 20, "black before the picture")
            #expect(last.green(200, 32) > 100, "then the ramp")
        }
    }
}
