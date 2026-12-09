import CoreImage
import Foundation
import PhotoFixtures
import Testing
@testable import PhotoCore

extension AutoTone {
    /// The measurement for tests whose scene has something to measure: the values, or `.neutral`.
    static func measure(luminances: [Double]) -> AutoTone {
        measure(pixels: luminances.map { Sample(neutral: $0) }) ?? .neutral
    }

    static func measureOrNeutral(pixels: [Sample], finish: Finish = .none) -> AutoTone {
        measure(pixels: pixels, finish: finish) ?? .neutral
    }
}

/// Auto Tone (issue #344, docs/features/auto-tone): Exposure plus Highlights,
/// Shadows, Whites and Blacks from the photo, as plain slider values. The
/// measurement is pure (`AutoTone.measure(luminances:)`), so most criteria
/// are checked on synthetic luminance scenes, taken through the renderer's own
/// curves (`AutoTone.rendered`); one test renders a real image to check that
/// model against the renderer.
@Suite("Auto Tone")
struct AutoToneTests {
    // MARK: Scenes

    /// Luminances whose logarithm is normal: `median` and a spread of `sigma`
    /// stops, from a fixed seed (Box-Muller over a linear congruential
    /// generator), so every run sees the same scene.
    static func scene(median: Double, sigma: Double, count: Int = 20_000, seed: UInt64 = 1) -> [Double] {
        var state = seed
        func next() -> Double {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return (Double(state >> 11) + 0.5) / Double(1 << 53)
        }
        return (0..<count).map { _ in
            let z = (-2 * log(next())).squareRoot() * cos(2 * .pi * next())
            return median * exp2(sigma * z)
        }
    }

    /// `base` with `share` of its length again as pixels of `value`.
    static func adding(_ share: Double, at value: Double, to base: [Double]) -> [Double] {
        base + Array(repeating: value, count: Int(Double(base.count) * share))
    }

    /// A scene mostly in deep shadow (median 2.6 stops under mid grey) with a
    /// small bright, unclipped patch and a mid-bright one: the engine bay.
    static var dark: [Double] {
        adding(0.01, at: 0.55, to: adding(0.03, at: 0.25, to: scene(median: 0.03, sigma: 1.2)))
    }

    /// Mid grey with the spread of an ordinary photo (one stop), nothing clipped.
    static var average: [Double] { scene(median: 0.18, sigma: 1.0, seed: 2).map { min($0, 0.95) } }

    /// Snow: the median is two and a half stops above mid grey.
    static var bright: [Double] { scene(median: 0.6, sigma: 0.6, seed: 3) }

    /// A scene too dark for its highlights: ten percent of it sits just under white.
    static var crowded: [Double] { adding(0.1, at: 0.92, to: scene(median: 0.05, sigma: 1.0, seed: 4)) }

    static func rendered(_ luminances: [Double], _ tone: AutoTone) -> [Double] {
        luminances.map { AutoTone.rendered($0, tone) }
    }

    static func share(atOrAbove line: Double, _ luminances: [Double]) -> Double {
        Double(luminances.filter { $0 >= line }.count) / Double(luminances.count)
    }

    static func median(_ luminances: [Double]) -> Double { luminances.sorted()[luminances.count / 2] }

    /// The Auto this feature replaced (geometric mean to mid grey, highlights
    /// may hold back one stop at most), kept only to compare against.
    static func oldExposure(_ luminances: [Double]) -> (toMidGrey: Double, result: Double) {
        let values = luminances.sorted()
        let meanLog = values.map { log2(max($0, 1e-4)) }.reduce(0, +) / Double(values.count)
        let toMidGrey = log2(0.18) - meanLog
        let bright = values[min(values.count - 1, Int(Double(values.count) * 0.995))]
        let toClip = bright > 0 ? log2(0.98 / bright) : toMidGrey
        let ev = max(min(toMidGrey, toClip), toMidGrey - 1)
        return (toMidGrey, (min(max(ev, -4), 4) * 20).rounded() / 20)
    }

    /// 0.5 percentage points of the image: R1's tolerance (A2).
    static let tolerance = 0.005

    // MARK: AC1

    @Test("AC1: no scene gets more pixels at or near white than it had")
    func neverNewlyClips() {
        for (name, scene) in [("dark", Self.dark), ("average", Self.average), ("bright", Self.bright),
                              ("crowded", Self.crowded)] {
            let tone = AutoTone.measure(luminances: scene)
            let after = Self.share(atOrAbove: AutoTone.clipLine, Self.rendered(scene, tone))
            #expect(after <= Self.share(atOrAbove: AutoTone.clipLine, scene) + Self.tolerance, "\(name): \(tone)")
        }
    }

    @Test("AC1: a sky that is already clipped does not darken the rest")
    func clippedSkyIsIgnored() {
        let ground = Self.scene(median: 0.05, sigma: 1.0, seed: 5)
        for skyShare in [0.1, 0.3, 0.6] {
            let withSky = Self.adding(skyShare, at: 1.0, to: ground)
            let sky = AutoTone.measure(luminances: withSky)
            let cropped = AutoTone.measure(luminances: ground)
            #expect(sky.exposure >= cropped.exposure, "\(skyShare)")
            // Not only Exposure: the sky takes nothing from any of the values.
            #expect(sky == cropped, "\(skyShare)")
        }
    }

    // MARK: AC2

    @Test("AC2: near-black pixels do not set how bright a mostly black scene is made")
    func nearBlackDoesNotDriveExposure() {
        let scene = Array(repeating: 0.001, count: 9000) + Array(repeating: 0.18, count: 900)
            + Array(repeating: 0.5, count: 100)
        let headroom = log2(0.98 / 0.5)
        #expect(abs(headroom - 0.971) < 0.001)
        let tone = AutoTone.measure(luminances: scene)
        #expect(tone.exposure <= headroom + 0.025)
        // The patch, rendered with that Exposure alone, stays at or under white (within the step).
        #expect(0.5 * exp2(tone.exposure) <= 0.98 * exp2(0.025))
        // The values it was built to avoid: the old math's mean sits near -9.2 EV, asks for
        // about +6.7, holds back one stop to about +5.7 and clamps at +4.
        let old = Self.oldExposure(scene)
        let meanLog = log2(0.18) - old.toMidGrey
        #expect(abs(meanLog - -9.20) < 0.05)
        #expect(abs(old.toMidGrey - 6.73) < 0.05)
        #expect(old.result == 4)
        #expect(tone.exposure <= old.result - 3)
    }

    @Test("AC2: how much of the picture is near-black does not move the result")
    func nearBlackShareDoesNotMatter() {
        let lit = Self.scene(median: 0.1, sigma: 1.0, count: 4000, seed: 6)
        let few = AutoTone.measure(luminances: lit + Array(repeating: 0.0005, count: 400))
        let many = AutoTone.measure(luminances: lit + Array(repeating: 0.0005, count: 36_000))
        #expect(few.exposure == many.exposure)
        #expect(few.highlights == many.highlights)
        #expect(few.shadows == many.shadows)
    }

    // MARK: AC3

