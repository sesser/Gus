import CoreImage
import Foundation
import PhotoFixtures
import Testing
@testable import PhotoCore

/// Auto Tone's check with a real render (issue #344, R15, AC14): the model proposes values, a render of the
/// measuring-size copy through `AdjustmentRenderer` with the photo's whole stack says whether they clip, and
/// Exposure, Highlights and Whites are pulled back until they do not. Each scene here is one the model gets
/// wrong, so the real render, counted independently of the production code, shows what the check is for.
@Suite("Auto Tone verification", .serialized)
struct AutoToneVerificationTests {
    static let frame = CGRect(x: 0, y: 0, width: 256, height: 192)
    static let context = RenderContext(scale: 1, isRaw: false)

    static func block(_ red: Double, _ green: Double, _ blue: Double, _ rect: CGRect) -> CIImage {
        CIImage(color: CIColor(red: red, green: green, blue: blue, colorSpace: RenderEngine.workingColorSpace)!)
            .cropped(to: rect)
    }

    /// The reviewer's small lights (code review C6): a grid of squares of `size` pixels spaced three sizes
    /// apart in the dark part of a frame that has a dim band along its bottom.
    static func lights(_ red: Double, _ green: Double, _ blue: Double, size: Int) -> CIImage {
        var image = block(0.03, 0.03, 0.03, CGRect(x: 0, y: 0, width: 256, height: 60))
            .composited(over: block(0.002, 0.002, 0.002, frame))
        var y = 70
        while y + size < 190 {
            var x = 4
            while x + size < 252 {
                image = block(red, green, blue, CGRect(x: x, y: y, width: size, height: size)).composited(over: image)
                x += size * 3
            }
            y += size * 3
        }
        return image
    }

    /// A 40 pixel patch of a colour over a dim area over a near-black frame (code review C7).
    static func patch(_ red: Double, _ green: Double, _ blue: Double) -> CIImage {
        block(red, green, blue, CGRect(x: 20, y: 20, width: 40, height: 40))
            .composited(over: block(0.03, 0.03, 0.03, CGRect(x: 60, y: 60, width: 150, height: 100)))
            .composited(over: block(0.002, 0.002, 0.002, frame))
    }

    struct Outcome {
        var tone: AutoTone
        var newlyClipped: Int
        var pixels: Int
        var share: Double { Double(newlyClipped) / Double(pixels) }
    }

    /// Auto Tone for `image` with `adjustments` through `AutoAdjuster.tone`, and, counted here from two renders,
    /// how many pixels the values newly clip: at or above 0.98 in a channel with them, below it in the picture
    /// with the five Light values at their defaults and the photo's Contrast and curves.
    static func auto(_ image: CIImage, _ adjustments: Adjustments = Adjustments(), verifying: Bool = true,
                     smoothing: Bool = true) throws -> Outcome {
        let engine = RenderEngine()
        let renderer = AdjustmentRenderer()
        func render(_ stack: EditStack) -> CIImage {
            renderer.render(Adjustments(stack: stack), to: image, context: context)
        }
        let tone = try #require(try AutoAdjuster.tone(adjustments: adjustments, engine: engine, verifying: verifying,
                                                      smoothing: smoothing, render: render))
        return try Outcome(tone: tone, adjustments: adjustments, image: image, engine: engine)
    }
}

extension AutoToneVerificationTests.Outcome {
    init(tone: AutoTone, adjustments: Adjustments, image: CIImage, engine: RenderEngine) throws {
        let renderer = AdjustmentRenderer()
        let context = AutoToneVerificationTests.context
        let before = try #require(PixelSample(renderer.render(AutoTone.baseline(adjustments), to: image, context: context),
                                              engine: engine)).clipped()
        var values = AutoTone.baseline(adjustments)
        tone.apply(to: &values)
        let after = try #require(PixelSample(renderer.render(values, to: image, context: context), engine: engine)).clipped()
        self.init(tone: tone, newlyClipped: zip(after, before).filter { $0 && !$1 }.count, pixels: after.count)
    }
}

extension AutoToneVerificationTests {
    /// The pixels `Outcome` may newly clip: R1's tolerance, 0.5 % of the picture.
    static let allowed = AutoTone.allowedNewlyClipped(in: 256 * 192)

    /// `verified` pulls back Exposure, Highlights and Whites and changes nothing else.
    static func pulledBack(_ verified: AutoTone, from model: AutoTone) -> Bool {
        verified.exposure <= model.exposure && verified.highlights <= model.highlights && verified.whites <= model.whites
            && verified.shadows == model.shadows && verified.blacks == model.blacks
    }

