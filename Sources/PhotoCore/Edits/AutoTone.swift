import Foundation

/// What Auto Tone sets: Exposure and the Highlights, Shadows, Whites and
/// Blacks sliders of the Light group, as plain slider values (issue #344).
/// Contrast and every other module are left alone.
///
/// `measure(pixels:)` is the model's decision and is pure: it reads a reduced
/// render made with the Light values it sets (and only those) at their
/// defaults, so pressing Auto again measures the same picture and gives the
/// same values (R9). Nothing here is a new operation: the result is written
/// into `Exposure` and `Tone`, which render as they always did.
///
/// How the numbers are chosen, and why each one is where it is:
///
/// - **Which pixels count.** A pixel whose brightest channel is at or above
///   `clipLine` (0.98, the line the old Auto used) is already clipped and says
///   nothing about how far the rest may rise (R2); a saturated pixel clips in
///   one channel at a luminance far below 0.98, so the brightest channel, not
///   luminance, decides (R1). Pixels below `blackFloor` (five stops under mid
///   grey) are near-black and do not say how bright the scene is (R3): by
///   luminance for the key, by brightest channel for the highlights protected.
///   With fewer than half a percent of the picture left for the key (the share
///   the old Auto's highlight check already disregarded) there is no
///   measurement: `measure` returns nil and the callers change nothing, leave
///   the photo's values as they are and record no undo step (R14).
/// - **Exposure.** The median luminance of the included pixels says how bright
///   the scene is. It is brought `keyFraction` of the way to mid grey, in
///   stops, not all of it (R4): a map x -> x^(1/2) in log space keeps the order
///   of every scene, so a dark scene stays darker than an average one after
///   Auto, and an average scene (already at mid grey) is left where it is
///   (R11). The result is capped so the 99.5th percentile of the brightest
///   channel does not pass `protectLine` (R1); unlike the old Auto there is no
///   one-stop allowance. Where the key asks for more than that cap, the
///   Highlights and Whites sliders hold the top (below).
/// - **Contrast and the point curves** are left alone but modelled: the
///   renderer applies Exposure, then one table that holds Whites, Blacks,
///   Contrast and the curves, so `rendered` takes the photo's own Contrast and
///   curves (`Finish`) and the measuring render has both at their defaults
///   (`neutralized`): the top is held through the table the photo will have.
/// - **Highlights and Whites** share the load: both are set to the same
///   fraction `t` of their range (negative: recover). `t` is the smallest
///   value (a whole number) for which no more than half a percent of the
///   protected pixels end at or above `protectLine` (1.5 % under the clip
///   line, for the model's small differences from the renderer), every one of them checked
///   (a prefix of the pixels sorted by brightest channel: those that reach the
///   line even with the most local lift a pixel could have), through the
///   renderer's own curves (`rendered`: `LocalToneCurve.stops`,
///   `ToneTable.tone`, with the local gain read from the pixel's smoothed
///   luminance, `Sample.local`, as the renderer reads it, and the table
///   applied to its brightest channel). Exposure may rise past the
///   cap only as far as `t = 1` can hold the top. They are never positive.
///   Highlights recover by luminance, so they do little for a saturated pixel
///   of low luminance; Whites act on the channel itself.
/// - **Shadows** lift the 10th percentile, after Exposure, `keyFraction` of the
///   stops between it and `shadowLine` (two stops under mid grey), as the key
///   is moved (R5, ruling 18): half the distance, so a deep shade stays a
///   shade and the picture does not go flat. They do not make up for Exposure
///   the highlights held back (no spillover): the key is kept, not pushed in
///   through the shadows. Solved with `LocalToneCurve.stops`, which is linear
///   in the slider (`shadowsLift`). Shadows lift by luminance too, so a
///   saturated pixel can be lifted into clipping: if the whole range of
///   Highlights and Whites cannot hold the top, Shadows come back until it holds.
/// - **Blacks** are only lowered, and only for a flat picture: when the 1st
///   percentile of the unclipped pixels, near-black ones included, lies above
///   `shadowLine`, Blacks go from 0 at the line to -100 at mid grey, in
///   proportion to the stops between. A picture with real blacks is left
///   alone, and Blacks never lift (Shadows open a dark scene). The slider moves
///   a tone by `blacks * 0.15 * (1 - v)^4` (`ToneTable.tone`), so its reach
///   falls steeply toward the bright end; where that value would change the
///   median included tone by less than `blacksMinimumChange` (0.05 stops,
///   Exposure's own step), as `rendered` measures it, they stay 0 (R13,
///   ruling 12): a high-key picture hardly moves, whatever its darkest tail does.
/// - **Checked with a real render** (R15, ruling 15; `verified`, called by
///   `AutoAdjuster.tone`). All of the above is a model of Exposure, the local
///   gain, the tone table, Contrast and the curves. What the renderer applies
///   after them (Saturation, Vibrance, the mixer, grading, masks, a look-up
///   table, Dehaze, Clarity) is not in it. So the values are applied to a
///   render of the same 256 px copy through the actual renderer with the
///   photo's whole stack, and the pixels that end at or above `clipLine` and
///   were not there before Auto (`baseline`) are counted. More than
///   `clipTolerance` (0.5 % of the picture) and Exposure, Highlights and
///   Whites are pulled back (`backedOff`, a bisection on one parameter) until
///   the render passes. A model that is right is returned untouched. If not
///   even the strongest pull-back passes, Auto Tone changes nothing (nil,
///   ruling 17).
/// - **Which decode.** Every render, the model's and the check's, is over the
///   decode the loupe and export give that stack (`PreviewGenerator.SharedDecode`).
///   On a raw the system decoder reads, Highlights below 0 decode with the
///   range above white kept, which is brighter in the highlights. When the
///   model's values would be rendered from that decode, the model measures
///   again from it (`AutoAdjuster.tone`), with Exposure at 0, so that it
///   predicts the picture its values give; what was already clipped before
///   Auto still comes from the decode the photo has with the five values at 0
///   (`Sample.clipped`). Exposure below 0 is the decoder's on such a raw
///   (issue #346), applied before its tone curve, so it darkens the midtones a
///   little more than the model's gain does; the check renders it as it is.
public struct AutoTone: Sendable, Equatable {
    public var exposure: Double = 0
    public var highlights: Double = 0
    public var shadows: Double = 0
    public var whites: Double = 0
    public var blacks: Double = 0

