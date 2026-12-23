import AVFoundation
import Foundation
import OSLog
import PhotoFixtures
import Testing
@testable import PhotoCore

/// Writing videos with their edits (issue #368: R16, R17, R20, R21, R23 to R25).
@Suite("Video export", .videoWork)
struct VideoExportTests {
    static let exporter = VideoExporter()

    /// Reads what an exported file holds.
    struct Probe {
        var duration: Double
        var videoDuration: Double
        var audioDuration: Double?
        var size: CGSize
        var frameTimes: [Double]
        var codec: FourCharCode
        var transfer: String?
        var primaries: String?
        var bitsPerComponent: Int?
        var firstFrame: CGImage?
        var metadata: [AVMetadataItem]
        /// AVFoundation's creation date for the file, what import dates it by.
        var creationDate: Date?

        static func read(_ url: URL) async throws -> Probe {
            let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
            let (duration, tracks, metadata, creation) = try await asset.load(.duration, .tracks, .metadata,
                                                                              .creationDate)
            let creationDate = try await creation?.load(.dateValue)
            let video = try #require(tracks.first { $0.mediaType == .video })
            let (size, transform, range, formats) = try await video.load(.naturalSize, .preferredTransform, .timeRange,
                                                                          .formatDescriptions)
            let shown = size.applying(transform)
            let format = try #require(formats.first)
            let extensions = CMFormatDescriptionGetExtensions(format) as? [String: Any] ?? [:]
            var audioDuration: Double?
            if let audio = tracks.first(where: { $0.mediaType == .audio }) {
                audioDuration = try await audio.load(.timeRange).duration.seconds
            }
            let times = try await VideoFrameTimes.load(url)
            let generator = AVAssetImageGenerator(asset: asset)
            generator.requestedTimeToleranceBefore = .zero
            generator.requestedTimeToleranceAfter = .zero
            generator.appliesPreferredTrackTransform = true
            let first = try? await generator.image(at: .zero).image
            return Probe(duration: duration.seconds, videoDuration: range.duration.seconds, audioDuration: audioDuration,
                         size: CGSize(width: abs(shown.width), height: abs(shown.height)),
                         frameTimes: times.starts.map { times.time($0).seconds },
                         codec: CMFormatDescriptionGetMediaSubType(format),
                         transfer: extensions[kCMFormatDescriptionExtension_TransferFunction as String] as? String,
                         primaries: extensions[kCMFormatDescriptionExtension_ColorPrimaries as String] as? String,
                         bitsPerComponent: extensions[kCMFormatDescriptionExtension_BitsPerComponent as String] as? Int,
                         firstFrame: first, metadata: metadata, creationDate: creationDate)
        }

        func string(_ identifier: AVMetadataIdentifier) async -> String? {
            guard let item = AVMetadataItem.metadataItems(from: metadata, filteredByIdentifier: identifier).first else {
                return nil
            }
            return try? await item.load(.stringValue)
        }
    }

    func export(_ source: URL, trim: VideoTrim? = nil, settings: VideoExportSettings = .init(size: .original),
                values: SidecarValues = SidecarValues(), metadata: ExportSettings.Metadata = .all,
                to name: String) async throws -> URL {
        let url = source.deletingLastPathComponent().appending(path: name)
        // Under a deadline, so a hung export fails its test by name (Support/Deadline.swift).
        try await Deadline.run("exporting \(source.lastPathComponent) to \(name)") {
            try await Self.exporter.export(source: source, edits: VideoEdits(trim: trim), values: values,
                                           settings: settings, metadata: metadata, to: url, replacing: false)
        }
        return url
    }

