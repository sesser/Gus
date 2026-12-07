import CoreImage
import Foundation
import PhotoFixtures
import Testing
@testable import PhotoCore

/// What each RAW decode setting does, checked against the as-shot decode of
/// the same synthetic DNG instead of stored images, so they hold on every
/// macOS release whatever its decoder (the RAW goldens are compared only
/// where they were made; see `DecoderFingerprint`). Each check is a direction
/// or an order, not an amount: the amounts are the decoder's own.
@Suite("RAW decode settings", .offCooperativePool)
struct RAWDecodeTests {
    /// The goldens' DNG (`RAWGoldenCase.master`) with Gaussian noise of 2 % of
    /// white per photosite, for the decoder's noise reduction to remove.
    static let noisyMaster: URL = {
        let url = FileManager.default.temporaryDirectory
            .appending(path: "noisy-bayer-\(ProcessInfo.processInfo.processIdentifier).dng", directoryHint: .notDirectory)
        try? SyntheticDNG.write(to: url, options: .init(width: 320, height: 240, seed: 7, noise: 0.02))
        return url
    }()

    static func render(_ edit: (inout Adjustments) -> Void, source: URL = RAWGoldenCase.master) throws -> Statistics {
        var adjustments = Adjustments()
        edit(&adjustments)
        let image = try PreviewGenerator(engine: Goldens.engine).image(source: source, stack: adjustments.editStack,
                                                                       longEdge: nil)
        return Statistics(ReferenceTests.renderLinear(image))
    }

    /// Simple measures of a linear render.
    struct Statistics {
        var mean: SIMD3<Double>
        var maximum: Float
        /// Standard deviation of luma in the perceptual encoding (sRGB curve): contrast.
        var lumaDeviation: Double
        /// Mean square of each pixel's luma minus the mean of its four
        /// neighbours: high-frequency energy, which noise adds to.
        var highFrequency: Double

        init(_ image: LinearImage) {
            var sum = SIMD3<Double>.zero
            var maximum: Float = -.infinity
            var luma = [Double](repeating: 0, count: image.width * image.height)
            for y in 0..<image.height {
                for x in 0..<image.width {
                    let p = image[x, y]
                    sum += SIMD3(Double(p.x), Double(p.y), Double(p.z))
                    maximum = max(maximum, p.x, p.y, p.z)
                    let linear = max(0, 0.2627 * Double(p.x) + 0.6780 * Double(p.y) + 0.0593 * Double(p.z))
                    luma[y * image.width + x] = linear <= 0.0031308 ? linear * 12.92
                        : 1.055 * pow(linear, 1 / 2.4) - 0.055
                }
            }
            let count = Double(luma.count)
            mean = sum / count
            self.maximum = maximum
            let average = luma.reduce(0, +) / count
            lumaDeviation = (luma.map { ($0 - average) * ($0 - average) }.reduce(0, +) / count).squareRoot()
            var energy = 0.0
            let w = image.width
            for y in 1..<(image.height - 1) {
                for x in 1..<(w - 1) {
                    let i = y * w + x
                    let difference = luma[i] - (luma[i - 1] + luma[i + 1] + luma[i - w] + luma[i + w]) / 4
                    energy += difference * difference
                }
            }
            highFrequency = energy / Double((image.width - 2) * (image.height - 2))
        }

        var redOverBlue: Double { mean.x / mean.z }
    }