    public init(exposure: Double = 0, highlights: Double = 0, shadows: Double = 0, whites: Double = 0, blacks: Double = 0) {
        self.exposure = exposure
        self.highlights = highlights
        self.shadows = shadows
        self.whites = whites
        self.blacks = blacks
    }

    public static let neutral = AutoTone()

    // MARK: Writing

    /// Writes the values into `adjustments`' Light group and turns the group
    /// back on if it was off, as moving one of its sliders does.
    public func apply(to adjustments: inout Adjustments) {
        adjustments.exposure.ev = exposure
        adjustments.tone.highlights = highlights
        adjustments.tone.shadows = shadows
        adjustments.tone.whites = whites
        adjustments.tone.blacks = blacks
        adjustments.setEnabled(.light, true)
    }

    /// `adjustments` as the measurement sees the photo: the values Auto Tone
    /// sets at their defaults, Contrast and the tone curves at theirs too (they
    /// act in the same table as Whites and Blacks, after Exposure, so the model
    /// applies them itself: `Finish`), everything else as is.
    static func neutralized(_ adjustments: Adjustments) -> Adjustments {
        var measured = adjustments
        measured.setEnabled(.light, true)
        measured.exposure = Exposure()
        measured.tone.contrast = 0
        measured.toneCurve = ToneCurve()
        measured.tone.highlights = 0
        measured.tone.shadows = 0
        measured.tone.whites = 0
        measured.tone.blacks = 0
        return measured
    }

    // MARK: Constants