    @Test("AC3: a dark scene stays darker than an average one, a bright one brighter")
    func keepsTheKey() {
        func afterMedian(_ scene: [Double]) -> Double {
            Self.median(Self.rendered(scene, AutoTone.measure(luminances: scene)))
        }
        let dark = afterMedian(Self.dark), average = afterMedian(Self.average), bright = afterMedian(Self.bright)
        #expect(dark < average)
        #expect(average < bright)
        // The dark scene is brighter than it was.
        #expect(dark > Self.median(Self.dark))
        // And the bright one darker than it was, though still above mid grey after Auto.
        #expect(bright < Self.median(Self.bright))
        #expect(bright > 0.18)
        // A dark scene with nothing bright in it (QA Q2): no highlight holds Exposure back, so only the key rule
        // keeps it dark. Its median, 2.6 stops under mid grey, is brought half way by Exposure (1.3 stops under),
        // and Shadows lift it a little more (ruling 18: half the stops from its 10th percentile to the shadow line). Bringing it all the way (today's full correction)
        // would put it at mid grey or above. So it must end brighter than before and at least half a stop under
        // both mid grey and the average scene after Auto.
        let plain = Self.scene(median: 0.03, sigma: 1.2, seed: 4)
        let plainAfter = afterMedian(plain)
        #expect(plainAfter > Self.median(plain))
        #expect(log2(average / plainAfter) >= 0.5, "\(plainAfter) against \(average)")
        #expect(log2(0.18 / plainAfter) >= 0.5, "\(plainAfter)")
        // Exposure itself is half the stops to mid grey, on its step.
        let key = log2(0.18 / Self.median(plain))
        #expect(abs(AutoTone.measure(luminances: plain).exposure - key / 2) <= 0.05, "\(key)")
    }

    // MARK: AC4

    @Test("AC4: a dark scene gets Shadows and Exposure above 0, a crowded one Highlights below 0, Blacks never above 0")
    func setsTheToneSliders() {
        let dark = AutoTone.measure(luminances: Self.dark)
        #expect(dark.shadows > 0)
        #expect(dark.exposure > 0)
        let crowded = AutoTone.measure(luminances: Self.crowded)
        #expect(crowded.highlights < 0)
        #expect(crowded.whites <= 0)
        // Auto never pushes highlights, whites or blacks up (a positive Blacks would lift the blacks).
        for scene in [Self.dark, Self.average, Self.bright, Self.crowded] {
            let tone = AutoTone.measure(luminances: scene)
            #expect(tone.highlights <= 0 && tone.whites <= 0 && tone.blacks <= 0 && tone.shadows >= 0)
        }
    }

    @Test("AC4: Contrast and every other module are left alone")
    func leavesTheRest() {
        var before = Adjustments()
        before.tone.contrast = 17
        before.whiteBalance = .raw(.tungsten)
        before.presence.clarity = 30
        before.sharpen.amount = 40
        before.exposure.ev = 0.7
        before.tone.highlights = 30
        var after = before
        AutoTone.measure(luminances: Self.dark).apply(to: &after)
        #expect(after.tone.contrast == 17)
        #expect(after.whiteBalance == before.whiteBalance)
        #expect(after.presence == before.presence)
        #expect(after.sharpen == before.sharpen)
        // Hand-set values in the Light group are replaced (ruling 5).
        #expect(after.exposure.ev != 0.7)
        #expect(after.tone.highlights <= 0)
        // Nothing but the five values differs.
        var restored = after
        restored.exposure = before.exposure
        restored.tone = Tone(contrast: before.tone.contrast, highlights: before.tone.highlights,
                             shadows: before.tone.shadows, whites: before.tone.whites, blacks: before.tone.blacks)
        #expect(restored == before)
    }

    // MARK: AC5

    /// What a person types into the Exposure field for the value Auto shows: the decimal with two places,
    /// read as a literal would be. Independent of how Auto rounds.
    static func typed(_ ev: Double) -> Double {
        Double(String(format: "%.2f", ev))!
    }

    @Test("AC5: the result is plain slider values: the same stack and render hash as the same values typed by hand")
    func plainSliderValues() {
        // Scenes whose Exposure lands on different steps, among them steps whose n x 0.05 is not the decimal
        // (0.15, 2.3 ...: QA Q1).
        var exposures: Set<Double> = []
        for median in [0.03, 0.05, 0.07, 0.1, 0.13, 0.18, 0.3, 0.6, 0.0045, 0.008, 0.012] {
            let scene = Self.scene(median: median, sigma: 0.8, count: 4000, seed: 11)
            let tone = AutoTone.measure(luminances: scene)
            exposures.insert(tone.exposure)
            var applied = Adjustments()
            tone.apply(to: &applied)
            var byHand = Adjustments()
            byHand.exposure.ev = Self.typed(tone.exposure)
            byHand.tone.highlights = tone.highlights
            byHand.tone.shadows = tone.shadows
            byHand.tone.whites = tone.whites
            byHand.tone.blacks = tone.blacks
            #expect(tone.exposure == Self.typed(tone.exposure), "\(median): \(tone.exposure)")
            #expect(applied.editStack.renderHash == byHand.editStack.renderHash, "\(median): \(tone.exposure)")
            #expect(applied.editStack.operations.map(\.kind.rawValue).sorted().allSatisfy { ["exposure", "tone"].contains($0) })
            // Within the sliders' ranges, on whole steps.
            #expect(Exposure.range.contains(tone.exposure))
            for value in [tone.highlights, tone.shadows, tone.whites, tone.blacks] {
                #expect((-100...100).contains(value) && value == value.rounded())
            }
        }
        // The scenes reach steps whose n x 0.05 differs from the decimal, so the comparison above can fail.
        #expect(exposures.filter { (($0 * 20).rounded()) * 0.05 != Self.typed($0) }.count >= 2, "\(exposures.sorted())")
        // No new operation, no pipeline version change: these change only on purpose
        // (14: Exposure below 0 is the system RAW decoder's, issue #346; 15: HDR
        // video posters as their export, issue #373).
        #expect(PreviewCacheKey.currentPipelineVersion == 15)
    }

    @Test("AC5: every Exposure step Auto can write, rounded or pulled back, is the decimal the slider shows")
    func exposureStepsAreDecimals() {
        for step in -80...80 {
            let decimal = Self.typed(Double(step) / 20)
            // From just around the step, both ways of rounding give the decimal itself.
            for offset in [-0.004, 0, 0.004] {
                #expect(AutoTone.rounded(Double(step) * 0.05 + offset) == decimal, "\(step)")
            }
            #expect(AutoTone.roundedDown(Double(step) * 0.05 + 0.004) == decimal, "\(step)")
            // The check's pull-back writes Exposure through the same rounding.
            let pulled = AutoTone(exposure: decimal, highlights: -20, shadows: 10, whites: -20).backedOff(by: 1.0 / 64)
            #expect(pulled.exposure == Self.typed(pulled.exposure), "\(step): \(pulled.exposure)")
        }
    }

    // MARK: Values

    @Test("Exposure keeps its limits and its step")
    func exposureLimitsAndStep() {
        for scene in [Self.dark, Self.average, Self.bright, Self.crowded,
                      Self.scene(median: 0.0007, sigma: 0.5, seed: 8), Self.scene(median: 0.9, sigma: 0.05, seed: 9)] {
            let ev = AutoTone.measure(luminances: scene).exposure
            #expect(abs(ev) <= 4)
            #expect(abs(ev * 20 - (ev * 20).rounded()) < 1e-9)
        }
    }

