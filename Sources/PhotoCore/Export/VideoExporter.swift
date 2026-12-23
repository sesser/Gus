import AVFoundation
import Foundation
import os
import VideoToolbox

/// Writes one video with its edits (video-editing-export PRD R16 to R25):
/// the trimmed range, re-encoded so the trim is exact to the frame, at the
/// chosen size and quality, as 8-bit standard dynamic range.
///
/// The picture goes through an `AVVideoComposition` with Rec. 709 color
/// properties. An HDR source (HLG, PQ, an iPhone's Dolby Vision on HLG) goes
/// through `VideoFrameCompositor` instead, which converts it to SDR the same
/// way for every frame (issue #373). A video with a look takes the loupe's
/// composition (`VideoLookRenderer`, issue #369), which converts as this
/// one does and then renders the look on each frame. The composition takes
/// the source's frame
/// timing (`sourceTrackIDForFrameTiming`), so a variable frame rate stays as
/// it is.
/// The sound is the video's audio edit (`VideoSound`, issue #370, the
/// loupe's): the original's enabled audio tracks mixed, as QuickTime Player
/// plays them, and the added file, each at its level, re-encoded as AAC; no
/// audio track when nothing is heard.
///
/// The file is written under a hidden name beside its destination and moved
/// into place when complete; a failure or Stop leaves nothing (R24).
public struct VideoExporter: Sendable {
    public enum Failure: Error, Equatable {
        /// The original has no picture to export.
        case noVideoTrack
        /// The trimmed range holds no frame.
        case emptyRange
        /// AVFoundation can't convert this picture or sound to the chosen format.
        case unsupported
        /// AVFoundation could not read or write it; its reason, when it gave one.
        case failed(String?)
        /// The added audio file's copy is not in the library (issue #370).
        case missingAudioFile
    }

    private static let log = Logger(subsystem: AppBranding.bundleIdentifier, category: "export")

    /// Renders looks; its look-up tables are the library's.
    public let looks: VideoLookRenderer
    /// Where an added audio file's copy is read (the library's store).
    public let audioFiles: AudioFileStore?
    /// Stops the readers of an export that ends early.
    var readerTeardown = ReaderTeardown()

    /// - Parameters:
    ///   - lookTables: Where a look's table is read (the library's store);
    ///     without one a look renders without its table, as a photo's does.
    ///   - audioFiles: Where an added audio file is read (the library's
    ///     store); without one a video with an added file fails
    ///     (`missingAudioFile`) rather than be written without it.
    public init(lookTables: LookTableStore? = nil, audioFiles: AudioFileStore? = nil) {
        looks = VideoLookRenderer(lookTables: lookTables)
        self.audioFiles = audioFiles
    }