    /// Brightest channel (linear, working space) from which a pixel counts as clipped.
    static let clipLine = 0.98
    /// The line the model keeps a protected pixel under: 1.5 % below `clipLine`. The renderer ends a
    /// pixel up to 1.26 % above the model (measured with the renderer's smoothed luminance in the
    /// model, `rendererResidual`: the lamp and eight scenes of small lights, up to 1.26 % over and
    /// 3 % under it), so a pixel the model puts at this line stays under `clipLine` there. This is only
    /// the model's margin: what the renderer does is checked by `verified`, which is also why the margin
    /// is no wider (a wider one would darken pictures to cover what the check already covers).
    static let protectLine = 0.965
    static let midGrey = 0.18
    /// Five stops under mid grey.
    static let blackFloor = midGrey / 32
    /// Two stops under mid grey: where the Shadows slider's lift, at its
    /// maximum, is about a stop (`LocalToneCurve.stops`).
    static let shadowLine = midGrey / 4
    /// How much of the distance from the scene's median to mid grey Exposure
    /// covers, in stops; and, by ruling 18, how much of the distance from the
    /// 10th percentile to `shadowLine` Shadows covers (`shadowsLift`).
    static let keyFraction = 0.5
    static let highlightPercentile = 0.995
    static let shadowPercentile = 0.10
    static let blackPercentile = 0.01
    /// Smallest share of the picture that must lie between near-black and clipped.
    static let minimumShare = 0.005
    /// Blacks that would change the median included tone by less than this (stops, Exposure's own step) stay 0.
    static let blacksMinimumChange = 0.05
    /// Exposure's slider step, 0.05 EV: `stepsPerEV` steps to a stop.
    static let exposureStep = 0.05
    static let stepsPerEV = 20.0
    static let exposureLimit = 4.0

    // MARK: Measurement

    /// One pixel of the measuring render: its Rec. 2020 luminance, which sets
    /// the scene's key (R3, R4), and its brightest channel, which says whether
    /// it clips and how far it may rise (R1, R2). A neutral pixel has the same
    /// value for both.
    public struct Sample: Sendable, Equatable {
        public var luminance: Double
        public var peak: Double
        /// The luminance the renderer's local gain (Shadows, negative Highlights) reads at this
        /// pixel: its smoothed luminance (`AdjustmentRenderer.smoothedLuminance`), which near the
        /// edge of a small bright feature over a dark area is far below the feature's own. The
        /// pixel's own luminance when not given.
        public var local: Double
        /// Already clipped before Auto (R2): ignored, never protected. By default whether `peak` is
        /// at or above `clipLine`. A measurement over the decode with the range above white kept
        /// (`AutoAdjuster.tone`) takes it from the decode the photo has before Auto instead, where
        /// a pixel that is not clipped can be over `clipLine` in the brighter decode and must then be
        /// brought under it, not ignored.
        public var clipped: Bool

        public init(luminance: Double, peak: Double, local: Double? = nil, clipped: Bool? = nil) {
            self.luminance = luminance
            self.peak = peak
            self.local = local ?? luminance
            self.clipped = clipped ?? (peak >= AutoTone.clipLine)
        }

        public init(neutral value: Double) {
            self.init(luminance: value, peak: value)
        }
    }

    /// The photo's own Contrast and tone curves, which Auto Tone leaves alone
    /// and the renderer applies in the same table as Whites and Blacks.
    public struct Finish: Sendable {
        let contrast: Double
        private let composite: MonotoneSpline?
        private let channels: [MonotoneSpline?]

        public static let none = Finish(contrast: 0, curve: ToneCurve())

        /// `contrast` in slider units (-100 ... 100).
        public init(contrast: Double, curve: ToneCurve) {
            self.contrast = contrast / 100
            composite = ToneCurve.isIdentity(curve.rgb) ? nil : MonotoneSpline(curve.rgb)
            channels = [curve.red, curve.green, curve.blue].map { points in
                ToneCurve.isIdentity(points) ? nil : MonotoneSpline(points)
            }
        }

