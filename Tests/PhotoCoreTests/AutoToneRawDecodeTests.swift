import CoreImage
import Foundation
import PhotoFixtures
import Testing
@testable import PhotoCore

/// Auto Tone on a raw the system decoder reads (issue #344, code review C10): the decoder keeps the range
/// above white for a stack with Highlights below 0 (`Adjustments.decodeSettings`), which is brighter in
/// the highlights than the decode at 0, and applies Exposure below 0 itself (issue #346). Auto's values
/// usually have Highlights below 0, so the loupe and export render them from that brighter decode, and
/// so must Auto Tone's measurement and check.
/// Every count here is taken through `PreviewGenerator.image`, the path the loupe and export take, one
/// decode per stack, never through Auto Tone's own shared decodes.
@Suite("Auto Tone on a raw's decodes", .serialized)
struct AutoToneRawDecodeTests {
    static let generator = PreviewGenerator(engine: ReferenceTests.engine)
    static let width = 1536, height = 1152

    /// A dark raw (a ramp from 0 to 4 % of white across the frame) with two bright patches at `level` of
    /// white, 1.5 % of the frame: the case the reviewer found (code review C10). The mosaic is computed,
    /// not drawn, so the file is the same bytes on every run.
    static func darkRaw(in folder: URL, level: Double, name: String = "dark") throws -> URL {
        let options = SyntheticDNG.Options(width: width, height: height, seed: 7, orientation: 1,
                                           scene: .testScene(.grayRamp), defaultCrop: nil)
        var mosaic = Data(count: width * height * 2)
        mosaic.withUnsafeMutableBytes { raw in
            let samples = raw.bindMemory(to: UInt16.self)
            for y in 0..<height {
                for x in 0..<width {
                    let inPatch = (x >= 600 && x < 760 && y >= 500 && y < 660) || (x >= 100 && x < 140 && y >= 100 && y < 140)
                    let value = inPatch ? level : 0.04 * Double(x) / Double(width)
                    samples[y * width + x] = UInt16((value * 65535).rounded())
                }
            }
        }
        let url = folder.appending(path: "\(name).dng")
        try SyntheticDNG.write(to: url, options: options, mosaic: mosaic)
        return url
    }