    @Test("AC13: with too little to measure there are no values at all (not zeros)")
    func nothingToMeasure() {
        func measure(_ values: [Double]) -> AutoTone? { AutoTone.measure(pixels: values.map { AutoTone.Sample(neutral: $0) }) }
        #expect(measure([]) == nil)
        #expect(measure(Array(repeating: 0, count: 100)) == nil)
        #expect(measure(Array(repeating: 1.5, count: 100)) == nil)
        // Almost all black, a few dust pixels: below the share the highlight check already disregards.
        #expect(measure(Array(repeating: 0.0001, count: 10_000) + [0.5, 0.4, 0.3]) == nil)
        #expect(measure([.nan, .infinity, -1]) == nil)
        // 99.9 % near-black, 99.9 % clipped (a channel at or above the line): nothing to measure.
        #expect(measure(Array(repeating: 0.001, count: 9990) + Array(repeating: 0.4, count: 10)) == nil)
        #expect(measure(Array(repeating: 1.0, count: 9990) + Array(repeating: 0.4, count: 10)) == nil)
        // A saturated pixel clipped in one channel only is clipped too.
        let blown = Array(repeating: AutoTone.Sample(luminance: 0.06, peak: 1.0), count: 9990)
            + Array(repeating: AutoTone.Sample(neutral: 0.4), count: 10)
        #expect(AutoTone.measure(pixels: blown) == nil)
        // And a picture with something to measure is not nil.
        #expect(measure(Array(repeating: 0.001, count: 9900) + Array(repeating: 0.4, count: 100)) != nil)
    }

    @Test("A flat picture has its blacks brought down, a dark one is not crushed")
    func blacksOnlyForAFlatPicture() {
        // Nothing darker than a stop and a half under mid grey: hazy.
        let flat = Self.scene(median: 0.12, sigma: 0.3, seed: 10)
        let blacks = AutoTone.measure(luminances: flat).blacks
        #expect(blacks < 0 && blacks > -100)
        // High-key: the slider has no reach there.
        #expect(AutoTone.measure(luminances: Self.scene(median: 0.9, sigma: 0.05, seed: 11)).blacks == 0)
        #expect(AutoTone.measure(luminances: Self.average).blacks == 0)
        #expect(AutoTone.measure(luminances: Self.dark).blacks == 0)
    }

    // MARK: AC8

    @Test("AC8: on an average scene Auto stays close to the old Exposure and the other values stay small")
    func averageSceneStaysClose() {
        let scene = Self.average
        let tone = AutoTone.measure(luminances: scene)
        #expect(abs(tone.exposure - Self.oldExposure(scene).result) <= 0.3)
        for value in [tone.highlights, tone.shadows, tone.whites, tone.blacks] {
            #expect(abs(value) <= 20)
        }
    }

    @Test("R4: a scene one stop under mid grey is brightened by about half a stop, not all of it")
    func oneStopUnderGetsHalf() {
        // Symmetric in log space, so its geometric mean (the old Auto's key) is its median.
        let scene = Self.scene(median: 0.09, sigma: 0.5, seed: 14)
        let tone = AutoTone.measure(luminances: scene)
        #expect(abs(tone.exposure - 0.5) <= 0.1)
        #expect(Self.oldExposure(scene).toMidGrey > 0.9)
    }

    // MARK: AC15 (ruling 18)

    /// The 10th-percentile included tone of `scene` after `exposure`: the tone Shadows lifts.
    static func shadowTone(_ scene: [Double], exposure: Double) -> Double {
        let sorted = included(scene).sorted()
        return sorted[Int(Double(sorted.count) * AutoTone.shadowPercentile)] * exp2(exposure)
    }

    /// The lift in stops that Shadows `shadows` (slider units) makes to a tone at `luminance`, from the
    /// renderer's own curve.
    static func lift(_ shadows: Double, at luminance: Double) -> Double {
        LocalToneCurve(shadows: shadows / 100, recovery: 0).stops(luminance: luminance)
    }

    /// The Shadows value that lifts `low` by `stops`, through the renderer's curve: no more than 100.
    static func shadowsLifting(_ low: Double, by stops: Double) -> Double {
        (min(stops / lift(100, at: low), 1) * 100).rounded()
    }

    /// The Shadows rule before ruling 18, kept only to compare against: lift the 10th percentile all
    /// the way to the shadow line, or by what the highlights held Exposure back from the key if that
    /// is more (the spillover).
    static func oldShadows(low: Double, key: Double, exposure: Double) -> Double {
        let needed = max(key - exposure, 0, log2(AutoTone.shadowLine / low))
        return needed > AutoTone.exposureStep ? shadowsLifting(low, by: needed) : 0
    }

    /// The key Auto Tone takes Exposure to on `scene` (R4).
    static func key(_ scene: [Double]) -> Double {
        AutoTone.keyFraction * log2(AutoTone.midGrey / median(included(scene).sorted()))
    }

    @Test("AC15 (a): Shadows lifts the 10th-percentile tone half the stops to the shadow line",
          arguments: [0.5, 1.0, 1.5, 2.0])
    func shadowsGoHalfWay(stops distance: Double) {
        // 20 % of the picture at the shade tone, distance stops under the line, 70 % at mid grey and 10 %
        // a little above: the median is mid grey, so Exposure is 0 and the 10th percentile is the shade.
        let shade = AutoTone.shadowLine / exp2(distance)
        let scene = Array(repeating: shade, count: 2000) + Array(repeating: 0.18, count: 7000)
            + Array(repeating: 0.3, count: 1000)
        let tone = AutoTone.measure(luminances: scene)
        #expect(tone.exposure == 0 && tone.highlights == 0)
        let low = Self.shadowTone(scene, exposure: tone.exposure)
        #expect(abs(log2(AutoTone.shadowLine / low) - distance) < 1e-9)
        // One slider step's effect at that tone: what Shadows can be off by after rounding.
        let step = Self.lift(1, at: low)
        #expect(abs(Self.lift(tone.shadows, at: low) - distance / 2) <= step, "\(tone)")
        // The rule without the halving lifts it the whole distance (none of these need more than 100), and
        // that is about twice the value.
        let whole = Self.shadowsLifting(low, by: distance)
        #expect(whole < 100 && abs(Self.lift(whole, at: low) - distance) <= step, "\(whole)")
        #expect(abs(whole - 2 * tone.shadows) <= 2, "\(whole) against \(tone.shadows)")
    }