        /// What `adjustments` renders with once Auto Tone has written its values: its stored Contrast
        /// (the Light group is turned on) and the curve as it renders now (off means identity).
        public init(_ adjustments: Adjustments) {
            self.init(contrast: adjustments.tone.contrast, curve: adjustments.effective.toneCurve)
        }

        /// The curves after the parametric controls, as `ToneTable.rgbTable` builds them: the
        /// composite, then each channel's own. Which channel is brightest is not known here, so the
        /// largest of the three (an upper bound, exact when only the composite is set).
        func apply(_ toned: Double) -> Double {
            let shaped = composite.map { spline in ToneTable.extend(toned) { spline.value(at: $0) } } ?? toned
            return channels.map { channel in
                channel.map { spline in ToneTable.extend(shaped) { spline.value(at: $0) } } ?? shaped
            }.max() ?? shaped
        }
    }

    /// The values for the photo, or nil when there is too little to measure
    /// (almost all of it near-black or clipped, R14): then nothing is to be
    /// changed. `finish` is the photo's own Contrast and curves.
    public static func measure(pixels: [Sample], finish: Finish = .none) -> AutoTone? {
        let valid = pixels.filter {
            $0.luminance.isFinite && $0.luminance >= 0 && $0.peak.isFinite && $0.peak >= 0 && $0.local.isFinite && $0.local >= 0
        }
        let unclipped = valid.filter { !$0.clipped }
        // The pixels whose highlights are protected: not clipped, not near-black by their brightest channel.
        let pool = unclipped.filter { $0.peak >= blackFloor }.sorted { $0.peak < $1.peak }
        // The pixels that say how bright the scene is: the same, by luminance.
        let included = pool.map(\.luminance).filter { $0 >= blackFloor }.sorted()
        guard !included.isEmpty, Double(included.count) >= minimumShare * Double(valid.count) else { return nil }

        let median = percentile(included, 0.5)
        let key = keyFraction * log2(midGrey / median)
        let peaks = pool.map(\.peak)
        let headroom = log2(protectLine / percentile(peaks, highlightPercentile))

        // Whether `tone` takes more of the protected pixels to their line (`protectLine`, or
        // `clipLine` for a pixel already between the two) than the share the
        // picture may lose (the share the old Auto's percentile check disregarded). Every pixel
        // counts: Shadows and Highlights act by luminance, so a saturated pixel (high channel, low
        // luminance) can clip where a neutral one of a brighter channel does not. The pool is sorted
        // by brightest channel and the output grows with it, so only the pixels from the first that
        // would clip with the most local lift in the pool (its lowest smoothed luminance) are rendered.
        let allowed = Int(minimumShare * Double(pool.count))
        let lowestLocal = pool.map(\.local).min() ?? 0
        func clips(_ tone: AutoTone) -> Bool {
            var first = 0, end = pool.count
            while first < end {
                let middle = (first + end) / 2
                if rendered(Sample(luminance: lowestLocal, peak: pool[middle].peak), tone, finish) >= protectLine {
                    end = middle
                } else {
                    first = middle + 1
                }
            }
            guard pool.count - first > allowed else { return false }
            var count = 0
            for pixel in pool[first...] {
                let line = pixel.peak < protectLine ? protectLine : clipLine
                if rendered(pixel, tone, finish) >= line {
                    count += 1
                    if count > allowed { return true }
                }
            }
            return false
        }

        // Shadows: lift the lower tones half the way to the shadow line, as the key is moved (ruling 18).
        let low = percentile(included, shadowPercentile)
        func shadows(for exposure: Double) -> Double {
            shadowsLift(low: low * exp2(exposure))
        }
        /// `amount` (0 ... 100) of recovery in Highlights and Whites, both.
        func values(exposure: Double, amount: Double) -> AutoTone {
            let recovery = amount == 0 ? 0 : -amount
            return AutoTone(exposure: exposure, highlights: recovery, shadows: shadows(for: exposure), whites: recovery)
        }

        // Exposure: the key, held where the sliders can still keep the top.
        var exposure: Double
        if key <= headroom {
            exposure = min(rounded(key), roundedDown(headroom))
        } else {
            exposure = roundedDown(largest(in: headroom...key) { !clips(values(exposure: $0, amount: 100)) })
        }
        exposure = min(max(exposure, -exposureLimit), exposureLimit)

        // Highlights and Whites: the smallest shared whole amount that keeps the top. When even the
        // whole range cannot, the Shadows lift that reaches the top goes back instead.
        var tone = values(exposure: exposure, amount: 0)
        if clips(tone) {
            if clips(values(exposure: exposure, amount: 100)) {
                tone = values(exposure: exposure, amount: 100)
                tone.shadows = largest(in: 0...tone.shadows) { shadows in
                    var candidate = tone
                    candidate.shadows = shadows
                    return !clips(candidate)
                }.rounded(.down)
            } else {
                let amount = smallest(in: 0...100) { !clips(values(exposure: exposure, amount: $0)) }
                // Rounded up to the slider's step, so the top never ends above the line.
                tone = values(exposure: exposure, amount: (amount - 1e-9).rounded(.up))
            }
        }

        // Blacks: only a flat picture, in proportion to how far its darkest tones lie above the
        // shadow line; none for a high-key one (above mid grey the slider has no reach), and none
        // where they would change the median included tone by under `blacksMinimumChange` (R13).
        let darkest = percentile(unclipped.map(\.luminance).sorted(), blackPercentile) * exp2(exposure)
        let blacks = proposedBlacks(darkest: darkest)
        if blacks < 0, medianChange(ofBlacks: blacks, in: tone, over: included, finish: finish) >= blacksMinimumChange {
            tone.blacks = blacks
        }
        return tone
    }