    // MARK: AC14 (a): small lights

    @Test("AC14 a: small lights in a dark scene; the model before the smoothed luminance clips them, the check pulls it back",
          arguments: [(0.6, 0.6, 0.6, 8), (0.0, 0.0, 0.7, 8), (0.8, 0.1, 0.05, 8), (0.6, 0.6, 0.6, 5), (0.0, 0.0, 0.7, 12)] as [(Double, Double, Double, Int)])
    func smallLights(_ red: Double, _ green: Double, _ blue: Double, _ size: Int) throws {
        let image = Self.lights(red, green, blue, size: size)
        // The model as it was before C6 (each pixel's own luminance for the local gain): the real render
        // clips 3 % to 5 % of the picture, over R1's 0.5 %.
        let own = try Self.auto(image, verifying: false, smoothing: false)
        #expect(own.newlyClipped > Self.allowed, "\(own.tone): \(own.newlyClipped)")
        // The check on that model: within the tolerance, and only Exposure, Highlights and Whites moved.
        let checked = try Self.auto(image, verifying: true, smoothing: false)
        #expect(checked.newlyClipped <= Self.allowed, "\(checked.tone): \(checked.newlyClipped)")
        #expect(Self.pulledBack(checked.tone, from: own.tone), "\(checked.tone) from \(own.tone)")
        #expect(checked.tone != own.tone)
        // The model with the renderer's smoothed luminance (C6) needs little or no pulling back, and the
        // whole of Auto Tone passes.
        let smoothed = try Self.auto(image, verifying: false)
        #expect(smoothed.newlyClipped <= Self.allowed, "\(smoothed.tone): \(smoothed.newlyClipped)")
        let whole = try Self.auto(image)
        #expect(whole.newlyClipped <= Self.allowed, "\(whole.tone): \(whole.newlyClipped)")
        #expect(whole.tone == smoothed.tone)
    }

    @Test("AC14 a: small lights that Vibrance brightens after the model's tone table")
    func smallLightsWithVibrance() throws {
        var adjustments = Adjustments()
        adjustments.presence.vibrance = 100
        let image = Self.lights(0.45, 0.05, 0.02, size: 8)
        let model = try Self.auto(image, adjustments, verifying: false)
        let checked = try Self.auto(image, adjustments)
        #expect(model.newlyClipped > Self.allowed, "\(model.tone): \(model.newlyClipped)")
        #expect(checked.newlyClipped <= Self.allowed, "\(checked.tone): \(checked.newlyClipped)")
        #expect(Self.pulledBack(checked.tone, from: model.tone) && checked.tone != model.tone)
    }

    // MARK: AC14 (b), (c): Saturation and Vibrance

    /// (adjustment, amount, colour of the patch, whether the model alone clips it beyond the tolerance)
    static let afterTheTable: [(String, Double, [Double], Bool)] = [
        ("saturation", 50, [0.35, 0.02, 0.0], true),
        ("saturation", 100, [0.0, 0.0, 0.45], true),
        ("saturation", 100, [0.45, 0.05, 0.02], true),
        ("vibrance", 100, [0.45, 0.05, 0.02], true),
        ("vibrance", 100, [0.4, 0.2, 0.02], true),
        ("saturation", 50, [0.05, 0.4, 0.05], false),
        ("vibrance", 100, [0.05, 0.4, 0.05], false),
    ]