    /// The pixels `tone` newly clips on `url`, counted from the loupe's path: the baseline (the five Light
    /// values at 0, ruling 16) and the result, each rendered by `PreviewGenerator.image` at Auto Tone's size.
    static func newlyClipped(_ url: URL, _ tone: AutoTone, _ adjustments: Adjustments = Adjustments()) throws
        -> (count: Int, pixels: Int) {
        let engine = generator.engine
        let baseline = AutoTone.baseline(adjustments)
        var after = baseline
        tone.apply(to: &after)
        let before = try #require(PixelSample(try generator.image(source: url, stack: baseline.editStack,
                                                                  longEdge: AutoAdjuster.measureSize, draft: true),
                                              engine: engine)).clipped()
        let result = try #require(PixelSample(try generator.image(source: url, stack: after.editStack,
                                                                  longEdge: AutoAdjuster.measureSize, draft: true),
                                              engine: engine)).clipped()
        #expect(before.count == result.count)
        return (zip(result, before).filter { $0 && !$1 }.count, result.count)
    }

    @Test("C10: on a dark raw with bright patches, Auto's values newly clip no more than R1 allows in the loupe's render",
          arguments: [0.75, 0.85])
    func darkRawWithBrightPatches(_ level: Double) async throws {
        try await RepositoryFiles.withTemporaryDirectory { folder in
            let url = try Self.darkRaw(in: folder, level: level)
            try #require(SystemRAWDecoder.reads(url), "the case needs a raw the system decoder reads")
            let tone = try #require(try AutoAdjuster(generator: Self.generator).tone(source: url, adjustments: .none))
            // The case C10 is about: values that the loupe renders from the decode with the range above white.
            #expect(tone.highlights < 0 || tone.exposure < 0, "\(tone)")
            let counted = try Self.newlyClipped(url, tone)
            print("C10 level \(level): \(tone): \(counted.count) of \(counted.pixels) newly clipped")
            #expect(counted.count <= AutoTone.allowedNewlyClipped(in: counted.pixels), "\(tone)")
        }
    }

    @Test("C10: the model measures the decode its values render from, so the check has nothing to pull back")
    func theModelMeasuresItsOwnDecode() async throws {
        try await RepositoryFiles.withTemporaryDirectory { folder in
            let url = try Self.darkRaw(in: folder, level: 0.75)
            try #require(SystemRAWDecoder.reads(url))
            let generator = Self.generator
            let neutralized = AutoTone.neutralized(Adjustments()).editStack
            let allowed = AutoTone.allowedNewlyClipped(in: 256 * 192)
            // The model alone, measuring again from the brighter decode its values render from.
            let model = try #require(try AutoAdjuster.tone(
                adjustments: Adjustments(), engine: generator.engine, verifying: false,
                source: generator.sharedDecode(source: url, longEdge: AutoAdjuster.measureSize, draft: true)))
            #expect(model.highlights < 0, "\(model)")
            let modelCount = try Self.newlyClipped(url, model)
            #expect(modelCount.pixels == 49_152)
            #expect(modelCount.count <= allowed, "\(model)")
            // The model measured on the decode at 0 only (ce4e4cc's measurement): its values clip more than R1
            // allows once rendered from the decode they get, so the check would have had to pull them back.
            let standard = generator.sharedDecode(source: url, longEdge: AutoAdjuster.measureSize, draft: true)
            let standardModel = try #require(try AutoAdjuster.tone(adjustments: Adjustments(), engine: generator.engine,
                                                                   verifying: false) {
                try standard.image($0, decodedAs: neutralized)
            })
            #expect(try Self.newlyClipped(url, standardModel).count > allowed, "\(standardModel)")
            // Where the model is right the check changes nothing (AC14).
            #expect(try AutoAdjuster(generator: generator).tone(source: url, adjustments: .none) == model)
        }
    }

    /// Of the system raw: one decode for the baseline and Exposure above 0,
    /// one with extended range for negative Highlights, and one with the
    /// decoder's exposure for Exposure below 0 (issue #346).
    @Test("C10: each stack is rendered over the decode the loupe gives it; one per decode setting of a system raw, one of a JPEG")
    func sharedDecodesAreTheLoupesDecodes() async throws {
        try await RepositoryFiles.withTemporaryDirectory { folder in
            let raw = try Self.darkRaw(in: folder, level: 0.75)
            try #require(SystemRAWDecoder.reads(raw))
            let jpeg = folder.appending(path: "photo.jpg")
            try SyntheticImages.writeJPEG(to: jpeg, width: 640, height: 480, seed: 3)
            var baseline = Adjustments()
            baseline.tone.contrast = 10
            var recovering = baseline
            recovering.tone.highlights = -40
            recovering.tone.whites = -40
            var darker = baseline
            darker.exposure.ev = -0.5
            var brighter = baseline
            brighter.exposure.ev = 1
            brighter.tone.shadows = 40
            let stacks = [baseline, recovering, darker, brighter].map(\.editStack)
            for (url, decodes) in [(raw, 3), (jpeg, 1)] {
                let generator = Self.generator
                let shared = generator.sharedDecode(source: url, longEdge: AutoAdjuster.measureSize, draft: true)
                for stack in stacks {
                    let viaShared = try #require(PixelSample(try shared.image(stack), engine: generator.engine))
                    let viaLoupe = try #require(PixelSample(try generator.image(source: url, stack: stack,
                                                                                 longEdge: AutoAdjuster.measureSize,
                                                                                 draft: true), engine: generator.engine))
                    #expect(viaShared.rgba == viaLoupe.rgba, "\(url.lastPathComponent) \(Adjustments(stack: stack).exposure)")
                }
                #expect(shared.decodeCount == decodes, "\(url.lastPathComponent)")
                #expect(try shared.decodesAlike(stacks[0], stacks[3]))
                #expect(try shared.decodesAlike(stacks[1], stacks[2]) == (decodes == 1))
                #expect(try shared.decodesAlike(stacks[0], stacks[1]) == (decodes == 1))
                #expect(try shared.decodesAlike(stacks[0], stacks[2]) == (decodes == 1))
            }
        }
    }

    /// Records the decodes Auto Tone measures and checks over.
    final class RecordingSource: AutoAdjuster.ToneSource {
        let shared: PreviewGenerator.SharedDecode
        var measuredOver: [Adjustments] = []
        var checked: [Adjustments] = []
        init(_ shared: PreviewGenerator.SharedDecode) { self.shared = shared }
        func image(_ stack: EditStack, decodedAs: EditStack?) throws -> CIImage {
            if let decodedAs { measuredOver.append(Adjustments(stack: decodedAs)) } else { checked.append(Adjustments(stack: stack)) }
            return try shared.image(stack, decodedAs: decodedAs)
        }
        func decodesAlike(_ first: EditStack, _ second: EditStack) throws -> Bool {
            try shared.decodesAlike(first, second)
        }
    }

    /// A bright raw, for which Auto lowers Exposure: the model measures again only over a decode with
    /// no Exposure of its own (the decoder's Exposure below 0 would darken the picture it measures,
    /// issue #346), and the check renders each value over its own decode, the decoder's Exposure
    /// included, so its counts are the loupe's.
    @Test("A bright raw: Auto measures without the decoder's Exposure and checks with it (#346)")
    func brightRawMeasuresWithoutDecoderExposure() async throws {
        try await RepositoryFiles.withTemporaryDirectory { folder in
            let options = SyntheticDNG.Options(width: Self.width, height: Self.height, seed: 7)
            var mosaic = Data(count: Self.width * Self.height * 2)
            mosaic.withUnsafeMutableBytes { raw in
                let samples = raw.bindMemory(to: UInt16.self)
                for y in 0..<Self.height {
                    for x in 0..<Self.width {
                        samples[y * Self.width + x] = UInt16((0.3 + 0.7 * Double(x) / Double(Self.width)) * 65535)
                    }
                }
            }
            let url = folder.appending(path: "bright.dng")
            try SyntheticDNG.write(to: url, options: options, mosaic: mosaic)
            try #require(SystemRAWDecoder.reads(url))
            let generator = Self.generator
            let source = RecordingSource(generator.sharedDecode(source: url, longEdge: AutoAdjuster.measureSize,
                                                                draft: true))
            let tone = try #require(try AutoAdjuster.tone(adjustments: Adjustments(), engine: generator.engine,
                                                          source: source))
            #expect(tone.exposure < 0, "\(tone)")
            #expect(source.measuredOver.allSatisfy { $0.exposure.ev == 0 }, "\(source.measuredOver.map(\.exposure))")
            #expect(source.checked.contains { $0.exposure.ev < 0 })
            #expect(try Self.newlyClipped(url, tone).count <= AutoTone.allowedNewlyClipped(in: 0))
        }
    }

    @Test("Measured over the brighter decode, a pixel clipped before Auto stays ignored and one over white only there is held")
    func clippedComesFromTheDecodeBeforeAuto() throws {
        // A dark scene with 2 % of bright pixels: 1.1 in the brighter decode, under white in the photo before Auto.
        let dark = Array(repeating: AutoTone.Sample(neutral: 0.02), count: 9_000)
            + Array(repeating: AutoTone.Sample(neutral: 0.08), count: 800)
        let bright = Array(repeating: AutoTone.Sample(luminance: 1.1, peak: 1.1, clipped: false), count: 200)
        let held = try #require(AutoTone.measure(pixels: dark + bright))
        // Not clipped before Auto: protected, so brought under the clip line.
        #expect(held.highlights < 0 && AutoTone.rendered(1.1, held) < AutoTone.clipLine, "\(held)")
        // Clipped before Auto (the default for a peak over the line): ignored, as R2 asks.
        let ignored = AutoTone.measure(pixels: dark + Array(repeating: AutoTone.Sample(neutral: 1.1), count: 200))
        #expect(ignored == AutoTone.measure(pixels: dark))
        #expect(ignored != held)
        // `PixelSample.samples(clipped:)` takes the flags from the other render.
        let pixels = PixelSample(rgba: [1.1, 1.1, 1.1, 1, 0.5, 0.5, 0.5, 1])
        #expect(pixels.samples().map(\.clipped) == [true, false])
        #expect(pixels.samples(clipped: [false, true]).map(\.clipped) == [false, true])
    }

    @Test("C10: a raw only LibRaw decodes is decoded once: its color step reads only the white balance",
          .enabled(if: !GPUDemosaicDecodeTests.systemReadsSmallXTrans,
                   "The system decoder reads the small X-Trans DNG on this macOS: no raw only LibRaw decodes"))
    func libRawDecodesOnce() async throws {
        try await RepositoryFiles.withTemporaryDirectory { folder in
            let url = try GPUDemosaicDecodeTests.dng(in: folder, "xtrans", pattern: .xTransSample, width: 252, height: 192)
            let generator = Self.generator
            var recovering = Adjustments()
            recovering.tone.highlights = -40
            let shared = generator.sharedDecode(source: url, longEdge: AutoAdjuster.measureSize, draft: true)
            for stack in [Adjustments().editStack, recovering.editStack] {
                let viaShared = try #require(PixelSample(try shared.image(stack), engine: generator.engine))
                let viaLoupe = try #require(PixelSample(try generator.image(source: url, stack: stack,
                                                                             longEdge: AutoAdjuster.measureSize, draft: true),
                                                         engine: generator.engine))
                #expect(viaShared.rgba == viaLoupe.rgba)
            }
            #expect(shared.decodeCount == 1)
            // Another white balance is another decode.
            var tungsten = Adjustments()
            tungsten.whiteBalance = .raw(.tungsten)
            #expect(try !shared.decodesAlike(Adjustments().editStack, tungsten.editStack))
        }
    }
}
