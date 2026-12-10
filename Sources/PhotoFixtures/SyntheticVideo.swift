import AVFoundation
import CoreGraphics
import CoreVideo
import Foundation
import VideoToolbox

/// Short generated clips for tests: each frame is a `SyntheticImages`
/// pattern, so different seeds give different content, or (with
/// `indexedFrames`) two flat halves that say which frame it is
/// (`frameIndex(of:)`).
public enum SyntheticVideo {
    public struct Options: Sendable {
        public var width: Int
        public var height: Int
        public var seconds: Double
        public var framesPerSecond: Int
        public var seed: UInt64
        /// ISO 8601, e.g. "2024-05-01T10:00:00+02:00".
        public var creationDate: String?
        public var make: String?
        public var model: String?
        /// ISO 6709, e.g. "+37.3317-122.0302+012.000/".
        public var location: String?
        /// Presentation times in seconds, in order, for a variable frame rate;
        /// nil: `framesPerSecond` for `seconds`. The last frame lasts as long
        /// as the one before it.
        public var frameTimes: [Double]?
        /// Frames as `frameIndex(of:)` reads them back, instead of patterns.
        public var indexedFrames: Bool
        /// A sine tone of this frequency on a stereo AAC track; nil: no sound.
        public var toneFrequency: Double?
        /// Source times in seconds where the tone sounds for `burstLength`,
        /// with silence between, so a test can find them in an export; nil:
        /// the tone throughout.
        public var toneBursts: [Double]?
        public static let burstLength = 0.05
        /// The tone track's sample rate (a phone or dictation app may record
        /// 16 or 22.05 kHz).
        public var toneSampleRate: Int
        /// The track's preferred transform turns the picture a quarter turn,
        /// as a phone held upright records: shown `height` × `width`.
        public var rotated: Bool
        /// HEVC Main 10, BT.2020 primaries and the HLG transfer function, as
        /// an iPhone records HDR (without Dolby Vision metadata).
        public var hdr: Bool
        /// With `hdr`: the PQ transfer function (SMPTE ST 2084, as HDR10)
        /// instead of HLG.
        public var pq: Bool
        /// With `hdr`: the top quarter of the ramp is black, so a test can
        /// tell a mirrored picture from a turned one.
        public var marked: Bool

        public init(width: Int = 320, height: Int = 240, seconds: Double = 2, framesPerSecond: Int = 10, seed: UInt64 = 1,
                    creationDate: String? = nil, make: String? = nil, model: String? = nil, location: String? = nil,
                    frameTimes: [Double]? = nil, indexedFrames: Bool = false, toneFrequency: Double? = nil,
                    toneBursts: [Double]? = nil, toneSampleRate: Int = 48_000, rotated: Bool = false,
                    hdr: Bool = false, pq: Bool = false, marked: Bool = false) {
            self.width = width
            self.height = height
            self.seconds = seconds
            self.framesPerSecond = framesPerSecond
            self.seed = seed
            self.creationDate = creationDate
            self.make = make
            self.model = model
            self.location = location
            self.frameTimes = frameTimes
            self.indexedFrames = indexedFrames
            self.toneFrequency = toneFrequency
            self.toneBursts = toneBursts
            self.toneSampleRate = toneSampleRate
            self.rotated = rotated
            self.hdr = hdr
            self.pq = pq
            self.marked = marked
        }

        /// Each frame's presentation time and duration, in 1/600 s.
        var timing: [(start: Int64, duration: Int64)] {
            let scale = 600.0
            if let frameTimes, !frameTimes.isEmpty {
                let starts = frameTimes.map { Int64(($0 * scale).rounded()) }
                return starts.indices.map { index in
                    let next = index + 1 < starts.count ? starts[index + 1]
                        : starts[index] + (index > 0 ? starts[index] - starts[index - 1] : Int64(scale / 30))
                    return (starts[index], next - starts[index])
                }
            }
            let count = max(1, Int(seconds * Double(framesPerSecond)))
            let step = Int64(scale) / Int64(framesPerSecond)
            return (0..<count).map { (Int64($0) * step, step) }
        }
    }

    public static let timescale: CMTimeScale = 600