    @Test("AC14 b, c: Saturation and Vibrance brighten after the tone table; the check pulls the values back",
          arguments: afterTheTable)
    func saturationAndVibrance(_ kind: String, _ amount: Double, _ color: [Double], _ modelClips: Bool) throws {
        var adjustments = Adjustments()
        if kind == "saturation" { adjustments.presence.saturation = amount } else { adjustments.presence.vibrance = amount }
        let image = Self.patch(color[0], color[1], color[2])
        let model = try Self.auto(image, adjustments, verifying: false)
        let checked = try Self.auto(image, adjustments)
        #expect(checked.newlyClipped <= Self.allowed, "\(checked.tone): \(checked.newlyClipped)")
        if modelClips {
            // Without the check the real render clips 3 % of the picture.
            #expect(model.newlyClipped > Self.allowed, "\(model.tone): \(model.newlyClipped)")
            #expect(Self.pulledBack(checked.tone, from: model.tone) && checked.tone != model.tone,
                    "\(checked.tone) from \(model.tone)")
        } else {
            // A photo the model gets right keeps the model's values, to the digit.
            #expect(checked.tone == model.tone)
        }
    }

    @Test("AC15 (f), ruling 19: when the check lowers Exposure, Shadows is the model's, computed at the model's Exposure")
    func shadowsAtTheModelsExposure() throws {
        // Saturation +50 over a red patch (AC14 b): the check pulls Exposure back. A darker area (0.008, a third of
        // what is measured) under the dim one is the 10th percentile and stays under the shadow line after Exposure,
        // so Shadows is set.
        var adjustments = Adjustments()
        adjustments.presence.saturation = 50
        let image = Self.block(0.008, 0.008, 0.008, CGRect(x: 60, y: 0, width: 150, height: 55))
            .composited(over: Self.patch(0.35, 0.02, 0.0))
        let model = try Self.auto(image, adjustments, verifying: false)
        let checked = try Self.auto(image, adjustments)
        #expect(checked.tone.exposure < model.tone.exposure, "\(checked.tone) from \(model.tone)")
        #expect(model.tone.shadows > 0, "\(model.tone)")
        #expect(checked.tone.shadows == model.tone.shadows, "\(checked.tone) from \(model.tone)")
        // The model's own Shadows is the rule at the model's Exposure; recomputed at the checked Exposure it would be
        // another value, so the equality above is not a coincidence of rounding.
        let measuring = AdjustmentRenderer().render(AutoTone.neutralized(adjustments), to: image, context: Self.context)
        let included = try #require(PixelSample(measuring, engine: RenderEngine())).luminances()
            .filter { $0 >= AutoTone.blackFloor && $0 < AutoTone.clipLine }.sorted()
        let low = included[Int(Double(included.count) * AutoTone.shadowPercentile)]
        #expect(AutoTone.shadowsLift(low: low * exp2(model.tone.exposure)) == model.tone.shadows)
        let recomputed = AutoTone.shadowsLift(low: low * exp2(checked.tone.exposure))
        #expect(recomputed != model.tone.shadows, "\(recomputed)")
    }

    @Test("AC14: a mask that brightens the picture after the global tone is in the check")
    func maskedBrightening() throws {
        var adjustments = Adjustments()
        adjustments.local.masks = [GoldenCase.mask([.radial(RadialGradient(center: MaskPoint(x: 0.2, y: 0.8), radiusX: 0.3,
                                                                           radiusY: 0.3))]) { $0.exposure = 1 }]
        let image = Self.patch(0.45, 0.45, 0.45)
        let model = try Self.auto(image, adjustments, verifying: false)
        let checked = try Self.auto(image, adjustments)
        #expect(checked.newlyClipped <= Self.allowed, "\(checked.tone): \(checked.newlyClipped)")
        #expect(model.newlyClipped > Self.allowed, "\(model.tone): \(model.newlyClipped)")
        #expect(Self.pulledBack(checked.tone, from: model.tone) && checked.tone != model.tone)
    }

    @Test("AC14: where the model is right the check changes nothing")
    func rightModelIsUntouched() throws {
        let lamp = Self.block(0.75, 0.75, 0.75, CGRect(x: 200, y: 20, width: 16, height: 16))
            .composited(over: Self.block(0, 0, 0.7, CGRect(x: 20, y: 20, width: 27, height: 27)))
            .composited(over: Self.block(0.02, 0.02, 0.02, CGRect(x: 60, y: 60, width: 80, height: 50)))
            .composited(over: Self.block(0.001, 0.001, 0.001, Self.frame))
        var contrasty = Adjustments()
        contrasty.tone.contrast = -30
        for (image, adjustments) in [(lamp, Adjustments()), (lamp, contrasty), (Self.patch(0.3, 0.3, 0.3), Adjustments()),
                                     (Self.lights(0.6, 0.6, 0.6, size: 8), Adjustments())] {
            let model = try Self.auto(image, adjustments, verifying: false)
            #expect(model.newlyClipped <= Self.allowed)
            #expect(try Self.auto(image, adjustments).tone == model.tone)
        }
    }

    @Test("R9: pressing Auto again on a photo whose values were pulled back gives the same values")
    func idempotentAfterPullingBack() throws {
        for (color, amount) in [([0.0, 0.0, 0.45], 100.0), ([0.35, 0.02, 0.0], 50.0)] {
            var adjustments = Adjustments()
            adjustments.presence.saturation = amount
            let image = Self.patch(color[0], color[1], color[2])
            let first = try Self.auto(image, adjustments)
            #expect(first.tone != (try Self.auto(image, adjustments, verifying: false)).tone, "values were pulled back")
            first.tone.apply(to: &adjustments)
            #expect(try Self.auto(image, adjustments).tone == first.tone)
            // Whatever the Light values were, and with the group off.
            var other = adjustments
            other.exposure.ev = -1.5
            other.tone.highlights = 40
            other.setEnabled(.light, false)
            #expect(try Self.auto(image, other).tone == first.tone)
        }
    }

    // MARK: The search

    @Test("The search: values that pass are returned untouched, after one render")
    func passingValues() {
        let proposed = AutoTone(exposure: 1.25, highlights: -29, shadows: 40, whites: -29, blacks: -10)
        var renders = 0
        let result = AutoTone.verified(proposed, allowed: 10) { _ in renders += 1; return 10 }
        #expect(result == proposed)
        #expect(renders == 1)
    }

    @Test("The search: values that clip are pulled back only in Exposure, Highlights and Whites, to values that were rendered and passed")
    func pullingBack() throws {
        let proposed = AutoTone(exposure: 1.25, highlights: -29, shadows: 40, whites: -29, blacks: -10)
        // A scene where the count falls as Exposure falls and recovery rises: clipped pixels = 400 per EV over 0.
        var rendered: [AutoTone] = []
        let result = try #require(AutoTone.verified(proposed, allowed: 100) { tone in
            rendered.append(tone)
            return Int(max(0, tone.exposure + (tone.highlights + 29) / 100) * 400)
        })
        #expect(Int(max(0, result.exposure + (result.highlights + 29) / 100) * 400) <= 100)
        #expect(Self.pulledBack(result, from: proposed))
        #expect(result != proposed)
        #expect(rendered.contains(result))
        #expect(rendered.count <= AutoTone.backOffSteps + 2)
        // Whole steps, and Exposure on its step.
        #expect(result.highlights == result.highlights.rounded() && result.whites == result.whites.rounded())
        #expect(abs(result.exposure / 0.05 - (result.exposure / 0.05).rounded()) < 1e-6)
        #expect(proposed.backedOff(by: 0) == proposed)
    }

    @Test("Ruling 17: when not even the strongest back-off passes, there is no answer (not the five values at 0)")
    func nothingPasses() {
        let proposed = AutoTone(exposure: 1.25, highlights: -29, shadows: 40, whites: -29, blacks: -10)
        var rendered: [AutoTone] = []
        let result = AutoTone.verified(proposed, allowed: 0) { tone in
            rendered.append(tone)
            return tone == .neutral ? 0 : 1000
        }
        #expect(result == nil)
        // The strongest back-off was the last tried, and the five values at 0 never were.
        #expect(rendered.last == proposed.backedOff(by: 1))
        #expect(!rendered.contains(.neutral))
        #expect(rendered.count == AutoTone.backOffSteps + 2)
    }

    @Test("Ruling 17: when no values pass the real render, Auto Tone gives nothing, so nothing changes")
    func nothingPassesThroughTheSeam() throws {
        // Every stack with any of the five values set renders blown out: no pull-back can pass.
        let image = Self.patch(0.3, 0.3, 0.3)
        let white = Self.block(1, 1, 1, Self.frame)
        var handSet = Adjustments()
        handSet.exposure.ev = 2
        handSet.tone.highlights = 30
        handSet.tone.shadows = -20
        var renders = 0
        let tone = try AutoAdjuster.tone(adjustments: handSet, engine: RenderEngine()) { stack in
            renders += 1
            let values = Adjustments(stack: stack)
            let atZero = values.exposure.ev == 0 && values.tone.highlights == 0 && values.tone.shadows == 0
                && values.tone.whites == 0 && values.tone.blacks == 0
            return atZero ? AdjustmentRenderer().render(values, to: image, context: Self.context) : white
        }
        #expect(tone == nil)
        // The measuring render, then the model's values, six steps and the strongest back-off.
        #expect(renders == 1 + AutoTone.backOffSteps + 2)
        // With the model alone the same scene gives values, so it is the check that said no.
        let model = try AutoAdjuster.tone(adjustments: handSet, engine: RenderEngine(), verifying: false) {
            AdjustmentRenderer().render(Adjustments(stack: $0), to: image, context: Self.context)
        }
        #expect(model != nil && model != .neutral)
    }

    @Test("The search: the back-off never writes -0 or a value outside the sliders")
    func backOffValues() {
        for exposure in [-4.0, -1.0, 0, 0.05, 2.5, 4] {
            for highlights in [-100.0, -29, 0] {
                for fraction in stride(from: 0.0, through: 1.0, by: 1.0 / 64) {
                    let tone = AutoTone(exposure: exposure, highlights: highlights, shadows: 20, whites: highlights, blacks: 0)
                        .backedOff(by: fraction)
                    #expect((-4.0...4.0).contains(tone.exposure) && (-100.0...0.0).contains(tone.highlights))
                    #expect(tone.exposure.sign == .plus || tone.exposure != 0)
                    #expect(tone.highlights.sign == .plus || tone.highlights != 0)
                    #expect(tone.whites.sign == .plus || tone.whites != 0)
                }
            }
        }
    }

    @Test("A cancelled Auto Tone stops with CancellationError and gives nothing")
    func cancellation() async throws {
        let image = Self.patch(0.3, 0.3, 0.3)
        let task = Task { () -> AutoTone? in
            // Cancelled before the first render: deterministic, whatever the scheduling.
            withUnsafeCurrentTask { $0?.cancel() }
            return try AutoAdjuster.tone(adjustments: Adjustments(), engine: RenderEngine()) {
                AdjustmentRenderer().render(Adjustments(stack: $0), to: image, context: Self.context)
            }
        }
        await #expect(throws: CancellationError.self) { try await task.value }
    }

    @Test("A cancel between the renders stops the check")
    func cancellationBetweenRenders() async throws {
        var adjustments = Adjustments()
        adjustments.presence.saturation = 100
        let image = Self.patch(0.0, 0.0, 0.45)
        let task = Task { () -> AutoTone? in
            var renders = 0
            return try AutoAdjuster.tone(adjustments: adjustments, engine: RenderEngine()) { stack in
                renders += 1
                // The first render is the measuring one, the second the check of the model's values.
                if renders == 2 { withUnsafeCurrentTask { $0?.cancel() } }
                return AdjustmentRenderer().render(Adjustments(stack: stack), to: image, context: Self.context)
            }
        }
        await #expect(throws: CancellationError.self) { try await task.value }
    }

    // MARK: The model's margin

    @Test("The model's protect line covers the renderer's residual with the smoothed luminance")
    func rendererResidual() throws {
        let lamp = Self.block(0.75, 0.75, 0.75, CGRect(x: 200, y: 20, width: 16, height: 16))
            .composited(over: Self.block(0, 0, 0.7, CGRect(x: 20, y: 20, width: 27, height: 27)))
            .composited(over: Self.block(0.02, 0.02, 0.02, CGRect(x: 60, y: 60, width: 80, height: 50)))
            .composited(over: Self.block(0.001, 0.001, 0.001, Self.frame))
        var scenes: [(String, CIImage)] = [("lamp", lamp)]
        for (r, g, b, size) in [(0.6, 0.6, 0.6, 8), (0.0, 0.0, 0.7, 8), (0.8, 0.1, 0.05, 8), (0.6, 0.6, 0.6, 5),
                                (0.0, 0.0, 0.7, 12), (0.9, 0.9, 0.9, 6), (0.3, 0.3, 0.3, 4)] as [(Double, Double, Double, Int)] {
            scenes.append(("lights \(r), \(g), \(b), \(size)", Self.lights(r, g, b, size: size)))
        }
        let engine = RenderEngine()
        var over = -Double.infinity
        for (name, image) in scenes {
            let pixels = try #require(PixelSample(image, engine: engine))
            let smoothed = AdjustmentRenderer.smoothedLuminance(image, extent: image.extent).flatMap { PixelSample($0, engine: engine) }
            let samples = pixels.samples(smoothed: smoothed)
            let tone = try #require(AutoTone.measure(pixels: samples))
            var values = Adjustments()
            tone.apply(to: &values)
            let after = try #require(PixelSample(AdjustmentRenderer().render(values, to: image, context: Self.context), engine: engine))
            for (i, sample) in samples.enumerated() {
                let model = AutoTone.rendered(sample, tone)
                guard model > 0.3 else { continue }
                let real = Double(max(after.rgba[i * 4], after.rgba[i * 4 + 1], after.rgba[i * 4 + 2]))
                over = max(over, real / model - 1)
                #expect(!(model < AutoTone.clipLine && real >= AutoTone.clipLine), "\(name): pixel \(i)")
            }
        }
        // The renderer ends a pixel at most this far above the model (1.26 % when measured):
        // the line's margin, 0.98 / 0.965 - 1 = 1.55 %, is wider.
        #expect(over < AutoTone.clipLine / AutoTone.protectLine - 1, "\(over)")
    }
}