    /// Writes `source` with `edits` to `url` (replacing what is there only
    /// when `replacing`). `progress` gets 0 … 1 through the range, from the
    /// export's own queues.
    public func export(source: URL, edits: VideoEdits, values: SidecarValues, settings: VideoExportSettings,
                       metadata: ExportSettings.Metadata, to url: URL, replacing: Bool,
                       progress: @escaping @Sendable (Double) -> Void = { _ in }) async throws {
        let asset = AVURLAsset(url: source, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        let (duration, tracks, sourceMetadata, creationDate) = try await asset.load(.duration, .tracks, .metadata,
                                                                                    .creationDate)
        guard let videoTrack = tracks.first(where: { $0.mediaType == .video }) else { throw Failure.noVideoTrack }
        let range = edits.trim?.range(in: duration) ?? CMTimeRange(start: .zero, duration: duration)
        guard range.duration > .zero else { throw Failure.emptyRange }
        try Task.checkCancellation()

        let composition = if let look = edits.look {
            try await looks.composition(for: asset, look: look.adjustments)
        } else {
            try await Self.composition(for: asset, track: videoTrack)
        }
        let frameRate = try await videoTrack.load(.nominalFrameRate)
        let outputSize = settings.outputSize(for: composition.renderSize)
        let sound: VideoSound.Export?
        do {
            sound = try await VideoSound.export(of: asset, range: range, audio: edits.audio, store: audioFiles)
        } catch VideoSound.Failure.missingAddedFile {
            throw Failure.missingAudioFile
        }
        let audioFormat = try await Self.audioFormat(of: sound?.tracks ?? [])
        let items = await ExportVideoMetadata.items(source: sourceMetadata, creationDate: creationDate, values: values,
                                                    level: metadata, format: settings.format)
        try Task.checkCancellation()

        let fileManager = FileManager.default
        // A hidden name next to the target, so the move is a rename on the same volume.
        let temporary = url.deletingLastPathComponent()
            .appending(path: ".\(url.lastPathComponent).\(UUID().uuidString).partial", directoryHint: .notDirectory)
        defer { Self.removeLeftovers(of: temporary) }

        let session = try Transcode(asset: asset, range: range, videoTrack: videoTrack, composition: composition,
                                    sound: sound, audioFormat: audioFormat, outputSize: outputSize,
                                    frameRate: Double(frameRate), settings: settings, metadata: items,
                                    fileType: settings.format == .mp4 ? .mp4 : .mov, to: temporary,
                                    readerTeardown: readerTeardown)
        try await withTaskCancellationHandler {
            try await session.run(progress: progress)
        } onCancel: {
            session.cancel()
        }
        try Task.checkCancellation()
        if replacing, fileManager.fileExists(atPath: url.path) {
            _ = try fileManager.replaceItemAt(url, withItemAt: temporary)
        } else {
            try fileManager.moveItem(at: temporary, to: url)
        }
    }

    /// Removes the hidden file and what AVFoundation saves beside it under
    /// names that start with it (`….partial.sb-…`), which a cancelled writer
    /// leaves for a moment after `cancelWriting`.
    static func removeLeftovers(of temporary: URL) {
        let fileManager = FileManager.default
        try? fileManager.removeItem(at: temporary)
        let folder = temporary.deletingLastPathComponent()
        let prefix = temporary.lastPathComponent
        for name in (try? fileManager.contentsOfDirectory(atPath: folder.path)) ?? [] where name.hasPrefix(prefix) {
            try? fileManager.removeItem(at: folder.appending(path: name, directoryHint: .notDirectory))
        }
    }

    /// The source's picture, upright, converted to Rec. 709 SDR, at the
    /// source's own frame times. An SDR source is converted by AVFoundation,
    /// as slice 1 shipped; an HDR source by `VideoFrameCompositor`.
    static func composition(for asset: AVAsset, track: AVAssetTrack) async throws -> AVMutableVideoComposition {
        let composition: AVMutableVideoComposition
        if try await VideoFrameCompositor.isHDR(track) {
            composition = try await VideoFrameCompositor.composition(for: asset, track: track)
        } else {
            composition = try await AVMutableVideoComposition.videoComposition(withPropertiesOf: asset)
            composition.colorPrimaries = AVVideoColorPrimaries_ITU_R_709_2
            composition.colorTransferFunction = AVVideoTransferFunction_ITU_R_709_2
            composition.colorYCbCrMatrix = AVVideoYCbCrMatrix_ITU_R_709_2
            composition.sourceTrackIDForFrameTiming = track.trackID
        }
        try await fillRenderSize(of: composition, track: track)
        return composition
    }

    /// Gives `composition` the track's upright size when AVFoundation left
    /// its render size empty.
    static func fillRenderSize(of composition: AVMutableVideoComposition, track: AVAssetTrack) async throws {
        guard composition.renderSize.width < 1 || composition.renderSize.height < 1 else { return }
        let (size, transform) = try await track.load(.naturalSize, .preferredTransform)
        let shown = size.applying(transform)
        composition.renderSize = CGSize(width: abs(shown.width), height: abs(shown.height))
    }

    /// The channel count and sample rate the sound is mixed to: stereo at
    /// most, at `writtenRate` of the first track's rate (the original's,
    /// else the added file's). Nil without sound.
    static func audioFormat(of tracks: [AVAssetTrack]) async throws -> (channels: Int, sampleRate: Double)? {
        guard let first = tracks.first else { return nil }
        var channels = 1
        var firstRate: Double?
        for track in tracks {
            for description in try await track.load(.formatDescriptions) {
                guard let basic = CMAudioFormatDescriptionGetStreamBasicDescription(description)?.pointee else { continue }
                channels = max(channels, Int(basic.mChannelsPerFrame))
                if track == first { firstRate = basic.mSampleRate }
            }
        }
        return (min(channels, 2), writtenRate(for: firstRate))
    }

    /// The rate the export's AAC is written at for a first track at `rate`:
    /// 44.1 kHz for 44.1 kHz, else 48 kHz. Below 44.1 kHz the encoder
    /// refuses the bit rates `VideoExportSettings.audioBitRate` asks for
    /// (256 kbps stereo or 128 kbps mono at High, 64 kbps mono at Small at
    /// 16 kHz: "Cannot Encode Media", QA Q1, issue #370). Between 44.1 and
    /// 48 kHz (47.952 kHz from a pulled-down recording, say) AAC has no such
    /// rate, and `AVAssetWriterInput` raises an Objective-C exception for it
    /// that no Swift code can catch (code review C5). The reader's output
    /// resamples, so no source loses anything.
    static func writtenRate(for rate: Double?) -> Double {
        rate == 44_100 ? 44_100 : 48_000
    }
}

/// One export's readers and writer. The picture is read from the source,
/// the sound from `VideoSound`'s composition, which holds it at the
/// source's own times, so both start at the in point. AVFoundation's
/// readers, writer and their inputs and outputs are not `Sendable`; this
/// object owns them, and each output-input pair is only touched on its own
/// serial queue (the writer's `requestMediaDataWhenReady`) while it is
/// pumped, and by `run` before and after; an export that ends early is taken
/// apart on one more queue (`ReaderTeardown`), after which `run` touches nothing.
/// `cancel` only sets a locked flag, from any thread. That is the whole of
/// the sharing, hence `@unchecked Sendable`.
///
/// `cancel` must not call `cancelReading` itself: AVFoundation forbids it
/// while `copyNextSampleBuffer` runs on another thread (`AVAssetReader.h`),
/// and doing so left a pump waiting in `copyNextSampleBuffer` for good or
/// crashed it (issue #376). The pumps see the flag before their next read
/// and stop; `run` has the readers cancelled once both have returned.
final class Transcode: @unchecked Sendable {
    private let reader: AVAssetReader
    private let soundReader: AVAssetReader?
    private let writer: AVAssetWriter
    private let video: (output: AVAssetReaderOutput, input: AVAssetWriterInput)
    private let audio: (output: AVAssetReaderOutput, input: AVAssetWriterInput)?
    private let range: CMTimeRange
    private let cancelled = OSAllocatedUnfairLock(initialState: false)
    private let readerTeardown: ReaderTeardown