    /// AC3: a 10 s clip trimmed to 3.0 … 7.0 s gives 4.0 s starting on the
    /// frame at the in point, with its sound the same length.
    @Test func aTrimIsExactToTheFrame() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let source = root.appending(path: "clip.mov")
            try await SyntheticVideo.write(to: source, options: .init(width: 320, height: 240, seconds: 10,
                                                                      framesPerSecond: 10, indexedFrames: true,
                                                                      toneFrequency: 440))
            let trim = VideoTrim(timescale: 600, start: 1_800, end: 4_200)
            for format in VideoExportSettings.Format.allCases {
                let output = try await export(source, trim: trim, settings: .init(format: format, size: .original),
                                              to: "out.\(format.fileExtension)")
                let probe = try await Probe.read(output)
                #expect(abs(probe.duration - 4) <= 0.1 + 0.001, "within one frame")
                #expect(abs(probe.videoDuration - 4) <= 0.1 + 0.001)
                #expect(probe.frameTimes.count == 40)
                #expect(probe.frameTimes.first == 0)
                #expect(try abs(#require(probe.audioDuration) - 4) < 0.05, "sound in step with the picture")
                #expect(probe.firstFrame.flatMap(SyntheticVideo.frameIndex(of:)) == 30, "the frame shown at the in point")
            }
        }
    }

    /// AC3 for a variable frame rate: the source's own frame times are kept.
    @Test func variableFrameRatesAreKept() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let source = root.appending(path: "vfr.mov")
            let times = [0, 0.1, 0.15, 0.35, 0.4, 0.7, 0.75, 1.0, 1.4, 1.5]
            try await SyntheticVideo.write(to: source, options: .init(frameTimes: times, indexedFrames: true))
            let trim = VideoTrim(timescale: 600, start: 210, end: 900)
            let probe = try await Probe.read(try await export(source, trim: trim, to: "vfr-out.mov"))
            let expected = [0.35, 0.4, 0.7, 0.75, 1.0, 1.4].map { $0 - 0.35 }
            #expect(probe.frameTimes.count == expected.count)
            for (actual, wanted) in zip(probe.frameTimes, expected) { #expect(abs(actual - wanted) < 0.002) }
            #expect(abs(probe.duration - 1.15) < 0.002)
            #expect(probe.firstFrame.flatMap(SyntheticVideo.frameIndex(of:)) == 3)
        }
    }

    /// Where each burst of sound starts in `url`'s first audio track, in
    /// seconds of its timeline: the first millisecond loud after at least
    /// 20 ms of silence (the fixture's bursts are 50 ms with silence between).
    static func soundOnsets(_ url: URL) async throws -> [Double] {
        let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        let track = try #require(try await asset.loadTracks(withMediaType: .audio).first)
        let reader = try AVAssetReader(asset: asset)
        let rate = 48_000.0
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false,
            AVSampleRateKey: rate, AVNumberOfChannelsKey: 1,
        ])
        reader.add(output)
        #expect(reader.startReading())
        var samples: [Float] = []
        var start: Double?
        while let buffer = output.copyNextSampleBuffer() {
            if start == nil { start = CMSampleBufferGetPresentationTimeStamp(buffer).seconds }
            guard let block = CMSampleBufferGetDataBuffer(buffer) else { continue }
            let length = CMBlockBufferGetDataLength(block)
            var chunk = [Float](repeating: 0, count: length / MemoryLayout<Float>.size)
            chunk.withUnsafeMutableBytes { _ = CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: length,
                                                                          destination: $0.baseAddress!) }
            samples += chunk
        }
        #expect(reader.status == .completed)
        let block = Int(rate / 1_000)
        let loud = stride(from: 0, to: samples.count - block, by: block).map { first in
            samples[first..<(first + block)].map(abs).max() ?? 0 > 0.05
        }
        var onsets: [Double] = []
        var quiet = 20
        for (index, isLoud) in loud.enumerated() {
            if isLoud, quiet >= 20 { onsets.append((start ?? 0) + Double(index * block) / rate) }
            quiet = isLoud ? 0 : quiet + 1
        }
        return onsets
    }

    /// AC3, R21 (QA Q1): the sound stays in step with the picture. Bursts of
    /// sound at known source times are found in the export at those times
    /// minus the in point, the frame shown there is the source's frame at
    /// that time, and bursts outside the trim are left out; for a constant
    /// and a variable frame rate.
    @Test func soundStaysInStepWithThePicture() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            // Half a 30 fps frame: a shift of one frame fails.
            let tolerance = 1.0 / 60
            func check(_ output: URL, bursts expected: [Double], frames: [Int], _ label: String) async throws {
                let onsets = try await Self.soundOnsets(output)
                #expect(onsets.count == expected.count, "\(label): \(onsets)")
                for (onset, wanted) in zip(onsets, expected) {
                    #expect(abs(onset - wanted) <= tolerance, "\(label): a burst at \(onset) s, wanted \(wanted) s")
                }
                let generator = AVAssetImageGenerator(asset: AVURLAsset(url: output))
                generator.requestedTimeToleranceBefore = .zero
                generator.requestedTimeToleranceAfter = .zero
                for (time, frame) in zip(expected, frames) {
                    let image = try await generator.image(at: CMTime(seconds: time + 0.01, preferredTimescale: 600)).image
                    #expect(SyntheticVideo.frameIndex(of: image) == frame, "\(label): the picture at \(time) s")
                }
            }

            // Constant: 10 s at 10 fps trimmed to 3.0 … 7.0 s; bursts at 2.0
            // and 8.0 s fall outside, those at 4.0 and 6.5 s inside.
            let constant = root.appending(path: "cfr.mov")
            try await SyntheticVideo.write(to: constant, options: .init(width: 160, height: 120, seconds: 10,
                                                                        framesPerSecond: 10, indexedFrames: true,
                                                                        toneFrequency: 1_000,
                                                                        toneBursts: [2.0, 4.0, 6.5, 8.0]))
            let trim = VideoTrim(timescale: 600, start: 1_800, end: 4_200)
            for format in VideoExportSettings.Format.allCases {
                let output = try await export(constant, trim: trim, settings: .init(format: format, size: .original),
                                              to: "cfr-out.\(format.fileExtension)")
                try await check(output, bursts: [1.0, 3.5], frames: [40, 65], "constant, \(format)")
            }

            // Variable: frames at uneven times, trimmed to 0.35 … 1.5 s;
            // bursts at 0.2 s (outside), 0.6 s (frame 4, from 0.4 s) and
            // 1.2 s (frame 7, from 1.0 s).
            let variable = root.appending(path: "vfr.mov")
            try await SyntheticVideo.write(to: variable, options: .init(
                width: 160, height: 120, frameTimes: [0, 0.1, 0.15, 0.35, 0.4, 0.7, 0.75, 1.0, 1.4, 1.5],
                indexedFrames: true, toneFrequency: 1_000, toneBursts: [0.2, 0.6, 1.2]))
            let output = try await export(variable, trim: VideoTrim(timescale: 600, start: 210, end: 900),
                                          to: "vfr-out.mov")
            try await check(output, bursts: [0.25, 0.85], frames: [4, 7], "variable")
        }
    }

    /// AC10: the number is the short side, the aspect is kept, nothing is enlarged.
    @Test func sizesFollowTheShortSide() {
        func size(_ choice: VideoExportSettings.Size, _ width: CGFloat, _ height: CGFloat) -> CGSize {
            VideoExportSettings(size: choice).outputSize(for: CGSize(width: width, height: height))
        }
        #expect(size(.hd1080, 3840, 2160) == CGSize(width: 1920, height: 1080))
        #expect(size(.hd1080, 2160, 3840) == CGSize(width: 1080, height: 1920))
        #expect(size(.uhd2160, 1280, 720) == CGSize(width: 1280, height: 720))
        #expect(size(.hd720, 3840, 2160) == CGSize(width: 1280, height: 720))
        #expect(size(.original, 1919, 1081) == CGSize(width: 1920, height: 1082))
        #expect(size(.hd720, 4096, 2160) == CGSize(width: 1366, height: 720))
    }

    @Test func aRotatedSourceExportsUpright() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let source = root.appending(path: "upright.mov")
            try await SyntheticVideo.write(to: source, options: .init(width: 320, height: 180, seconds: 1, rotated: true))
            let probe = try await Probe.read(try await export(source, settings: .init(size: .original), to: "a.mov"))
            #expect(probe.size == CGSize(width: 180, height: 320))
            let smaller = try await Probe.read(try await export(source, settings: .init(size: .hd720), to: "b.mov"))
            #expect(smaller.size == CGSize(width: 180, height: 320), "never enlarged")
        }
    }

    @Test func codecsAreTheChosenOnes() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let source = root.appending(path: "clip.mov")
            try await SyntheticVideo.write(to: source, options: .init(seconds: 1))
            let h264 = try await Probe.read(try await export(source, settings: .init(format: .mp4, codec: .h264, size: .original),
                                                             to: "h264.mp4"))
            #expect(h264.codec == kCMVideoCodecType_H264)
            let hevc = try await Probe.read(try await export(source, settings: .init(codec: .hevc, size: .original),
                                                             to: "hevc.mov"))
            #expect(hevc.codec == kCMVideoCodecType_HEVC)
            #expect(hevc.transfer == kCMFormatDescriptionTransferFunction_ITU_R_709_2 as String)
        }
    }

    /// R23, AC11 (the part a test can check): an HLG source comes out as
    /// 8-bit Rec. 709, tone mapped rather than clipped (status.md, "HDR to SDR").
    @Test func hdrSourcesExportAsStandardDynamicRange() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let source = root.appending(path: "hlg.mov")
            try await SyntheticVideo.write(to: source, options: .init(width: 512, height: 64, seconds: 1, hdr: true))
            let sourceProbe = try await Probe.read(source)
            #expect(sourceProbe.transfer == kCMFormatDescriptionTransferFunction_ITU_R_2100_HLG as String)
            for codec in VideoExportSettings.Codec.allCases {
                let probe = try await Probe.read(try await export(source, settings: .init(codec: codec, size: .original),
                                                                  to: "sdr-\(codec.rawValue).mov"))
                #expect(probe.transfer == kCMFormatDescriptionTransferFunction_ITU_R_709_2 as String)
                #expect(probe.primaries == kCMFormatDescriptionColorPrimaries_ITU_R_709_2 as String)
                #expect(probe.bitsPerComponent.map { $0 == 8 } ?? true)
                let frame = try #require(probe.firstFrame)
                let ramp = Self.greenRow(frame)
                // HLG 0.5 is a mid tone, HLG 0.75 reference white, HLG 1 the peak:
                // rising all the way, the peak near white and not reached early.
                let mid = ramp[ramp.count / 2], white = ramp[ramp.count * 3 / 4], peak = ramp[ramp.count - 4]
                #expect(mid > 60 && mid < 160)
                #expect(white > mid + 30 && white < 235)
                #expect(peak > white + 10 && peak >= 235)
            }
        }
    }

    static func greenRow(_ image: CGImage) -> [Int] {
        let width = image.width, height = image.height
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: CGColorSpace(name: CGColorSpace.itur_709)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = context.data else { return [] }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let pixels = data.assumingMemoryBound(to: UInt8.self)
        return (0..<width).map { Int(pixels[(height / 2) * width * 4 + $0 * 4 + 1]) }
    }

    /// R25, AC12: the four levels, in both file types, each in the fields
    /// its type has (`ExportVideoMetadata`). An MP4 is checked by its
    /// 3GPP and ISO user data, which AVFoundation writes on every macOS; its
    /// iTunes list, which macOS 26 doesn't write (issue #368, CI), must agree
    /// with them and be whole whenever it is there.
    @Test func metadataFollowsTheFourLevels() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let source = root.appending(path: "meta.mov")
            let place = "+37.3317-122.0302+012.000/"
            try await SyntheticVideo.write(to: source, options: .init(seconds: 1, creationDate: "2024-05-01T10:00:00+02:00",
                                                                      make: "Apple", model: "iPhone 16 Pro",
                                                                      location: place))
            let values = SidecarValues(rating: Rating(clamping: 5), colorLabel: .red, keywords: ["beach", "dog"],
                                       creator: "R. S.", rights: "© 2024 R. S.", caption: "Fetch", title: "Morning")
            let captured = ISO8601DateFormatter().date(from: "2024-05-01T08:00:00Z")
            func date(_ text: String?) -> Date? { text.flatMap { ISO8601DateFormatter().date(from: $0) } }
            for format in VideoExportSettings.Format.allCases {
                func probe(_ level: ExportSettings.Metadata) async throws -> Probe {
                    try await Probe.read(try await export(source, settings: .init(format: format, size: .original),
                                                          values: values, metadata: level,
                                                          to: "\(level.rawValue).\(format.fileExtension)"))
                }
                let isMOV = format == .mov
                let dateKey: AVMetadataIdentifier = isMOV ? .quickTimeMetadataCreationDate : .isoUserDataDate
                // MP4: written as the ISO 6709 user data item, kept by AVFoundation as the 3GPP location.
                let locationKey: AVMetadataIdentifier = isMOV ? .quickTimeMetadataLocationISO6709
                                                              : .identifier3GPUserDataLocation
                // MP4: the 3GPP twins AVFoundation writes for the iTunes title, copyright, creator and caption.
                let titleKey: AVMetadataIdentifier = isMOV ? .quickTimeMetadataTitle : .identifier3GPUserDataTitle
                let copyrightKey: AVMetadataIdentifier = isMOV ? .quickTimeMetadataCopyright
                                                               : .identifier3GPUserDataCopyright
                let creatorKey: AVMetadataIdentifier = isMOV ? .quickTimeMetadataAuthor : .identifier3GPUserDataPerformer
                let captionKey: AVMetadataIdentifier = isMOV ? .quickTimeMetadataDescription
                                                             : .identifier3GPUserDataDescription

                let all = try await probe(.all)
                #expect(await all.string(locationKey) == place, "\(format)")
                #expect(date(await all.string(dateKey)) == captured, "\(format)")
                #expect(all.creationDate == captured, "\(format): import dates it by the capture")
                #expect(await all.string(titleKey) == "Morning", "\(format)")
                #expect(await all.string(copyrightKey) == "© 2024 R. S.", "\(format)")
                #expect(await all.string(creatorKey) == "R. S.", "\(format)")
                #expect(await all.string(captionKey) == "Fetch", "\(format)")
                if isMOV {
                    #expect(await all.string(.quickTimeMetadataModel) == "iPhone 16 Pro")
                    #expect(await all.string(.quickTimeMetadataKeywords) == "beach, dog")
                } else if all.metadata.contains(where: { $0.keySpace == .iTunes }) {
                    #expect(date(await all.string(.iTunesMetadataReleaseDate)) == captured)
                    #expect(await all.string(.iTunesMetadataSongName) == "Morning")
                    #expect(await all.string(.iTunesMetadataCopyright) == "© 2024 R. S.")
                    #expect(await all.string(.iTunesMetadataArtist) == "R. S.")
                    #expect(await all.string(.iTunesMetadataDescription) == "Fetch")
                }
                // Ratings and labels are never written.
                #expect(!all.metadata.contains { ($0.identifier?.rawValue ?? "").lowercased().contains("rat") })

                let noLocation = try await probe(.noLocation)
                #expect(await noLocation.string(locationKey) == nil)
                #expect(!noLocation.metadata.contains { ($0.commonKey == .commonKeyLocation) })
                #expect(date(await noLocation.string(dateKey)) == captured)
                #expect(noLocation.creationDate == captured, "\(format)")

                let copyright = try await probe(.copyright)
                #expect(await copyright.string(copyrightKey) == "© 2024 R. S.")
                #expect(await copyright.string(creatorKey) == "R. S.")
                #expect(await copyright.string(dateKey) == nil)
                #expect(await copyright.string(.iTunesMetadataReleaseDate) == nil)
                #expect(await copyright.string(captionKey) == nil)
                #expect(await copyright.string(titleKey) == nil)
                #expect(await copyright.string(locationKey) == nil)

                let none = try await probe(.none)
                #expect(none.metadata.isEmpty, "\(format)")
            }
        }
    }

    /// R24: Stop leaves no file, partial or whole.
    @Test func stoppingLeavesNothing() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let folder = root.appending(path: "in")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let source = folder.appending(path: "long.mov")
            try await SyntheticVideo.write(to: source, options: .init(width: 640, height: 360, seconds: 20,
                                                                      framesPerSecond: 30, toneFrequency: 300))
            let out = root.appending(path: "out")
            try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
            let started = AsyncStream<Void>.makeStream()
            let task = Task {
                // An export that fails before it gets going ends the wait too.
                defer { started.continuation.finish() }
                try await Self.exporter.export(source: source, edits: .none, values: SidecarValues(),
                                               settings: .init(size: .original), metadata: .all,
                                               to: out.appending(path: "long.mov"), replacing: false) { fraction in
                    if fraction > 0.05 { started.continuation.yield() }
                }
            }
            // Under a deadline, so a Stop that never ends fails here by name
            // rather than holding the video gate for the rest of the run (#376).
            try await Deadline.run("stopping the export of long.mov") {
                for await _ in started.stream { break }
                task.cancel()
                await #expect(throws: CancellationError.self) { try await task.value }
            }
            #expect(try FileManager.default.contentsOfDirectory(atPath: out.path).isEmpty)
        }
    }

    /// Issue #376: Stop never leaves an export waiting for good. Stop used
    /// to cancel the readers while a pump was inside `copyNextSampleBuffer`,
    /// which AVFoundation forbids, and a Stop then sometimes left that read
    /// waiting forever (some crashed). On an idle Mac the unfixed exporter
    /// hung for most Stops between about 1.1% and 2.1% of the clip (frames 6
    /// to 13) and for none outside that range (status.md of
    /// docs/features/video-export-crash-under-load, "CI time limits"). So
    /// this stops 12 exports, four at a time, spread over 0.8% to 2.6%: seven
    /// of them in that range, the rest just outside it. That range holds idle
    /// only: under heavy load code review saw hangs anywhere from 0.20% to
    /// 6.0%, less often, and this test with #376 put back passed one of two
    /// loaded runs (it failed 3 of 3 idle and 3 of 3 inside a full
    /// `swift test`). So a pass on a busy or slow runner, CI included, does
    /// not show that #376 is gone. Idle and inside full runs here it caught
    /// #376 every time (3 of 3 each), which shows it catches it often there,
    /// not always.
    ///
    /// Each export has two deadlines. Getting to its stop point is export
    /// work like any other and has the usual `Deadline` (on a starved CI
    /// runner, run 50332201131, one 60 s deadline over the whole export ran
    /// out for four exports at once, none of them in a read). The Stop, which
    /// is what is tested, has its own from the moment it is sent. The whole
    /// test is held to `stopBudget`, so it never holds the video gate longer.
    @Test func stoppingNeverLeavesAnExportWaiting() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            try await Deadline.run("stopping \(Self.stopCount) exports", seconds: Self.stopBudget) {
                let source = root.appending(path: "long.mov")
                try await SyntheticVideo.write(to: source, options: .init(width: 640, height: 360, seconds: 20,
                                                                          framesPerSecond: 30, toneFrequency: 300))
                let width = 4
                for round in 0..<(Self.stopCount / width) {
                    try await withThrowingTaskGroup(of: Void.self) { group in
                        for index in 0..<width {
                            let stopAt = 0.008 + 0.018 * Double(round * width + index) / Double(Self.stopCount - 1)
                            let url = root.appending(path: "stopped-\(round)-\(index).mov")
                            group.addTask { try await Self.stop(source, to: url, at: stopAt) }
                        }
                        try await group.waitForAll()
                    }
                }
            }
            #expect(try FileManager.default.contentsOfDirectory(atPath: root.path) == ["long.mov"])
        }
    }

    static let stopCount = 12

    /// The most `stoppingNeverLeavesAnExportWaiting` may take, and so hold the
    /// video gate (plus its stack sample if it runs out). Each step has its
    /// own deadline; this keeps their sum bounded. On CI run 50332201131 the
    /// clip and a round of four Stops at 0.2% to 2.5% took about 81 s, and the
    /// old test's next round ran out of its 60 s, a floor for that round. If
    /// each later round here took that long, this test would come to about
    /// 3.5 minutes there: an estimate, not a floor or a measurement for this
    /// test. Its rounds stop earlier (at most 16 frames against that round's
    /// 19 to 33), which points to shorter ones, and its third round has no CI
    /// figure at all. `.videoTimeLimit` allows for the full budget.
    static let stopBudget: Double = 420

    /// Exports `source` to `url`, stops it once its progress passes `stopAt`,
    /// and expects it to end with `CancellationError` and leave no file, the
    /// Stop under a deadline of its own.
    static func stop(_ source: URL, to url: URL, at stopAt: Double) async throws {
        let progressed = AsyncStream<Void>.makeStream()
        let task = Task {
            // An export that fails before `stopAt` ends the wait too.
            defer { progressed.continuation.finish() }
            try await exporter.export(source: source, edits: .none, values: SidecarValues(),
                                      settings: .init(size: .original), metadata: .none,
                                      to: url, replacing: false) { fraction in
                if fraction > stopAt { progressed.continuation.yield() }
            }
        }
        try await Deadline.run("exporting \(url.lastPathComponent) to \(stopAt)", onTimeout: { task.cancel() }) {
            for await _ in progressed.stream { break }
        }
        task.cancel()
        // A Stop that never ends fails here by name: the #376 hang.
        _ = try await Deadline.run("stopping \(url.lastPathComponent) at \(stopAt)") {
            await #expect(throws: CancellationError.self) { try await task.value }
        }
        // No file, and none of the hidden ones the export writes
        // beside it (`….partial`, AVFoundation's `….partial.sb-…`).
        let names = try FileManager.default.contentsOfDirectory(atPath: url.deletingLastPathComponent().path)
        #expect(!names.contains(url.lastPathComponent))
        #expect(!names.contains { $0.hasPrefix(".\(url.lastPathComponent).") },
                "\(names.filter { $0.hasPrefix(".") })")
    }

    /// Issue #376: a Stop ends and leaves nothing though AVFoundation never
    /// finishes cancelling the readers, as on CI run 51114543972, where three
    /// exports waited in `cancelReading` for good and held every thread of
    /// Swift's cooperative pool. That happens inside Core Media and could not
    /// be brought about here, so the cancel is replaced by one that waits
    /// until the Stop is over, and the time allowed for it cut short. The Stop
    /// is sent from the picture's own pump, so it lands within the clip, with
    /// both readers still reading. That they were left behind is logged.
    @Test func aStopEndsThoughTheReadersDoNot() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let source = root.appending(path: "long.mov")
            try await SyntheticVideo.write(to: source, options: .init(width: 640, height: 360, seconds: 20,
                                                                      framesPerSecond: 30, toneFrequency: 300))
            let stopIsOver = DispatchSemaphore(value: 0)
            let cancels = AsyncStream<String>.makeStream()
            var exporter = VideoExporter()
            exporter.readerTeardown.grace = 0.1
            exporter.readerTeardown.cancelReading = { reader in
                stopIsOver.wait()
                reader.cancelReading()
                cancels.continuation.yield(String(cString: __dispatch_queue_get_label(nil)))
            }
            // One for each reader, whatever fails, so none is left waiting.
            let release = { @Sendable in for _ in 0..<2 { stopIsOver.signal() } }

            let started = Date()
            let running = OSAllocatedUnfairLock<Task<Void, any Error>?>(initialState: nil)
            let task = Task { [exporter] in
                try await exporter.export(source: source, edits: .none, values: SidecarValues(),
                                          settings: .init(size: .original), metadata: .none,
                                          to: root.appending(path: "stopped.mov"), replacing: false) { fraction in
                    if fraction > 0.01 { running.withLock { $0 }?.cancel() }
                }
            }
            running.withLock { $0 = task }
            do {
                _ = try await Deadline.run("stopping an export whose readers don't stop") {
                    await #expect(throws: CancellationError.self) { try await task.value }
                }
            } catch {
                release()
                throw error
            }
            #expect(try FileManager.default.contentsOfDirectory(atPath: root.path) == ["long.mov"])

            // The picture's reader and the sound's are cancelled all the same,
            // off the cooperative pool.
            release()
            let queues = try await Deadline.run("cancelling the readers after the Stop") {
                var labels: [String] = []
                for await label in cancels.stream {
                    labels.append(label)
                    if labels.count == 2 { break }
                }
                return labels
            }
            #expect(queues == [ReaderTeardown.queueLabel, ReaderTeardown.queueLabel])

            // The limit in the line is this test's own, so no other export's matches.
            try await Deadline.run("reading the log line about the readers left behind") {
                while try !Self.logged("had not stopped 0.1 s after it was cancelled", since: started) {
                    try await Task.sleep(for: .milliseconds(100))
                }
            }
        }
    }

    /// Issue #376 (QA Q1): an export whose source can't be read part-way
    /// throws, ends and leaves no file. The clip's middle fifth is
    /// overwritten, so its sound stops decoding there, after the readers and
    /// the writer have started. `Failure.failed` comes only from `Transcode`,
    /// whose `run` takes the export apart for anything thrown inside it, so
    /// expecting it shows that path was taken.
    ///
    /// Not caught: a missing teardown. `export` removes its hidden file
    /// itself, and the readers have both ended by then (the picture's reads on
    /// to the end of the clip). The next test is for that.
    @Test func aSourceThatFailsPartWayLeavesNothing() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let source = root.appending(path: "damaged.mov")
            try await SyntheticVideo.write(to: source, options: .init(width: 640, height: 360, seconds: 4,
                                                                      framesPerSecond: 30, toneFrequency: 300))
            // The media is there; the index, at the end of the file, stays whole.
            // Without sound this would not fail: AVFoundation leaves out the
            // frames it can't decode and says nothing.
            var bytes = try Data(contentsOf: source)
            let middle = (bytes.count * 2 / 5)..<(bytes.count * 3 / 5)
            bytes.replaceSubrange(middle, with: Data(repeating: 0xFF, count: middle.count))
            try bytes.write(to: source)

            // Whether the hidden file was there while frames were written.
            let wrote = OSAllocatedUnfairLock(initialState: false)
            let failure = try await Deadline.run("exporting a clip damaged part-way") {
                await #expect(throws: VideoExporter.Failure.self) {
                    try await Self.exporter.export(source: source, edits: .none, values: SidecarValues(),
                                                   settings: .init(size: .original), metadata: .none,
                                                   to: root.appending(path: "out.mov"), replacing: false) { _ in
                        let names = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
                        if names.contains(where: { $0.hasPrefix(".out.mov.") }) { wrote.withLock { $0 = true } }
                    }
                }
            }
            #expect(Self.isReadOrWriteFailure(failure), "\(String(describing: failure))")
            #expect(wrote.withLock { $0 }, "it failed after it had started writing")
            #expect(try FileManager.default.contentsOfDirectory(atPath: root.path) == ["damaged.mov"])
        }
    }

    /// Issue #376 (QA Q1): an export that fails with a reader still reading
    /// has that reader cancelled, off the cooperative pool, before it ends,
    /// and leaves no file. The clip's sound is in a format no decoder exists
    /// for, so the sound's reader refuses to start when the picture's already
    /// has, and nothing has read from that one yet, so it can't have ended.
    /// Without the teardown no reader is cancelled and this fails.
    ///
    /// Not caught: a missing `cancelWriting`, since `export` removes the
    /// hidden file itself. Nor does it fail part-way through the clip; that
    /// is the test above.
    @Test func aFailureCancelsTheReaderStillReading() async throws {
        try await RepositoryFiles.withTemporaryDirectory { root in
            let source = root.appending(path: "undecodable.mov")
            let noSuchFormat: AudioFormatID = 0x7A7A_7A7A   // 'zzzz'
            try await SyntheticVideo.write(to: source, options: .init(seconds: 1, passthroughAudio: [noSuchFormat]))
            struct Cancel: Equatable {
                var isPicture: Bool
                var queue: String
            }
            let cancels = OSAllocatedUnfairLock<[Cancel]>(initialState: [])
            var exporter = VideoExporter()
            // Longer than the deadline below, so the export can't end before a
            // slow cancel is recorded, and one that never returns fails there
            // by name, with stacks, not as a missing teardown.
            exporter.readerTeardown.grace = 2 * Deadline.seconds
            exporter.readerTeardown.cancelReading = { reader in
                reader.cancelReading()
                let cancel = Cancel(isPicture: reader.outputs.first is AVAssetReaderVideoCompositionOutput,
                                    queue: String(cString: __dispatch_queue_get_label(nil)))
                cancels.withLock { $0.append(cancel) }
            }
            let failure = try await Deadline.run("exporting a clip whose sound can't be decoded") { [exporter] in
                await #expect(throws: VideoExporter.Failure.self) {
                    try await exporter.export(source: source, edits: .none, values: SidecarValues(),
                                              settings: .init(size: .original), metadata: .none,
                                              to: root.appending(path: "out.mov"), replacing: false)
                }
            }
            #expect(Self.isReadOrWriteFailure(failure), "\(String(describing: failure))")
            #expect(cancels.withLock { $0 } == [Cancel(isPicture: true, queue: ReaderTeardown.queueLabel)])
            #expect(try FileManager.default.contentsOfDirectory(atPath: root.path) == ["undecodable.mov"])
        }
    }

    /// `Failure.failed`, whatever AVFoundation's words for it.
    private static func isReadOrWriteFailure(_ failure: VideoExporter.Failure?) -> Bool {
        if case .failed = failure { true } else { false }
    }

    /// Whether this process logged `text` under "video". The log daemon may
    /// take a while to have a new line, so the caller asks again.
    private static func logged(_ text: String, since date: Date) throws -> Bool {
        let store = try OSLogStore(scope: .currentProcessIdentifier)
        return try store.getEntries(at: store.position(date: date),
                                    matching: NSPredicate(format: "subsystem == %@ AND category == %@",
                                                          AppBranding.bundleIdentifier, "video"))
            .contains { $0.composedMessage.contains(text) }
    }

    /// AC12 (R17, owner ruling 2026-12-08): with no remembered choice the
    /// format is MOV; after an MP4 export it is MP4, and so on.
    @Test func theFirstExportIsMOVAndTheLastChoiceIsKept() throws {
        let suite = "VideoExportTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(VideoExportSettings.defaultsKey == "export.video")
        #expect(VideoExportSettings().format == .mov)
        #expect(VideoExportSettings.remembered(in: defaults).format == .mov)
        var chosen = VideoExportSettings.remembered(in: defaults)
        chosen.format = .mp4
        chosen.codec = .hevc
        chosen.remember(in: defaults)
        #expect(VideoExportSettings.remembered(in: defaults) == chosen)
        chosen.format = .mov
        chosen.remember(in: defaults)
        #expect(VideoExportSettings.remembered(in: defaults).format == .mov)
        // A stored value this build can't read starts over.
        defaults.set("not json", forKey: VideoExportSettings.defaultsKey)
        #expect(VideoExportSettings.remembered(in: defaults) == VideoExportSettings())
    }

    /// Design §17.1: the sheet names MP4's gaps only while Format is MP4 and
    /// Include keeps keywords, camera and date.
    @Test func onlyMP4AtTheFullerLevelsLosesMetadata() {
        let mp4 = VideoExportSettings(format: .mp4)
        let mov = VideoExportSettings(format: .mov)
        #expect(mp4.losesMetadata(at: .all) && mp4.losesMetadata(at: .noLocation))
        #expect(!mp4.losesMetadata(at: .copyright) && !mp4.losesMetadata(at: .none))
        #expect(ExportSettings.Metadata.allCases.allSatisfy { !mov.losesMetadata(at: $0) })
    }

    @Test func settingsDecodeWithDefaults() throws {
        #expect(try VideoExportSettings.decode(from: "{}") == VideoExportSettings())
        #expect(try VideoExportSettings.decode(from: "{}").format == .mov)
        #expect(try VideoExportSettings.decode(from: #"{"format":"mkv","codec":"av1","size":"hd720"}"#)
            == VideoExportSettings(size: .hd720))
        let settings = VideoExportSettings(format: .mov, codec: .hevc, size: .uhd2160, quality: .small)
        #expect(try VideoExportSettings.decode(from: settings.jsonString()) == settings)
        // Smaller quality, fewer bits; HEVC fewer than H.264.
        let size = CGSize(width: 1920, height: 1080)
        let high = VideoExportSettings(quality: .high).videoBitRate(for: size, framesPerSecond: 30)
        let small = VideoExportSettings(quality: .small).videoBitRate(for: size, framesPerSecond: 30)
        let hevc = VideoExportSettings(codec: .hevc, quality: .high).videoBitRate(for: size, framesPerSecond: 30)
        #expect(small < high && hevc < high)
    }
}