    /// The Shadows value that lifts a tone at `low` (the 10th percentile of the included luminances,
    /// after Auto's Exposure) `keyFraction` of the stops between it and `shadowLine`, as Exposure moves
    /// the key (R5, ruling 18). It depends on nothing else: not on how much Exposure the highlights
    /// held back (no spillover), so a scene that is short of its key is not opened up to make up for
    /// it. The lift in stops is the renderer's own (`LocalToneCurve.stops`, read at `low`, as the local
    /// gain reads it), which is linear in the slider, so the value is the stops wanted over the stops
    /// the whole slider gives there, rounded to a whole step and never more than 100. 0 for a tone at
    /// or above the line, and for a lift under `exposureStep` (Exposure's own step, the smallest change
    /// Auto Tone treats as worth making).
    static func shadowsLift(low: Double) -> Double {
        guard low > 0 else { return 0 }
        let wanted = keyFraction * log2(shadowLine / low)
        guard wanted > exposureStep else { return 0 }
        let perSlider = LocalToneCurve(shadows: 1, recovery: 0).stops(luminance: low)
        return (min(perSlider > 1e-9 ? wanted / perSlider : 1, 1) * 100).rounded()
    }

    // MARK: Verification with a real render (R15, ruling 15)

    /// The share of the picture that may be newly clipped (A2, R1), as a count of pixels.
    static let clipTolerance = 0.005
    /// Steps of the bisection that pulls the values back: the back-off is found to 1/64 of its range.
    static let backOffSteps = 6

    /// The stack Auto Tone's clipping is judged against, "before Auto": the photo with the five
    /// values Auto sets at their defaults (Exposure 0, Highlights, Shadows, Whites and Blacks 0, the
    /// Light group on, as `apply` leaves it) and everything else as the photo has it, Contrast and
    /// the tone curves included. A function of the photo's other adjustments only, never of the Light
    /// values it has now, which Auto overwrites, so pressing Auto again judges against the same
    /// picture (R9). A pixel counts as newly clipped when its brightest channel is at or above
    /// `clipLine` with `tone` applied to this stack and was below it in this one.
    static func baseline(_ adjustments: Adjustments) -> Adjustments {
        var baseline = neutralized(adjustments)
        baseline.tone.contrast = adjustments.tone.contrast
        baseline.toneCurve = adjustments.toneCurve
        return baseline
    }