    init(asset: AVAsset, range: CMTimeRange, videoTrack: AVAssetTrack, composition: AVVideoComposition,
         sound: VideoSound.Export?, audioFormat: (channels: Int, sampleRate: Double)?, outputSize: CGSize,
         frameRate: Double, settings: VideoExportSettings, metadata: [AVMetadataItem], fileType: AVFileType,
         to url: URL, readerTeardown: ReaderTeardown) throws {
        self.range = range
        self.readerTeardown = readerTeardown
        reader = try AVAssetReader(asset: asset)
        reader.timeRange = range
        let videoOutput = AVAssetReaderVideoCompositionOutput(videoTracks: [videoTrack], videoSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
        ])
        videoOutput.videoComposition = composition
        videoOutput.alwaysCopiesSampleData = false
        guard reader.canAdd(videoOutput) else { throw VideoExporter.Failure.unsupported }
        reader.add(videoOutput)

        writer = try AVAssetWriter(outputURL: url, fileType: fileType)
        writer.shouldOptimizeForNetworkUse = true
        writer.metadata = metadata
        let codec: AVVideoCodecType = settings.codec == .hevc ? .hevc : .h264
        var compression: [String: Any] = [
            AVVideoAverageBitRateKey: settings.videoBitRate(for: outputSize, framesPerSecond: frameRate),
            AVVideoExpectedSourceFrameRateKey: frameRate > 0 ? frameRate : 30,
            // 8-bit (R23): H.264 High, HEVC Main.
            AVVideoProfileLevelKey: settings.codec == .hevc ? kVTProfileLevel_HEVC_Main_AutoLevel as String
                                                            : AVVideoProfileLevelH264HighAutoLevel,
        ]
        if settings.codec == .h264 { compression[AVVideoH264EntropyModeKey] = AVVideoH264EntropyModeCABAC }
        let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: codec,
            AVVideoWidthKey: Int(outputSize.width), AVVideoHeightKey: Int(outputSize.height),
            AVVideoScalingModeKey: AVVideoScalingModeResizeAspectFill,
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
            ],
            AVVideoCompressionPropertiesKey: compression,
        ])
        videoInput.expectsMediaDataInRealTime = false
        guard writer.canAdd(videoInput) else { throw VideoExporter.Failure.unsupported }
        writer.add(videoInput)
        video = (videoOutput, videoInput)

        if let audioFormat, let sound, !sound.tracks.isEmpty {
            let soundReader = try AVAssetReader(asset: sound.asset)
            soundReader.timeRange = range
            let audioOutput = AVAssetReaderAudioMixOutput(audioTracks: sound.tracks, audioSettings: [
                AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true,
                AVLinearPCMIsNonInterleaved: false, AVLinearPCMIsBigEndianKey: false,
                AVSampleRateKey: audioFormat.sampleRate, AVNumberOfChannelsKey: audioFormat.channels,
            ])
            audioOutput.audioMix = sound.mix
            audioOutput.alwaysCopiesSampleData = false
            let audioInput = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: audioFormat.sampleRate,
                AVNumberOfChannelsKey: audioFormat.channels,
                AVEncoderBitRateKey: audioFormat.channels > 1 ? settings.audioBitRate : settings.audioBitRate / 2,
            ])
            audioInput.expectsMediaDataInRealTime = false
            guard soundReader.canAdd(audioOutput), writer.canAdd(audioInput) else {
                throw VideoExporter.Failure.unsupported
            }
            soundReader.add(audioOutput)
            writer.add(audioInput)
            audio = (audioOutput, audioInput)
            self.soundReader = soundReader
        } else {
            audio = nil
            soundReader = nil
        }
    }

    /// Stops the export at the pumps' next read (one frame or sound buffer
    /// at most). From any thread.
    func cancel() {
        cancelled.withLock { $0 = true }
    }

    private var isCancelled: Bool { cancelled.withLock { $0 } }

    func run(progress: @escaping @Sendable (Double) -> Void) async throws {
        do {
            try await transcode(progress: progress)
        } catch {
            await tearDown()
            throw error
        }
    }

    /// Reads and writes the whole range. Whatever it throws, it leaves the
    /// readers and the writer as they are, for `tearDown`, with no read in
    /// flight.
    private func transcode(progress: @escaping @Sendable (Double) -> Void) async throws {
        guard writer.startWriting() else { throw failure(writer.error) }
        guard reader.startReading() else { throw failure(reader.error) }
        if let soundReader, !soundReader.startReading() { throw failure(soundReader.error) }
        writer.startSession(atSourceTime: range.start)
        let start = range.start.seconds
        let length = max(range.duration.seconds, 0.001)
        async let pictures: Void = pump(video, label: "video") { time in
            progress(min(max((time.seconds - start) / length, 0), 1))
        }
        async let sound: Void = pumpSound()
        _ = await (pictures, sound)

        // Both pumps have returned, so no read is in flight.
        if isCancelled || Task.isCancelled { throw CancellationError() }
        for reader in [reader, soundReader].compactMap(\.self) where reader.status == .failed {
            throw failure(reader.error)
        }
        // The last frame lasts to the out point: the file is as long as the range.
        writer.endSession(atSourceTime: range.end)
        await writer.finishWriting()
        guard writer.status == .completed else { throw failure(writer.error) }
        progress(1)
    }

    /// Takes apart an export that ended early: the writer first, whose end is
    /// what lets its file be removed (R24), then the readers, which may not
    /// stop (`ReaderTeardown`).
    private func tearDown() async {
        await readerTeardown.run({ [self] in [reader, soundReader].compactMap(\.self) }, after: { [self] in
            writer.cancelWriting()
        })
    }

    private func pumpSound() async {
        guard let audio else { return }
        await pump(audio, label: "audio") { _ in }
    }

    /// Copies one output into its input until the output ends.
    private func pump(_ pair: (output: AVAssetReaderOutput, input: AVAssetWriterInput), label: String,
                      progress: @escaping @Sendable (CMTime) -> Void) async {
        let queue = DispatchQueue(label: "export.\(label)")
        let box = PumpBox(output: pair.output, input: pair.input)
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            box.input.requestMediaDataWhenReady(on: queue) { [self] in
                while box.input.isReadyForMoreMediaData {
                    guard !isCancelled, let buffer = box.output.copyNextSampleBuffer() else {
                        box.finish(continuation)
                        return
                    }
                    if !box.input.append(buffer) {
                        box.finish(continuation)
                        return
                    }
                    progress(CMSampleBufferGetPresentationTimeStamp(buffer))
                }
            }
        }
    }

    private func failure(_ error: (any Error)?) -> VideoExporter.Failure {
        .failed(error?.localizedDescription)
    }
}

/// One output and input pair, touched only on its pump's serial queue (see
/// `Transcode`), and whether the pump has finished, so its continuation is
/// resumed once.
private final class PumpBox: @unchecked Sendable {
    let output: AVAssetReaderOutput
    let input: AVAssetWriterInput
    private var finished = false

    init(output: AVAssetReaderOutput, input: AVAssetWriterInput) {
        self.output = output
        self.input = input
    }

    func finish(_ continuation: CheckedContinuation<Void, Never>) {
        guard !finished else { return }
        finished = true
        input.markAsFinished()
        continuation.resume()
    }
}