    /// Setting a lower color temperature than the light's says the light was
    /// warmer, so the decoder cools the image (less red against blue); a higher
    /// one warms it. The DNG's as-shot neutral is D65 (about 6500 K), between
    /// the two.
    @Test("Kelvin white balance moves red against blue the expected way")
    func kelvinDirection() throws {
        let asShotTemperature = try #require(CIRAWFilter(imageURL: RAWGoldenCase.master)).neutralTemperature
        #expect(asShotTemperature > 3200 && asShotTemperature < 8000, "as shot: \(asShotTemperature) K")
        let asShot = try Self.render { _ in }
        let tungsten = try Self.render { $0.whiteBalance = WhiteBalance(preset: .custom, temperature: 3200, tint: 0) }
        let shade = try Self.render { $0.whiteBalance = WhiteBalance(preset: .custom, temperature: 8000, tint: 0) }
        #expect(tungsten.redOverBlue < asShot.redOverBlue,
                "3200 K: red/blue \(tungsten.redOverBlue), as shot \(asShot.redOverBlue)")
        #expect(shade.redOverBlue > asShot.redOverBlue,
                "8000 K: red/blue \(shade.redOverBlue), as shot \(asShot.redOverBlue)")
    }

    /// A Look stored by a build with the Profile group renders byte for byte
    /// as the same stack without it: the decoder's default (issue #219, R2, AC2).
    @Test("A stored Look renders as the decoder's default (AC2)", arguments: ["flat", "neutral"])
    func storedLookRendersAsDefault(look: String) throws {
        func pixels(_ edit: (inout Adjustments) -> Void) throws -> [Float] {
            var adjustments = Adjustments()
            adjustments.exposure.ev = 0.3
            adjustments.tone.contrast = 15
            edit(&adjustments)
            let image = try PreviewGenerator(engine: Goldens.engine).image(source: RAWGoldenCase.master,
                                                                           stack: adjustments.editStack, longEdge: nil)
            return ReferenceTests.renderLinear(image).pixels
        }
        let without = try pixels { _ in }
        let stored = try pixels { $0.decode.storedLook = look }
        #expect(stored == without)
        // The stack still holds it, so its render hash differs: hence the cache version (R5).
        var values = Adjustments()
        values.decode.storedLook = look
        #expect(values.editStack.renderHash != Adjustments().editStack.renderHash)
    }

    /// Negative Highlights asks the decoder for extended range: highlights it
    /// would roll off at white come out above 1.0 instead. The plain decode
    /// stays within white (plus one half-float rounding).
    @Test("Extended range keeps values above 1.0")
    func extendedRangeKeepsAboveWhite() throws {
        var adjustments = Adjustments()
        adjustments.tone.highlights = -1
        #expect(adjustments.decodeSettings.extendedDynamicRange == 1)
        func decodedMaximum(_ settings: RAWDecodeSettings) throws -> Float {
            let image = try PreviewGenerator.decode(RAWGoldenCase.master, longEdge: nil, draft: false,
                                                    settings: settings).image
            return Statistics(ReferenceTests.renderLinear(image)).maximum
        }
        let extended = try decodedMaximum(adjustments.decodeSettings)
        let standard = try decodedMaximum(.none)
        #expect(extended > 1, "extended range: largest value \(extended)")
        #expect(standard <= 1 + 0x1p-11, "standard decode: largest value \(standard)")
    }

    /// A grey ramp of raw values from 0 to white across the frame, every
    /// row alike, read by the system decoder. 1536 × 1152 because a 512 × 64
    /// ramp decoded the same with and without extended range (measured on
    /// macOS 27.2), while this size shows the brighter shoulder of a camera
    /// raw: up to 1.24 times the standard decode at white, at amount 1.
    static let rampMaster: URL = {
        let width = 1536, height = 1152
        var mosaic = Data(count: width * height * 2)
        mosaic.withUnsafeMutableBytes { raw in
            let samples = raw.bindMemory(to: UInt16.self)
            for y in 0..<height {
                for x in 0..<width {
                    samples[y * width + x] = UInt16((Double(x) / Double(width - 1) * 65535).rounded()).littleEndian
                }
            }
        }
        let url = FileManager.default.temporaryDirectory
            .appending(path: "ramp-bayer-\(ProcessInfo.processInfo.processIdentifier).dng", directoryHint: .notDirectory)
        try? SyntheticDNG.write(to: url, options: .init(width: width, height: height, seed: 1), mosaic: mosaic)
        return url
    }()

    /// The largest ratio of `darker`'s pixels to `reference`'s, over pixels
    /// of `reference` above 5 % (all three channels, linear).
    static func largestRatio(of darker: LinearImage, to reference: LinearImage) -> Float {
        var largest: Float = 0
        for i in reference.pixels.indices where i % 4 != 3 && reference.pixels[i] > 0.05 {
            largest = max(largest, darker.pixels[i] / reference.pixels[i])
        }
        return largest
    }

    static func renderLinear(_ edit: (inout Adjustments) -> Void, source: URL) throws -> LinearImage {
        var adjustments = Adjustments()
        edit(&adjustments)
        return ReferenceTests.renderLinear(try PreviewGenerator(engine: Goldens.engine)
            .image(source: source, stack: adjustments.editStack, longEdge: nil))
    }

    /// Issue #346: a lower Exposure, or a negative Highlights, never makes any
    /// part of a raw brighter than the photo at 0. The tolerance is two
    /// half-float roundings (the working format), relative.
    ///
    /// Before the fix, either value below 0 decoded with extended range,
    /// whose shoulder is brighter than the standard decode's: Exposure −0.05
    /// rendered white 1.21 times as bright here (2.86 times on camera raws).
    /// Exposure below 0 is now the decoder's own (`RAWDecodeSettings.exposure`).
    /// Highlights below 0 still decodes with extended range (owner ruling,
    /// DQ1: H1), so Highlights −1 is 1.24 times as bright here: a known issue
    /// until #354. At Highlights −50 this ramp is no brighter (its shoulder is
    /// only 1.24 times brighter), but camera raws are, up to 1.53 times
    /// (status.md, Bug). `failsUntilFixed` marks the case that fails today.
    @Test("A small negative Exposure or Highlights does not brighten a raw (#346)",
          arguments: [("exposure", -0.05, false), ("exposure", -0.5, false), ("highlights", -1.0, true),
                      ("highlights", -50.0, false)])
    func negativeLightDoesNotBrighten(control: String, value: Double, failsUntilFixed: Bool) throws {
        let reference = try Self.renderLinear({ _ in }, source: Self.rampMaster)
        let lowered = try Self.renderLinear({
            if control == "exposure" { $0.exposure.ev = value } else { $0.tone.highlights = value }
        }, source: Self.rampMaster)
        let largest = Self.largestRatio(of: lowered, to: reference)
        let check = {
            #expect(largest <= 1 + 0x1p-10, "\(control) \(value): largest ratio to the photo at 0 is \(largest)")
        }
        if failsUntilFixed {
            withKnownIssue("#354: negative Highlights switches the decoder's extended range on", check)
        } else {
            check()
        }
    }

    /// Lowering Exposure from 0 to −2 EV in steps of 0.05 never brightens a
    /// pixel of a raw, and each step darkens it somewhere (issue #346): the
    /// decoder applies Exposure below 0 before its tone curve, which is
    /// monotone. Same tolerance as above.
    @Test("Exposure below 0 darkens a raw step by step (#346)")
    func exposureBelowZeroIsMonotone() throws {
        var previous = try Self.renderLinear({ _ in }, source: Self.rampMaster)
        for step in 1...40 {
            let ev = -0.05 * Double(step)
            let next = try Self.renderLinear({ $0.exposure.ev = ev }, source: Self.rampMaster)
            let largest = Self.largestRatio(of: next, to: previous)
            #expect(largest <= 1 + 0x1p-10, "\(ev) EV: largest ratio to the step before is \(largest)")
            let mean = { (image: LinearImage) in image.pixels.reduce(0, +) }
            #expect(mean(next) < mean(previous), "\(ev) EV is not darker than the step before")
            previous = next
        }
    }

    /// The decoder applies Exposure below 0 once: the render of the stack is
    /// the decode with the decoder's exposure, the renderer adding no gain
    /// of its own; the context says what the decoder applied.
    @Test("Exposure below 0 is applied by the decoder, once (#346)")
    func exposureBelowZeroIsTheDecoders() throws {
        var adjustments = Adjustments()
        adjustments.exposure.ev = -1
        #expect(adjustments.decodeSettings.exposure == -1)
        #expect(adjustments.decodeSettings.extendedDynamicRange == nil)
        let decoded = try PreviewGenerator.decode(Self.rampMaster, longEdge: nil, draft: false,
                                                  settings: RAWDecodeSettings(exposure: -1))
        #expect(decoded.context.decoderExposure == -1)
        let rendered = try Self.renderLinear({ $0.exposure.ev = -1 }, source: Self.rampMaster)
        #expect(rendered.pixels == ReferenceTests.renderLinear(decoded.image).pixels)
        // The decode without it is brighter: the decoder did apply it.
        let plain = try PreviewGenerator.decode(Self.rampMaster, longEdge: nil, draft: false, settings: .none)
        #expect(plain.context.decoderExposure == 0)
        #expect(Self.largestRatio(of: rendered, to: ReferenceTests.renderLinear(plain.image)) < 1)
    }

    @Test("Decoder noise reduction lowers noise")
    func noiseReductionLowersNoise() throws {
        let filter = try #require(CIRAWFilter(imageURL: Self.noisyMaster))
        #expect(filter.isLuminanceNoiseReductionSupported && filter.isColorNoiseReductionSupported)
        let noisy = try Self.render({ $0.noiseReduction = NoiseReduction(luminance: 0, color: 0) },
                                    source: Self.noisyMaster).highFrequency
        let reduced = try Self.render({ $0.noiseReduction = NoiseReduction(luminance: 80, color: 80) },
                                      source: Self.noisyMaster).highFrequency
        #expect(reduced < noisy, "high-frequency energy: \(reduced) with noise reduction, \(noisy) without")
    }
}