    @Test("AC15 (e), ruling 20: a 10th-percentile tone 0.1 stop or less under the shadow line gets Shadows 0, 0.11 gets some",
          arguments: [(0.0, false), (0.05, false), (0.09, false), (0.0999, false), (0.11, true), (0.15, true)])
    func shadowsFloor(stops distance: Double, lifted: Bool) {
        // The scene of AC15 (a): Exposure 0, the 10th percentile the shade, `distance` stops under the line. Half of
        // 0.1 stop is 0.05, Exposure's step: the smallest lift Auto Tone makes (R13's floor for Blacks, A5).
        // Exactly 0.1 is not tested: the lift wanted comes back through exp2 and log2 a few ulps either side of
        // 0.05 (here 0.049999999999999975), which no binary floating-point test can pin on every libm, so the
        // case inside the floor is 0.0999 and the one beyond it 0.11 (code review C14).
        let shade = AutoTone.shadowLine / exp2(distance)
        let scene = Array(repeating: shade, count: 2000) + Array(repeating: 0.18, count: 7000)
            + Array(repeating: 0.3, count: 1000)
        let tone = AutoTone.measure(luminances: scene)
        #expect(tone.exposure == 0)
        #expect(abs(log2(AutoTone.shadowLine / Self.shadowTone(scene, exposure: 0)) - distance) < 1e-9)
        if lifted {
            #expect(tone.shadows > 0, "\(tone)")
        } else {
            #expect(tone.shadows == 0, "\(tone)")
            // Without the floor the half-way rule alone would set it (under the line).
            if distance > 0 { #expect(Self.shadowsLifting(shade, by: distance / 2) > 0) }
        }
    }

    @Test("AC15 (b): Shadows does not make up for Exposure the highlights held back")
    func noSpillover() throws {
        // The same dark scene (median 0.0225, so the key asks for +1.5) twice: once with a saturated blue patch
        // (blue 0.7, luminance 0.04) that the highlights can only keep by holding Exposure back (Highlights act
        // by luminance and barely touch it; AC12), and once with nothing bright, so Exposure takes the whole key.
        // The shade, a fifth of the picture (so the 10th percentile), is placed in the second so that its tone
        // after Exposure is the same as in the first.
        func scene(shade: Double, patch: Bool) -> [AutoTone.Sample] {
            let neutral = { (value: Double, count: Int) in Array(repeating: AutoTone.Sample(neutral: value), count: count) }
            return neutral(shade, 2000) + neutral(0.0225, patch ? 6800 : 7000) + neutral(0.056, 1000)
                + (patch ? Array(repeating: AutoTone.Sample(luminance: 0.0593 * 0.7, peak: 0.7), count: 200) : [])
        }
        let heldPixels = scene(shade: 0.0177, patch: true)
        let held = try #require(AutoTone.measure(pixels: heldPixels))
        let target = 0.0177 * exp2(held.exposure)
        // Without the patch Exposure is the key, wherever the shade is.
        let firstWhole = try #require(AutoTone.measure(pixels: scene(shade: 0.01, patch: false)))
        let wholePixels = scene(shade: target / exp2(firstWhole.exposure), patch: false)
        let whole = try #require(AutoTone.measure(pixels: wholePixels))
        #expect(whole.exposure == firstWhole.exposure)
        let wholeScene = wholePixels.map(\.luminance), heldScene = heldPixels.map(\.luminance)
        // Exposure took the key in one and was held back, by more than the shade's distance to the line, in the other.
        #expect(abs(whole.exposure - Self.key(wholeScene)) <= 0.025, "\(whole)")
        #expect(Self.key(heldScene) - held.exposure > log2(AutoTone.shadowLine / target), "\(held), \(target)")
        #expect(held.highlights < 0)
        #expect(abs(Self.shadowTone(wholeScene, exposure: whole.exposure) - target) < 1e-9)
        #expect(abs(Self.shadowTone(heldScene, exposure: held.exposure) - target) < 1e-9)
        #expect(whole.shadows == held.shadows, "\(whole) against \(held)")
        #expect(whole.shadows > 0)
        // The old rule gave the held-back scene more: it made up the missing Exposure with Shadows.
        let oldWhole = Self.oldShadows(low: target, key: Self.key(wholeScene), exposure: whole.exposure)
        let oldHeld = Self.oldShadows(low: target, key: Self.key(heldScene), exposure: held.exposure)
        #expect(oldHeld > oldWhole, "\(oldHeld) against \(oldWhole)")
    }

    @Test("AC15 (c): a well-exposed scene whose 10th percentile is at or above the shadow line gets Shadows 0")
    func wellExposedGetsNoShadows() {
        for scene in [Self.average, Self.scene(median: 0.18, sigma: 1.5, seed: 15).map { min($0, 0.95) },
                      Self.scene(median: 0.2, sigma: 0.8, seed: 16)] {
            let tone = AutoTone.measure(luminances: scene)
            #expect(Self.shadowTone(scene, exposure: tone.exposure) >= AutoTone.shadowLine, "\(tone)")
            #expect(tone.shadows == 0, "\(tone)")
        }
    }

    @Test("AC15 (d): the engine-bay-style scene gets less Shadows than the old rule's +49, never past the line")
    func darkSceneShadowsAreModest() {
        let tone = AutoTone.measure(luminances: Self.dark)
        let low = Self.shadowTone(Self.dark, exposure: tone.exposure)
        let old = Self.oldShadows(low: low, key: Self.key(Self.dark), exposure: tone.exposure)
        #expect(old == 49)
        #expect(tone.shadows > 0 && tone.shadows < old, "\(tone)")
        // On every scene, Shadows never goes past the value that lifts the 10th percentile to the line.
        for scene in [Self.dark, Self.average, Self.bright, Self.crowded, Self.wideRange,
                      Self.scene(median: 0.03, sigma: 1.2, seed: 4)] {
            let tone = AutoTone.measure(luminances: scene)
            let low = Self.shadowTone(scene, exposure: tone.exposure)
            let toTheLine = low < AutoTone.shadowLine ? Self.shadowsLifting(low, by: log2(AutoTone.shadowLine / low)) : 0
            #expect(tone.shadows <= toTheLine, "\(tone)")
        }
    }

    /// A well-exposed sunlit scene with a wide range: grass and trees around mid grey, a fifth of it bright
    /// (sky, sunlit paint) just under white, and about a tenth (12 %) in deep shade, a little over two stops
    /// under the shadow line (deeper shade is near-black, under `blackFloor`, and does not count, R3).
    static var wideRange: [Double] {
        scene(median: 0.2, sigma: 0.8, count: 13_600, seed: 17).map { min($0, 0.9) }
            + scene(median: 0.85, sigma: 0.05, count: 4000, seed: 18).map { min($0, 0.95) }
            + scene(median: 0.01, sigma: 0.25, count: 2400, seed: 19)
    }

    @Test("AC15: a well-exposed wide-range scene with deep shade gets half the old lift, not a flat picture")
    func wideRangeShadowsAreModest() {
        let scene = Self.wideRange
        let tone = AutoTone.measure(luminances: scene)
        let low = Self.shadowTone(scene, exposure: tone.exposure)
        let distance = log2(AutoTone.shadowLine / low)
        // The shade is the 10th percentile, well under the line; Exposure is about 0 (the median is near grey).
        #expect(distance > 1, "\(low)")
        #expect(abs(tone.exposure) <= 0.25, "\(tone)")
        // The old rule lifted it all the way; the new one half the stops, so the shade still reads as shade.
        let old = Self.oldShadows(low: low, key: Self.key(scene), exposure: tone.exposure)
        let step = Self.lift(1, at: low)
        #expect(abs(Self.lift(tone.shadows, at: low) - distance / 2) <= step, "\(tone)")
        #expect(tone.shadows < old, "\(tone) against \(old)")
        #expect(Self.lift(tone.shadows, at: low) <= Self.lift(old, at: low) / 2 + step, "\(tone) against \(old)")
    }

    // MARK: AC11

    /// The darkest tones of `scene` after Exposure, as the Blacks rule reads them.
    static func darkest(_ scene: [Double], exposure: Double) -> Double {
        let unclipped = scene.filter { $0 < AutoTone.clipLine }.sorted()
        return unclipped[Int(Double(unclipped.count) * AutoTone.blackPercentile)] * exp2(exposure)
    }

    static func included(_ scene: [Double]) -> [Double] {
        scene.filter { $0 >= AutoTone.blackFloor && $0 < AutoTone.clipLine }
    }

    /// The Blacks value Auto would set without R13, and the change in stops that value makes to the
    /// median included tone, from the renderer model.
    static func blacksProposal(_ scene: [Double]) -> (blacks: Double, change: Double) {
        var tone = AutoTone.measure(luminances: scene)
        tone.blacks = 0
        let blacks = AutoTone.proposedBlacks(darkest: darkest(scene, exposure: tone.exposure))
        return (blacks, AutoTone.medianChange(ofBlacks: blacks, in: tone, over: included(scene)))
    }

    @Test("AC11: a snow scene gets Blacks 0, because the value would change its median tone by under 0.05 EV")
    func snowGetsNoBlacks() {
        let snow = Self.bright
        let proposal = Self.blacksProposal(snow)
        // The value the rule would otherwise set: a large negative number (the model's -77) ...
        #expect(proposal.blacks == -77)
        // ... that moves the median tone by far less than 0.05 EV (about 0.015), so Auto leaves it out.
        #expect(proposal.change < AutoTone.blacksMinimumChange)
        #expect(AutoTone.measure(luminances: snow).blacks == 0)
    }

    @Test("AC11: Blacks stay 0 where they would change the median tone by under 0.05 EV, and are set where they would not")
    func blacksNeedAChange() {
        // Two percent of the picture just above the shadow line, the rest at mid grey: the value
        // asked for is -4 and moves the median tone by far less than a twentieth of a stop.
        let nearly = Array(repeating: 0.0475, count: 20) + Array(repeating: 0.18, count: 980)
        let small = Self.blacksProposal(nearly)
        #expect(small.blacks < 0)
        #expect(small.change < AutoTone.blacksMinimumChange)
        #expect(AutoTone.measure(luminances: nearly).blacks == 0)

        // A flat scene: the value moves its median tone by more than that, and Auto sets it.
        let flat = Self.scene(median: 0.12, sigma: 0.3, seed: 10)
        let big = Self.blacksProposal(flat)
        #expect(big.blacks < 0)
        #expect(big.change >= AutoTone.blacksMinimumChange)
        #expect(AutoTone.measure(luminances: flat).blacks == big.blacks)
    }

    @Test("AC11: Blacks are never above 0")
    func blacksNeverRaised() {
        for scene in [Self.dark, Self.average, Self.bright, Self.crowded, Self.scene(median: 0.12, sigma: 0.3, seed: 10),
                      Self.scene(median: 0.03, sigma: 0.2, seed: 15), Self.scene(median: 0.9, sigma: 0.05, seed: 11)] {
            #expect(AutoTone.measure(luminances: scene).blacks <= 0)
        }
    }

    // MARK: AC12

    /// 90 % neutral 0.001, 9 % neutral 0.045 (two stops under mid grey), 1 % saturated blue: red and
    /// green 0, blue `blue`. The patch's luminance is 0.0593 × `blue`, far below its brightest channel.
    static func bluePatch(_ blue: Double, count: Int = 10_000) -> [AutoTone.Sample] {
        Array(repeating: AutoTone.Sample(neutral: 0.001), count: count * 90 / 100)
            + Array(repeating: AutoTone.Sample(neutral: 0.045), count: count * 9 / 100)
            + Array(repeating: AutoTone.Sample(luminance: 0.0593 * blue, peak: blue), count: count / 100)
    }

    static func share(atOrAbove line: Double, _ pixels: [AutoTone.Sample], after tone: AutoTone) -> Double {
        Double(pixels.filter { AutoTone.rendered($0, tone) >= line }.count) / Double(pixels.count)
    }

    @Test("AC12: a saturated blue patch keeps its brightest channel under white, which luminance alone would not")
    func blueIsProtected() {
        let pixels = Self.bluePatch(0.7)
        let patch = pixels.last!
        // Built so: the headroom of the brightest channel is 0.485 EV, the luminance's over 4 EV.
        #expect(abs(log2(0.98 / patch.peak) - 0.485) < 0.001)
        #expect(log2(0.98 / patch.luminance) > 4)

        let tone = AutoTone.measureOrNeutral(pixels: pixels)
        #expect(AutoTone.rendered(patch, tone) <= AutoTone.clipLine, "\(tone)")
        #expect(Self.share(atOrAbove: AutoTone.clipLine, pixels, after: tone)
                <= Self.share(atOrAbove: AutoTone.clipLine, pixels, after: .neutral) + Self.tolerance)
        // The key asks for +1 EV (half of the two stops the 0.045 pixels lie under mid grey): Auto
        // gets there with the sliders or stops short of it, never by letting blue pass white.
        #expect(tone.exposure <= 1.0)

        // What the test is for: the same scene measured by luminance alone asks for +1 EV with no
        // recovery, and blue (0.7 × 2 = 1.4 before any lift) ends above white.
        let byLuminance = AutoTone.measure(luminances: pixels.map(\.luminance))
        #expect(byLuminance.exposure == 1.0)
        #expect(AutoTone.rendered(patch, byLuminance) > AutoTone.clipLine)
        #expect(Self.share(atOrAbove: AutoTone.clipLine, pixels, after: byLuminance) >= 0.01 - 1e-9)
    }