    public static func write(to url: URL, options: Options = Options()) async throws {
        try? FileManager.default.removeItem(at: url)
        let type: AVFileType = url.pathExtension.lowercased() == "mp4" ? .mp4 : .mov
        let writer = try AVAssetWriter(outputURL: url, fileType: type)
        var settings: [String: Any] = [
            AVVideoCodecKey: options.hdr ? AVVideoCodecType.hevc : AVVideoCodecType.h264,
            AVVideoWidthKey: options.width, AVVideoHeightKey: options.height,
        ]
        if options.hdr {
            settings[AVVideoColorPropertiesKey] = [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_2020,
                AVVideoTransferFunctionKey: options.pq ? AVVideoTransferFunction_SMPTE_ST_2084_PQ
                                                       : AVVideoTransferFunction_ITU_R_2100_HLG,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_2020,
            ]
            settings[AVVideoCompressionPropertiesKey] = [
                AVVideoProfileLevelKey: kVTProfileLevel_HEVC_Main10_AutoLevel as String,
            ]
        }
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        input.expectsMediaDataInRealTime = false
        input.mediaTimeScale = timescale
        if options.rotated {
            input.transform = CGAffineTransform(rotationAngle: .pi / 2)
        }
        let format = options.hdr ? kCVPixelFormatType_64RGBAHalf : kCVPixelFormatType_32BGRA
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: format,
            kCVPixelBufferWidthKey as String: options.width, kCVPixelBufferHeightKey as String: options.height,
        ])
        writer.add(input)
        var audio: AVAssetWriterInput?
        if options.toneFrequency != nil {
            let audioInput = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: options.toneSampleRate, AVNumberOfChannelsKey: 2,
                // What AAC accepts at the low rates too.
                AVEncoderBitRateKey: options.toneSampleRate >= 44_100 ? 128_000 : 48_000,
            ])
            audioInput.expectsMediaDataInRealTime = false
            writer.add(audioInput)
            audio = audioInput
        }
        writer.metadata = metadataItems(options)
        guard writer.startWriting() else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        writer.startSession(atSourceTime: .zero)

        let timing = options.timing
        let clipEnd = timing.last.map { $0.start + $0.duration } ?? 0
        var tone = options.toneFrequency.map {
            ToneWriter(frequency: $0, seconds: Double(clipEnd) / Double(timescale), bursts: options.toneBursts,
                       rate: options.toneSampleRate)
        }
        // Interleaved by time: the writer holds one input back while the other lags.
        var next = 0
        while next < timing.count || !(tone?.isFinished ?? true) {
            let videoTime = next < timing.count ? Double(timing[next].start) / Double(timescale) : .infinity
            if next < timing.count, input.isReadyForMoreMediaData, videoTime <= (tone?.time ?? .infinity) + 0.25 {
                guard let pool = adaptor.pixelBufferPool else { throw CocoaError(.fileWriteUnknown) }
                var buffer: CVPixelBuffer?
                CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
                guard let buffer else { throw CocoaError(.fileWriteUnknown) }
                if options.hdr {
                    fillHLG(buffer, index: next, options: options)
                } else {
                    try fill(buffer, index: next, options: options)
                }
                adaptor.append(buffer, withPresentationTime: CMTime(value: timing[next].start, timescale: timescale))
                next += 1
                if next == timing.count { input.markAsFinished() }
            } else if let audio, tone?.isFinished == false, audio.isReadyForMoreMediaData {
                try tone?.append(to: audio)
                if tone?.isFinished == true { audio.markAsFinished() }
            } else {
                try await Task.sleep(for: .milliseconds(2))
            }
        }
        writer.endSession(atSourceTime: CMTime(value: clipEnd, timescale: timescale))
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
    }

    // MARK: Frames

    /// The gray of each half of an indexed frame: ten levels, 24 apart.
    static func level(_ digit: Int) -> Int { 12 + 24 * digit }

    /// Which frame of an `indexedFrames` clip `image` is (up to 100 frames),
    /// read from the middle of its two halves; nil when it isn't one.
    public static func frameIndex(of image: CGImage) -> Int? {
        let width = image.width, height = image.height
        guard width >= 4, height >= 2,
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = context.data
        else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let pixels = data.assumingMemoryBound(to: UInt8.self)
        func digit(atX x: Int) -> Int? {
            let value = Int(pixels[(height / 2) * width * 4 + x * 4 + 1])
            let digit = Int((Double(value - 12) / 24).rounded())
            return (0...9).contains(digit) && abs(level(digit) - value) <= 11 ? digit : nil
        }
        guard let ones = digit(atX: width / 4), let tens = digit(atX: width * 3 / 4) else { return nil }
        return tens * 10 + ones
    }

    private static func fill(_ buffer: CVPixelBuffer, index: Int, options: Options) throws {
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        let context = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: options.width, height: options.height,
                                bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        guard let context else { throw CocoaError(.fileWriteUnknown) }
        if options.indexedFrames {
            let half = CGFloat(options.width) / 2
            for (digit, x) in [(index % 10, 0.0), (index / 10 % 10, half)] {
                let gray = CGFloat(level(digit)) / 255
                context.setFillColor(CGColor(srgbRed: gray, green: gray, blue: gray, alpha: 1))
                context.fill(CGRect(x: x, y: 0, width: half, height: CGFloat(options.height)))
            }
            return
        }
        guard let image = SyntheticImages.makeImage(width: options.width, height: options.height,
                                                    seed: options.seed &+ UInt64(index)) else {
            throw CocoaError(.fileWriteUnknown)
        }
        context.draw(image, in: CGRect(x: 0, y: 0, width: options.width, height: options.height))
    }

    /// A horizontal ramp of HLG (or PQ) signal 0 … 1 (the buffer holds
    /// encoded values), so the brightest column is the format's peak; with
    /// `marked`, black across the top quarter.
    private static func fillHLG(_ buffer: CVPixelBuffer, index: Int, options: Options) {
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let base = CVPixelBufferGetBaseAddress(buffer)?.assumingMemoryBound(to: Float16.self) else { return }
        let stride = CVPixelBufferGetBytesPerRow(buffer) / MemoryLayout<Float16>.size
        for y in 0..<options.height {
            let isMark = options.marked && y < options.height / 4
            for x in 0..<options.width {
                let value = isMark ? 0 : Float16(Float(x) / Float(max(1, options.width - 1)))
                let pixel = y * stride + x * 4
                base[pixel] = value
                base[pixel + 1] = value
                base[pixel + 2] = value
                base[pixel + 3] = 1
            }
        }
        CVBufferSetAttachment(buffer, kCVImageBufferColorPrimariesKey, kCVImageBufferColorPrimaries_ITU_R_2020, .shouldPropagate)
        CVBufferSetAttachment(buffer, kCVImageBufferTransferFunctionKey,
                              options.pq ? kCVImageBufferTransferFunction_SMPTE_ST_2084_PQ
                                         : kCVImageBufferTransferFunction_ITU_R_2100_HLG,
                              .shouldPropagate)
    }

    // MARK: Sound

    /// A stereo sine tone, written in tenths of a second; with `bursts`,
    /// sounding only for `Options.burstLength` from each of those times.
    private struct ToneWriter {
        let frequency: Double
        let total: Int
        let bursts: [Range<Int>]?
        let rate: Int
        var written = 0

        init(frequency: Double, seconds: Double, bursts: [Double]?, rate: Int) {
            self.frequency = frequency
            self.rate = rate
            total = Int(seconds * Double(rate))
            let length = Int(Options.burstLength * Double(rate))
            self.bursts = bursts?.map { start in
                let first = Int((start * Double(rate)).rounded())
                return first..<(first + length)
            }
        }

        func sounds(at frame: Int) -> Bool {
            bursts?.contains { $0.contains(frame) } ?? true
        }

        var isFinished: Bool { written >= total }
        var time: Double { Double(written) / Double(rate) }

        mutating func append(to input: AVAssetWriterInput) throws {
            var format = AudioStreamBasicDescription(
                mSampleRate: Double(rate), mFormatID: kAudioFormatLinearPCM,
                mFormatFlags: kLinearPCMFormatFlagIsSignedInteger | kLinearPCMFormatFlagIsPacked,
                mBytesPerPacket: 4, mFramesPerPacket: 1, mBytesPerFrame: 4, mChannelsPerFrame: 2, mBitsPerChannel: 16,
                mReserved: 0)
            var description: CMAudioFormatDescription?
            CMAudioFormatDescriptionCreate(allocator: nil, asbd: &format, layoutSize: 0, layout: nil, magicCookieSize: 0,
                                           magicCookie: nil, extensions: nil, formatDescriptionOut: &description)
            guard let description else { throw CocoaError(.fileWriteUnknown) }
            let frames = min(rate / 10, total - written)
            var samples = [Int16](repeating: 0, count: frames * 2)
            for frame in 0..<frames {
                let value = sounds(at: written + frame)
                    ? Int16(sin(2 * .pi * frequency * Double(written + frame) / Double(rate)) * 8_000) : 0
                samples[frame * 2] = value
                samples[frame * 2 + 1] = value
            }
            var block: CMBlockBuffer?
            let bytes = samples.count * 2
            CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: bytes, blockAllocator: nil,
                                               customBlockSource: nil, offsetToData: 0, dataLength: bytes, flags: 0,
                                               blockBufferOut: &block)
            guard let block else { throw CocoaError(.fileWriteUnknown) }
            samples.withUnsafeBytes { _ = CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: block,
                                                                        offsetIntoDestination: 0, dataLength: bytes) }
            var sample: CMSampleBuffer?
            CMAudioSampleBufferCreateReadyWithPacketDescriptions(
                allocator: nil, dataBuffer: block, formatDescription: description, sampleCount: frames,
                presentationTimeStamp: CMTime(value: CMTimeValue(written), timescale: CMTimeScale(rate)),
                packetDescriptions: nil, sampleBufferOut: &sample)
            guard let sample else { throw CocoaError(.fileWriteUnknown) }
            input.append(sample)
            written += frames
        }
    }

    private static func metadataItems(_ options: Options) -> [AVMetadataItem] {
        var items: [AVMetadataItem] = []
        func add(_ identifier: AVMetadataIdentifier, _ value: String?) {
            guard let value else { return }
            let item = AVMutableMetadataItem()
            item.identifier = identifier
            item.value = value as NSString
            items.append(item)
        }
        add(.quickTimeMetadataCreationDate, options.creationDate)
        add(.commonIdentifierCreationDate, options.creationDate)
        add(.quickTimeMetadataMake, options.make)
        add(.quickTimeMetadataModel, options.model)
        add(.quickTimeMetadataLocationISO6709, options.location)
        return items
    }
}