    /// Pixels allowed to be newly clipped in a picture of `pixelCount` pixels.
    static func allowedNewlyClipped(in pixelCount: Int) -> Int {
        Int(clipTolerance * Double(pixelCount))
    }

    /// These values pulled back by `fraction` (0 ... 1) of the way to the strongest back-off:
    /// Exposure down to `-exposureLimit`, Highlights and Whites to -100 (full recovery), each
    /// rounded to its slider's step. Shadows and Blacks stay as they are.
    func backedOff(by fraction: Double) -> AutoTone {
        func whole(_ value: Double) -> Double {
            let rounded = (value + fraction * (-100 - value)).rounded()
            return rounded == 0 ? 0 : rounded
        }
        var pulled = self
        let lowered = Self.rounded(exposure + fraction * (-Self.exposureLimit - exposure))
        pulled.exposure = lowered == 0 ? 0 : lowered
        pulled.highlights = whole(highlights)
        pulled.whites = whole(whites)
        return pulled
    }

    /// `proposed`, or when a real render shows it clipping more pixels than `allowed`, the values
    /// pulled back until it does not. `newlyClipped` renders the photo with its full stack and the
    /// given values and counts the pixels newly clipped (`baseline`).
    ///
    /// The model is a first guess: it knows Exposure, the local gain, the table and the photo's
    /// Contrast and curves, and nothing after them (Saturation, Vibrance, the mixer, masks, look-up
    /// tables, Dehaze, Clarity). When its values pass, they are returned untouched. When not, one
    /// parameter, how far to go from the proposed Exposure, Highlights and Whites towards the
    /// strongest back-off (`backedOff`), is bisected `backOffSteps` times: at most `backOffSteps + 2`
    /// renders in all, and only values a render has shown to pass are returned. If not even the
    /// strongest back-off passes (an adjustment that brightens whatever Exposure does), there is no
    /// answer: nil, and the callers change nothing, as when there is nothing to measure (ruling 17,
    /// R14).
    static func verified(_ proposed: AutoTone, allowed: Int,
                         newlyClipped: (AutoTone) throws -> Int) rethrows -> AutoTone? {
        if try newlyClipped(proposed) <= allowed { return proposed }
        var passing: AutoTone?
        var low = 0.0, high = 1.0
        for _ in 0..<backOffSteps {
            let middle = (low + high) / 2
            let candidate = proposed.backedOff(by: middle)
            if try newlyClipped(candidate) <= allowed {
                passing = candidate
                high = middle
            } else {
                low = middle
            }
        }
        if let passing { return passing }
        let strongest = proposed.backedOff(by: 1)
        return try newlyClipped(strongest) <= allowed ? strongest : nil
    }

    /// The Blacks value for a flat picture whose darkest tones (after Exposure)
    /// are at `darkest`: 0 at `shadowLine`, -100 at mid grey, in proportion to
    /// the stops between; 0 outside that range.
    static func proposedBlacks(darkest: Double) -> Double {
        guard darkest > shadowLine, darkest <= midGrey else { return 0 }
        return -(log2(darkest / shadowLine) / log2(midGrey / shadowLine) * 100).rounded()
    }

    /// The change, in stops, that setting Blacks to `blacks` makes to the
    /// median of the neutral tones `luminances` (the model's, `rendered`), with
    /// the rest of `tone` as it is. The median, not the largest change: that is
    /// set by the scene's darkest tail, where the slider reaches furthest.
    static func medianChange(ofBlacks blacks: Double, in tone: AutoTone, over luminances: [Double],
                             finish: Finish = .none) -> Double {
        guard !luminances.isEmpty else { return 0 }
        let median = luminances.sorted()[luminances.count / 2]
        var with = tone
        with.blacks = blacks
        var without = tone
        without.blacks = 0
        let before = rendered(median, without, finish), after = rendered(median, with, finish)
        guard before > 0, after > 0 else { return 0 }
        return abs(log2(after / before))
    }