    @Test("AC12: whatever the blue, Auto leaves it under white")
    func blueStaysUnderWhite() {
        for blue in [0.3, 0.5, 0.7, 0.9] {
            let pixels = Self.bluePatch(blue)
            let tone = AutoTone.measureOrNeutral(pixels: pixels)
            #expect(AutoTone.rendered(pixels.last!, tone) <= AutoTone.clipLine, "blue \(blue): \(tone)")
        }
    }

    @Test("AC12: a patch already clipped in blue does not lower Exposure for the rest of the picture")
    func clippedBlueIsIgnored() {
        let clipped = Self.bluePatch(1.0)
        let rest = Array(clipped.dropLast(clipped.count / 100))
        let withPatch = AutoTone.measureOrNeutral(pixels: clipped)
        let without = AutoTone.measureOrNeutral(pixels: rest)
        #expect(withPatch.exposure >= without.exposure)
        #expect(withPatch == without)
        // The rest of the picture does get its lift (the key is +1 EV).
        #expect(without.exposure > 0.9)
    }

    // MARK: Code review C1 and C3

    /// 90 % at 0.001, 8 % neutral at 0.02, 1.5 % blue (0, 0, 0.7), 0.5 % neutral at 0.75: the blue is darker
    /// by channel than the neutral patch and gets almost none of the recovery that holds the patch.
    static var blueBesideALamp: [AutoTone.Sample] {
        Array(repeating: AutoTone.Sample(neutral: 0.001), count: 9000)
            + Array(repeating: AutoTone.Sample(neutral: 0.02), count: 800)
            + Array(repeating: AutoTone.Sample(luminance: 0.0593 * 0.7, peak: 0.7), count: 150)
            + Array(repeating: AutoTone.Sample(neutral: 0.75), count: 50)
    }

    @Test("C1: a saturated patch darker by channel than a neutral highlight is protected too")
    func blueBesideALampModel() {
        let pixels = Self.blueBesideALamp
        let tone = AutoTone.measureOrNeutral(pixels: pixels)
        #expect(Self.share(atOrAbove: AutoTone.clipLine, pixels, after: tone) <= Self.tolerance, "\(tone)")
        #expect(AutoTone.rendered(pixels[9800], tone) <= AutoTone.clipLine, "\(tone)")
        #expect(AutoTone.rendered(pixels.last!, tone) <= AutoTone.clipLine, "\(tone)")
    }

