import CoreImage
import Foundation
import PhotoFixtures
import Testing
@testable import PhotoCore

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
    }

    // MARK: AC4

    @Test("AC4: a dark scene gets its shadows opened, a crowded one its highlights recovered")
    func setsTheToneSliders() {
        let dark = AutoTone.measure(luminances: Self.dark)
        #expect(dark.shadows > 0)
        #expect(dark.exposure > 0)
        let crowded = AutoTone.measure(luminances: Self.crowded)
        #expect(crowded.highlights < 0)
        #expect(crowded.whites <= 0)
        // Auto never pushes highlights, whites or blacks up.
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

    @Test("AC5: the result is plain slider values: the same stack and render hash as the same values by hand")
    func plainSliderValues() {
        let tone = AutoTone.measure(luminances: Self.dark)
        var applied = Adjustments()
        tone.apply(to: &applied)
        var byHand = Adjustments()
        byHand.exposure.ev = tone.exposure
        byHand.tone.highlights = tone.highlights
        byHand.tone.shadows = tone.shadows
        byHand.tone.whites = tone.whites
        byHand.tone.blacks = tone.blacks
        #expect(applied.editStack.renderHash == byHand.editStack.renderHash)
        #expect(applied.editStack.operations.map(\.kind.rawValue).sorted().allSatisfy { ["exposure", "tone"].contains($0) })
        // Within the sliders' ranges, on whole steps.
        #expect(Exposure.range.contains(tone.exposure))
        for value in [tone.highlights, tone.shadows, tone.whites, tone.blacks] {
            #expect((-100...100).contains(value) && value == value.rounded())
        }
        // No new operation, no pipeline version change: these change only on purpose.
        #expect(PreviewCacheKey.currentPipelineVersion == 13)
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

    @Test("A picture with nothing between near-black and clipped, or nothing at all, gets no values")
    func nothingToMeasure() {
        #expect(AutoTone.measure(luminances: []) == .neutral)
        #expect(AutoTone.measure(luminances: Array(repeating: 0, count: 100)) == .neutral)
        #expect(AutoTone.measure(luminances: Array(repeating: 1.5, count: 100)) == .neutral)
        // Almost all black, a few dust pixels: below the share the highlight check already disregards.
        #expect(AutoTone.measure(luminances: Array(repeating: 0.0001, count: 10_000) + [0.5, 0.4, 0.3]) == .neutral)
        #expect(AutoTone.measure(luminances: [.nan, .infinity, -1]) == .neutral)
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
            let first = try adjuster.tone(source: url, adjustments: adjustments)
            first.apply(to: &adjustments)
            #expect(try adjuster.tone(source: url, adjustments: adjustments) == first)
            // Whatever the Light values were before.
            #expect(try adjuster.tone(source: url, adjustments: Adjustments(stack: adjustments.editStack)) == first)
            // With the group turned off Auto measures what it will render once it turns it on.
            var off = adjustments
            off.setEnabled(.light, false)
            #expect(try adjuster.tone(source: url, adjustments: off) == first)
            // Contrast, which Auto leaves, is part of what is measured.
            var flat = adjustments
            flat.tone.contrast = 0
            let withoutContrast = try adjuster.tone(source: url, adjustments: flat)
            var contrasty = adjustments
            contrasty.tone.contrast = 100
            let withContrast = try adjuster.tone(source: url, adjustments: contrasty)
            #expect(withoutContrast != withContrast)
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

    /// AC9: the measurement reads a raw by either decoder. The system
    /// decoder's image is what `AutoAdjuster.tone` measures where it reads the
    /// file; LibRaw's is measured directly from the same file.
    @Test("AC9: a camera raw is measured through the system decoder and through LibRaw")
    func rawsByEitherDecoder() async throws {
        try await RepositoryFiles.withTemporaryDirectory { folder in
            let adjuster = AutoAdjuster(generator: Self.generator)
            for url in [try LibRawDecoderTests.dng(in: folder, "small"),
                        try LibRawDecoderTests.dng(in: folder, "large", width: 1536, height: 1152)] {
                // Whichever decoder this Mac gives the file.
                let tone = try adjuster.tone(source: url, adjustments: .none)
                #expect(abs(tone.exposure) <= 4, "\(url.lastPathComponent)")
                // LibRaw's decode of the same file, measured the same way.
                let decoded = try LibRawDecoder.decode(url, halfSize: true)
                let pixels = try #require(PixelSample(decoded.image(whiteBalance: nil), engine: ReferenceTests.engine))
                let viaLibRaw = AutoTone.measure(luminances: pixels.luminances())
                #expect(abs(viaLibRaw.exposure) <= 4, "\(url.lastPathComponent)")
                if !SystemRAWDecoder.reads(url) {
                    // The file is LibRaw's here: the one path gives the other's values.
                    #expect(abs(tone.exposure - viaLibRaw.exposure) <= 0.5, "\(url.lastPathComponent)")
                }
            }
        }
    }
}