    // MARK: The renderer's curves

    /// The luminance a pixel of `luminance` ends at after `tone`, for a
    /// neutral pixel: Exposure in linear light, the local gain (Shadows and
    /// negative Highlights) read at the pixel's own luminance (a neutral pixel
    /// has no smoothed estimate), then the tone table in the sRGB encoding, as
    /// `AdjustmentRenderer.globalSteps` orders them.
    static func rendered(_ luminance: Double, _ tone: AutoTone, _ finish: Finish = .none) -> Double {
        rendered(Sample(neutral: luminance), tone, finish)
    }

    /// The brightest channel of `pixel` after `tone`. Exposure scales every
    /// channel; the local gain reads the pixel's smoothed luminance, `local`
    /// (so a saturated
    /// pixel of low luminance is lifted by Shadows as much as a grey one of
    /// that luminance, which is why the renderer can clip it); then the one
    /// table of the renderer (`AdjustmentRenderer.globalSteps`): Blacks, Whites
    /// and Contrast (`ToneTable.tone`), then the photo's curves (`finish`),
    /// acting on each channel, the brightest included.
    static func rendered(_ pixel: Sample, _ tone: AutoTone, _ finish: Finish = .none) -> Double {
        let scale = exp2(tone.exposure)
        let local = LocalToneCurve(shadows: tone.shadows / 100, recovery: max(-tone.highlights, 0) / 100)
        let lifted = pixel.peak * scale * local.gain(luminance: pixel.local * scale)
        let table = ToneTable(contrast: finish.contrast, highlights: max(tone.highlights, 0) / 100,
                              whites: tone.whites / 100, blacks: tone.blacks / 100)
        return decode(finish.apply(table.tone(encode(lifted))))
    }

    static func encode(_ linear: Double) -> Double {
        linear <= 0.003_130_8 ? 12.92 * linear : 1.055 * pow(linear, 1 / 2.4) - 0.055
    }

    static func decode(_ encoded: Double) -> Double {
        encoded <= 0.040_45 ? encoded / 12.92 : pow((encoded + 0.055) / 1.055, 2.4)
    }

    // MARK: Helpers

    private static func percentile(_ sorted: [Double], _ share: Double) -> Double {
        sorted[min(sorted.count - 1, Int(Double(sorted.count) * share))]
    }

    /// `ev` on Exposure's step, written as the value typed: a whole number of steps divided by
    /// `stepsPerEV`, which is the double nearest the decimal (2.3), where multiplying by `exposureStep`
    /// is not (2.3000000000000003: another render hash than the value typed by hand; QA Q1, R7).
    static func rounded(_ ev: Double) -> Double { (ev * stepsPerEV).rounded() / stepsPerEV }

    static func roundedDown(_ ev: Double) -> Double { (ev * stepsPerEV + 1e-9).rounded(.down) / stepsPerEV }

    /// The largest value of `range` for which `holds` is true, given that it is
    /// true at the lower end and holds for every smaller value.
    private static func largest(in range: ClosedRange<Double>, where holds: (Double) -> Bool) -> Double {
        if holds(range.upperBound) { return range.upperBound }
        var low = range.lowerBound, high = range.upperBound
        for _ in 0..<24 {
            let middle = (low + high) / 2
            if holds(middle) { low = middle } else { high = middle }
        }
        return low
    }

    /// The smallest value of `range` for which `holds` is true, given that it
    /// is true at the upper end and holds for every larger value.
    private static func smallest(in range: ClosedRange<Double>, where holds: (Double) -> Bool) -> Double {
        var low = range.lowerBound, high = range.upperBound
        for _ in 0..<24 {
            let middle = (low + high) / 2
            if holds(middle) { high = middle } else { low = middle }
        }
        return high
    }
}