    @Test("C1: a red sign under a brighter neutral patch, and the colored patch alone, stay under white")
    func redSignBesideALamp() {
        for lamp in [0.85, 0.6, 0.3] {
            let pixels = Array(repeating: AutoTone.Sample(neutral: 0.001), count: 9000)
                + Array(repeating: AutoTone.Sample(neutral: 0.02), count: 790)
                + Array(repeating: AutoTone.Sample(luminance: 0.2627 * 0.8, peak: 0.8), count: 150)
                + Array(repeating: AutoTone.Sample(neutral: lamp), count: 60)
            let tone = AutoTone.measureOrNeutral(pixels: pixels)
            #expect(Self.share(atOrAbove: AutoTone.clipLine, pixels, after: tone) <= Self.tolerance, "lamp \(lamp): \(tone)")
        }
    }

    @Test("C2: the photo's Contrast changes how the top is held, as the table it ends in does")
    func contrastIsInTheModel() {
        let scene = Self.crowded.map { AutoTone.Sample(neutral: $0) }
        let flat = AutoTone.measureOrNeutral(pixels: scene)
        let soft = AutoTone.measureOrNeutral(pixels: scene, finish: .init(contrast: -60, curve: ToneCurve()))
        let hard = AutoTone.measureOrNeutral(pixels: scene, finish: .init(contrast: 60, curve: ToneCurve()))
        #expect(flat != soft && flat != hard)
        // Held through each table: the top ends under the line in each.
        for (tone, finish) in [(soft, AutoTone.Finish(contrast: -60, curve: ToneCurve())),
                               (hard, AutoTone.Finish(contrast: 60, curve: ToneCurve()))] {
            let after = scene.map { AutoTone.rendered($0, tone, finish) }
            #expect(Self.share(atOrAbove: AutoTone.clipLine, after) <= Self.tolerance, "\(tone)")
        }
    }

    @Test("C3: Highlights and Whites are whole steps, so the stack is the one the sliders would make")
    func wholeSteps() {
        var scenes: [[AutoTone.Sample]] = [Self.blueBesideALamp]
        // The crowded scene with its patch moved: some amounts are not exact in floating point (28, 29, 55, ...).
        for patch in stride(from: 0.80, through: 0.97, by: 0.01) {
            scenes.append((0..<20_000).map { i in AutoTone.Sample(neutral: 0.05 * exp2(Double(i % 200) / 100 - 1)) }
                + Array(repeating: AutoTone.Sample(neutral: patch), count: 2000))
        }
        var amounts: Set<Double> = []
        for scene in scenes {
            let tone = AutoTone.measureOrNeutral(pixels: scene)
            amounts.insert(tone.highlights)
            #expect(tone.highlights == tone.highlights.rounded() && tone.whites == tone.whites.rounded(), "\(tone)")
            var auto = Adjustments()
            tone.apply(to: &auto)
            var byHand = Adjustments()
            byHand.exposure.ev = tone.exposure
            byHand.tone.highlights = tone.highlights.rounded()
            byHand.tone.shadows = tone.shadows
            byHand.tone.whites = tone.whites.rounded()
            byHand.tone.blacks = tone.blacks
            #expect(auto.editStack.renderHash == byHand.editStack.renderHash, "\(tone)")
        }
        // The scenes do cover several different recovery amounts.
        #expect(amounts.count >= 5, "\(amounts.sorted())")
    }

    // MARK: The model against the renderer

    @Test("The renderer keeps the highlights the model keeps")
    func rendererAgreesWithTheModel() throws {
        // 256 × 192: a deep shadow, a mid-bright block and a bright block, drawn at the measuring size.
        func block(_ value: Double, _ rect: CGRect) -> CIImage {
            CIImage(color: CIColor(red: value, green: value, blue: value, colorSpace: RenderEngine.workingColorSpace)!)
                .cropped(to: rect)
        }
        let frame = CGRect(x: 0, y: 0, width: 256, height: 192)
        let scene = block(0.012, frame)
        let image = block(0.55, CGRect(x: 100, y: 80, width: 22, height: 22))
            .composited(over: block(0.25, CGRect(x: 60, y: 60, width: 60, height: 50)).composited(over: scene))
        let engine = RenderEngine()
        let before = try #require(PixelSample(image, engine: engine)).luminances()
        let tone = AutoTone.measure(luminances: before)
        #expect(tone.shadows > 0 || tone.exposure > 0)
        var adjustments = Adjustments()
        tone.apply(to: &adjustments)
        let rendered = AdjustmentRenderer().render(adjustments, to: image, context: RenderContext(scale: 1, isRaw: false))
        let after = try #require(PixelSample(rendered, engine: engine)).luminances()
        #expect(Self.share(atOrAbove: AutoTone.clipLine, after) <= Self.share(atOrAbove: AutoTone.clipLine, before) + Self.tolerance)
        // The shadows came up, and the middle of the bright block ends where the model says (the
        // renderer's local gain is smoothed, so pixels at the block's edge end a little higher).
        #expect(Self.median(after) >= Self.median(before))
        let center = 101 * 256 + 111
        #expect(abs(after[center] / AutoTone.rendered(before[center], tone) - 1) < 0.03)
    }

    @Test("The renderer keeps a saturated patch under white as the model says")
    func rendererKeepsBlue() throws {
        func block(_ red: Double, _ green: Double, _ blue: Double, _ rect: CGRect) -> CIImage {
            CIImage(color: CIColor(red: red, green: green, blue: blue, colorSpace: RenderEngine.workingColorSpace)!)
                .cropped(to: rect)
        }
        let frame = CGRect(x: 0, y: 0, width: 256, height: 192)
        let scene = block(0.045, 0.045, 0.045, frame)
        let image = block(0, 0, 0.7, CGRect(x: 100, y: 80, width: 40, height: 40)).composited(over: scene)
        let engine = RenderEngine()
        let before = try #require(PixelSample(image, engine: engine)).samples()
        // The reduction reads what the patch is: a brightest channel far above its luminance.
        let center = 100 * 256 + 120
        #expect(abs(before[center].peak - 0.7) < 0.01)
        #expect(before[center].luminance < 0.05)
        let tone = AutoTone.measureOrNeutral(pixels: before)
        var adjustments = Adjustments()
        tone.apply(to: &adjustments)
        let rendered = AdjustmentRenderer().render(adjustments, to: image, context: RenderContext(scale: 1, isRaw: false))
        let after = try #require(PixelSample(rendered, engine: engine)).samples()
        #expect(after[center].peak <= AutoTone.clipLine, "\(tone): \(after[center])")
        #expect(abs(after[center].peak / AutoTone.rendered(before[center], tone) - 1) < 0.03)
        let clipped = after.filter { $0.peak >= AutoTone.clipLine }.count
        #expect(Double(clipped) / Double(after.count) <= Self.tolerance)
    }

    // MARK: Code review C1 and C2, through the renderer

    static func block(_ red: Double, _ green: Double, _ blue: Double, _ rect: CGRect) -> CIImage {
        CIImage(color: CIColor(red: red, green: green, blue: blue, colorSpace: RenderEngine.workingColorSpace)!)
            .cropped(to: rect)
    }

    /// The model's values (`verifying: false`: the check with a real render has its own tests,
    /// `AutoToneVerificationTests`) for `image` with `adjustments`, as the Adjust tab would measure it with
    /// the renderer's smoothed luminance, the image rendered with them, and the two readbacks (the
    /// measuring render's, the result's).
    static func autoThroughTheRenderer(_ image: CIImage, _ adjustments: Adjustments) throws
        -> (tone: AutoTone, before: [AutoTone.Sample], after: [AutoTone.Sample]) {
        let engine = RenderEngine()
        let context = RenderContext(scale: 1, isRaw: false)
        let tone = try #require(try AutoAdjuster.tone(adjustments: adjustments, engine: engine, verifying: false) {
            AdjustmentRenderer().render(Adjustments(stack: $0), to: image, context: context)
        })
        let measured = AdjustmentRenderer().render(AutoTone.neutralized(adjustments), to: image, context: context)
        let pixels = try #require(PixelSample(measured, engine: engine))
        let smoothed = AdjustmentRenderer.smoothedLuminance(measured, extent: measured.extent).flatMap { PixelSample($0, engine: engine) }
        let before = pixels.samples(smoothed: smoothed)
        var result = adjustments
        tone.apply(to: &result)
        let rendered = AdjustmentRenderer().render(result, to: image, context: context)
        return (tone, before, try #require(PixelSample(rendered, engine: engine)).samples())
    }

    /// How many pixels the model says `tone` takes to `clipLine` or over (a pixel is counted as the
    /// renderer's readback is, by its brightest channel), with the photo's own Contrast and curves.
    static func modelClipped(_ before: [AutoTone.Sample], _ tone: AutoTone, _ finish: AutoTone.Finish = .none) -> Int {
        before.filter { AutoTone.rendered($0, tone, finish) >= AutoTone.clipLine }.count
    }

    @Test("C1: through the renderer, a blue sign beside a bright neutral lamp is not newly clipped")
    func rendererBlueBesideALamp() throws {
        let frame = CGRect(x: 0, y: 0, width: 256, height: 192)
        // 49 152 pixels: a near-black frame, a mid area (~8 %), a blue sign (~1.5 %), a neutral lamp (~0.5 %).
        let image = Self.block(0.75, 0.75, 0.75, CGRect(x: 200, y: 20, width: 16, height: 16))
            .composited(over: Self.block(0, 0, 0.7, CGRect(x: 20, y: 20, width: 27, height: 27)))
            .composited(over: Self.block(0.02, 0.02, 0.02, CGRect(x: 60, y: 60, width: 80, height: 50)))
            .composited(over: Self.block(0.001, 0.001, 0.001, frame))
        let (tone, before, after) = try Self.autoThroughTheRenderer(image, Adjustments())
        let clippedBefore = before.filter { $0.peak >= AutoTone.clipLine }.count
        let clippedAfter = after.filter { $0.peak >= AutoTone.clipLine }.count
        #expect(Double(clippedAfter - clippedBefore) / Double(after.count) <= Self.tolerance, "\(tone): \(clippedAfter)")
        // The model, with the renderer's smoothed luminance, predicts the count (code review C6).
        let model = Self.modelClipped(before, tone)
        #expect(abs(clippedAfter - model) <= 25, "model \(model), renderer \(clippedAfter)")
        // CIImage rows count up from the bottom, the readback down from the top: the sign is at (33, 33) from below.
        let sign = (192 - 1 - 33) * 256 + 33
        #expect(after[sign].peak <= AutoTone.clipLine, "\(tone): \(after[sign])")
    }

    @Test("C2: through the renderer, Contrast and a tone curve do not let Exposure clip a tone the model kept")
    func rendererWithContrastAndCurve() throws {
        let frame = CGRect(x: 0, y: 0, width: 256, height: 192)
        let image = Self.block(0.6, 0.6, 0.6, CGRect(x: 100, y: 80, width: 30, height: 30))
            .composited(over: Self.block(0.03, 0.03, 0.03, frame))
        let patch = 95 * 256 + 115
        var curve = ToneCurve()
        curve.rgb = [CurvePoint(x: 0, y: 0), CurvePoint(x: 0.5, y: 0.62), CurvePoint(x: 1, y: 1)]
        var steep = ToneCurve()
        steep.blue = [CurvePoint(x: 0, y: 0), CurvePoint(x: 0.5, y: 0.7), CurvePoint(x: 1, y: 1)]
        for (name, contrast, toneCurve) in [("contrast -50", -50.0, ToneCurve()), ("contrast 50", 50.0, ToneCurve()),
                                            ("contrast -100", -100.0, ToneCurve()), ("curve", 0.0, curve),
                                            ("blue curve and contrast", -30.0, steep)] as [(String, Double, ToneCurve)] {
            var adjustments = Adjustments()
            adjustments.tone.contrast = contrast
            adjustments.toneCurve = toneCurve
            let (tone, before, after) = try Self.autoThroughTheRenderer(image, adjustments)
            // The measuring render has neither Contrast nor the curve: the patch is as drawn.
            #expect(abs(before[patch].peak - 0.6) < 0.01, "\(name)")
            let clippedBefore = before.filter { $0.peak >= AutoTone.clipLine }.count
            let clippedAfter = after.filter { $0.peak >= AutoTone.clipLine }.count
            #expect(Double(clippedAfter - clippedBefore) / Double(after.count) <= Self.tolerance, "\(name): \(tone): \(clippedAfter)")
            // The model, with the renderer's smoothed luminance, is close on the edge ring that clips (code
            // review C6): within a tenth of the tolerance of its count, apart from Contrast 50, whose
            // steep table makes a one percent difference at the ring 104 pixels (under the tolerance, 245).
            let model = Self.modelClipped(before, tone, AutoTone.Finish(contrast: contrast, curve: toneCurve))
            #expect(abs(clippedAfter - model) <= (contrast == 50 ? 110 : 25), "\(name): model \(model), renderer \(clippedAfter)")
            // The model, with the photo's own table, ends where the renderer does.
            let patchModel = AutoTone.rendered(before[patch], tone, AutoTone.Finish(contrast: contrast, curve: toneCurve))
            #expect(abs(after[patch].peak / patchModel - 1) < 0.03, "\(name): model \(patchModel), renderer \(after[patch].peak)")
        }
    }
}

/// The measurement on files: what the Adjust tab's button and the grid's batch
/// command both call (`AutoAdjuster.tone`).
@Suite("Auto Tone on files", .serialized)
struct AutoToneFileTests {
    static let generator = PreviewGenerator(engine: ReferenceTests.engine)

    static func jpeg(in folder: URL, seed: UInt64 = 5) throws -> URL {
        let url = folder.appending(path: "photo-\(seed).jpg")
        try SyntheticImages.writeJPEG(to: url, width: 320, height: 240, seed: seed)
        return url
    }

    @Test("AC7: pressing Auto again measures the same picture and gives the same values")
    func idempotent() async throws {
        try await RepositoryFiles.withTemporaryDirectory { folder in
            let adjuster = AutoAdjuster(generator: Self.generator)
            let url = try Self.jpeg(in: folder)
            var adjustments = Adjustments()
            adjustments.tone.contrast = 25
            adjustments.presence.vibrance = 30
            // Hand-set Light values the measurement must not see.
            adjustments.exposure.ev = -1.5
            adjustments.tone.highlights = 40
            adjustments.tone.blacks = -60
            let first = try #require(try adjuster.tone(source: url, adjustments: adjustments))
            first.apply(to: &adjustments)
            #expect(try adjuster.tone(source: url, adjustments: adjustments) == first)
            // Whatever the Light values were before.
            #expect(try adjuster.tone(source: url, adjustments: Adjustments(stack: adjustments.editStack)) == first)
            // With the group turned off Auto measures what it will render once it turns it on.
            var off = adjustments
            off.setEnabled(.light, false)
            #expect(try adjuster.tone(source: url, adjustments: off) == first)
            // Contrast and the tone curves are not in the measuring render (the model applies them to
            // the top it holds: see `rendererWithContrastAndCurve`), so the values are the same here.
            var contrasty = adjustments
            contrasty.tone.contrast = 100
            #expect(try adjuster.tone(source: url, adjustments: contrasty) == first)
        }
    }

    @Test("AC8: the grid reads the stored stack, the tab the live values: the same values")
    func gridAndTabAgree() async throws {
        try await RepositoryFiles.withTemporaryDirectory { folder in
            let adjuster = AutoAdjuster(generator: Self.generator)
            for seed in [5, 6, 7] as [UInt64] {
                let url = try Self.jpeg(in: folder, seed: seed)
                var live = Adjustments()
                live.presence.saturation = 20
                live.exposure.ev = 0.5
                #expect(try adjuster.tone(source: url, adjustments: live)
                        == adjuster.tone(source: url, adjustments: Adjustments(stack: live.editStack)))
            }
        }
    }

    @Test("AC6: one change, undone to the exact earlier stack and redone to the same values")
    func oneUndoStep() async throws {
        let fixture = try await CatalogFixture.make()
        let ids = try await fixture.addMasters((1...2).map { CatalogFixture.master($0) })
        let tone = AutoTone.measure(luminances: AutoToneTests.dark)
        let change = try await fixture.catalog.changeEditStacks(ofVersions: ids, historyLabel: "Auto Tone") { values in
            var values = values
            tone.apply(to: &values)
            return values
        }
        #expect(change.before != change.after)
        try await fixture.catalog.setEditStacks(change.before, historyLabel: "Undo Auto Tone")
        for id in ids {
            #expect(try await fixture.catalog.version(id: id)?.editStackHash == EditStack.identity.renderHash)
        }
        try await fixture.catalog.setEditStacks(change.after, historyLabel: "Redo Auto Tone")
        for id in ids {
            #expect(try await fixture.catalog.version(id: id)?.editStackHash == change.after[id]?.renderHash)
        }
    }

    /// AC9: the measurement reads a raw by either decoder. `AutoAdjuster.tone` measures what
    /// `PreviewGenerator.image` gives, from the system decoder where it reads the file and from LibRaw
    /// otherwise; the same file's LibRaw decode is measured directly for comparison.
    static func libRawMeasurement(of url: URL) throws -> AutoTone? {
        let decoded = try LibRawDecoder.decode(url, halfSize: true)
        let pixels = try #require(PixelSample(decoded.image(whiteBalance: nil), engine: ReferenceTests.engine))
        return AutoTone.measure(pixels: pixels.samples())
    }

    @Test("AC9: a camera raw is measured, by whichever decoder this Mac gives it")
    func rawsByEitherDecoder() async throws {
        try await RepositoryFiles.withTemporaryDirectory { folder in
            let adjuster = AutoAdjuster(generator: Self.generator)
            for url in [try LibRawDecoderTests.dng(in: folder, "small"),
                        try LibRawDecoderTests.dng(in: folder, "large", width: 1536, height: 1152)] {
                // A measurement, not "nothing to measure", from a scene that has tones to measure.
                let tone = try #require(try adjuster.tone(source: url, adjustments: .none), "\(url.lastPathComponent)")
                if !SystemRAWDecoder.reads(url) {
                    let viaLibRaw = try #require(try Self.libRawMeasurement(of: url))
                    #expect(abs(tone.exposure - viaLibRaw.exposure) <= 0.5, "\(url.lastPathComponent)")
                }
            }
        }
    }

    @Test("AC9: a raw only LibRaw decodes is measured through AutoAdjuster.tone, as LibRaw's own decode is",
          .enabled(if: !GPUDemosaicDecodeTests.systemReadsSmallXTrans,
                   "The system decoder reads the small X-Trans DNG on this macOS: no raw only LibRaw decodes"))
    func rawOnlyLibRawDecodes() async throws {
        try await RepositoryFiles.withTemporaryDirectory { folder in
            let url = try GPUDemosaicDecodeTests.dng(in: folder, "xtrans", pattern: .xTransSample, width: 252, height: 192)
            #expect(!SystemRAWDecoder.reads(url))
            let adjuster = AutoAdjuster(generator: Self.generator)
            let tone = try #require(try adjuster.tone(source: url, adjustments: .none))
            let direct = try #require(try Self.libRawMeasurement(of: url))
            // The scene decides these: the picture is measured, and the one path gives the other's values.
            #expect(tone != .neutral)
            #expect(abs(tone.exposure - direct.exposure) <= 0.5, "\(tone) against \(direct)")
            #expect(abs(tone.shadows - direct.shadows) <= 25, "\(tone) against \(direct)")
            // Measured on another stack the same file gives another answer: the measurement reads the decode.
            var brighter = Adjustments()
            brighter.whiteBalance = .raw(.tungsten)
            let other = try #require(try adjuster.tone(source: url, adjustments: brighter))
            #expect(other != tone)
        }
    }

    @Test("AC13: a nearly black or nearly blown photo has nothing to measure; a normal one next to it does")
    func nothingToMeasureInFiles() async throws {
        try await RepositoryFiles.withTemporaryDirectory { folder in
            func write(_ name: String, background: CGFloat, patch: CGFloat) throws -> URL {
                let url = folder.appending(path: name)
                let context = try #require(CGContext(data: nil, width: 640, height: 480, bitsPerComponent: 8, bytesPerRow: 0,
                                                     space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                                     bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
                context.setFillColor(CGColor(gray: background, alpha: 1))
                context.fill(CGRect(x: 0, y: 0, width: 640, height: 480))
                // A patch of 0.1 % of the picture.
                context.setFillColor(CGColor(gray: patch, alpha: 1))
                context.fill(CGRect(x: 300, y: 200, width: 20, height: 15))
                try SyntheticImages.write(try #require(context.makeImage()), to: url, type: .png)
                return url
            }
            let black = try write("black.png", background: 0, patch: 0.5)
            let blown = try write("blown.png", background: 1, patch: 0.5)
            let normal = try Self.jpeg(in: folder)
            let adjuster = AutoAdjuster(generator: Self.generator)
            #expect(try adjuster.tone(source: black, adjustments: .none) == nil)
            #expect(try adjuster.tone(source: blown, adjustments: .none) == nil)
            #expect(try adjuster.tone(source: normal, adjustments: .none) != nil)

            // What the Adjust tab and the grid do with the answer: a photo with none keeps its stack
            // exactly, and in a selection only the measured photos are written (one undo step for them).
            var handSet = Adjustments()
            handSet.exposure.ev = -2
            handSet.tone.highlights = 30
            let before = handSet.editStack
            var after = handSet
            if let tone = try adjuster.tone(source: blown, adjustments: handSet) { tone.apply(to: &after) }
            #expect(after == handSet)
            #expect(after.editStack.renderHash == before.renderHash)
            var measured: [Int64: AutoTone] = [:]
            for (id, url) in [(1, black), (2, normal), (3, blown)] as [(Int64, URL)] {
                if let tone = try adjuster.tone(source: url, adjustments: .none) { measured[id] = tone }
            }
            #expect(Set(measured.keys) == [2])
        }
    }

}
