import Foundation

/// What Auto Tone sets: Exposure and the Highlights, Shadows, Whites and
/// Blacks sliders of the Light group, as plain slider values (issue #344).
/// Contrast and every other module are left alone.
///
/// `measure(pixels:)` is the whole decision and is pure: it reads a reduced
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
///   measurement and nothing is set.
/// - **Exposure.** The median luminance of the included pixels says how bright
///   the scene is. It is brought `keyFraction` of the way to mid grey, in
///   stops, not all of it (R4): a map x -> x^(1/2) in log space keeps the order
///   of every scene, so a dark scene stays darker than an average one after
///   Auto, and an average scene (already at mid grey) is left where it is
///   (R11). The result is capped so the 99.5th percentile of the brightest
///   channel does not pass `clipLine` (R1); unlike the old Auto there is no
///   one-stop allowance. Where the key asks for more than that cap, the
///   Highlights and Whites sliders hold the top (below).
/// - **Highlights and Whites** share the load: both are set to the same
///   fraction `t` of their range (negative: recover). `t` is the smallest
///   value for which no more than half a percent of the protected pixels (the
///   brightest two percent are evaluated) end at or above `clipLine`, taken
///   through the renderer's own curves (`rendered`: `LocalToneCurve.stops`,
///   `ToneTable.tone`, with the local gain read from the pixel's luminance and
///   the table applied to its brightest channel). Exposure may rise past the
///   cap only as far as `t = 1` can hold the top. They are never positive.
///   Highlights recover by luminance, so they do little for a saturated pixel
///   of low luminance; Whites act on the channel itself.
/// - **Shadows** lift the 10th percentile to `shadowLine` (two stops under mid
///   grey) and make up any part of the key's Exposure that the highlights did
///   not allow. Solved with `LocalToneCurve.stops`, which is linear in the
///   slider. Shadows lift by luminance too, so a saturated pixel can be lifted
///   into clipping: if the whole range of Highlights and Whites cannot hold
///   the top, Shadows come back until it holds.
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
    /// sets at their defaults, the Light group on (Contrast, which Auto leaves,
    /// then counts as it will once the group is on), everything else as is.
    static func neutralized(_ adjustments: Adjustments) -> Adjustments {
        var measured = adjustments
        measured.setEnabled(.light, true)
        measured.exposure = Exposure()
        measured.tone.highlights = 0
        measured.tone.shadows = 0
        measured.tone.whites = 0
        measured.tone.blacks = 0
        return measured
    }

    // MARK: Constants

    /// Brightest channel (linear, working space) from which a pixel counts as clipped.
    static let clipLine = 0.98
    static let midGrey = 0.18
    /// Five stops under mid grey.
    static let blackFloor = midGrey / 32
    /// Two stops under mid grey: where the Shadows slider's lift, at its
    /// maximum, is about a stop (`LocalToneCurve.stops`).
    static let shadowLine = midGrey / 4
    /// How much of the distance from the scene's median to mid grey Exposure
    /// covers, in stops.
    static let keyFraction = 0.5
    static let highlightPercentile = 0.995
    static let shadowPercentile = 0.10
    static let blackPercentile = 0.01
    /// Smallest share of the picture that must lie between near-black and clipped.
    static let minimumShare = 0.005
    /// The brightest share of the protected pixels `measure` checks against the clip line.
    static let guardShare = 0.02
    /// Blacks that would change the median included tone by less than this (stops, Exposure's own step) stay 0.
    static let blacksMinimumChange = 0.05
    static let exposureStep = 0.05
    static let exposureLimit = 4.0

    // MARK: Measurement

    /// One pixel of the measuring render: its Rec. 2020 luminance, which sets
    /// the scene's key (R3, R4), and its brightest channel, which says whether
    /// it clips and how far it may rise (R1, R2). A neutral pixel has the same
    /// value for both.
    public struct Sample: Sendable, Equatable {
        public var luminance: Double
        public var peak: Double

        public init(luminance: Double, peak: Double) {
            self.luminance = luminance
            self.peak = peak
        }

        public init(neutral value: Double) {
            self.init(luminance: value, peak: value)
        }
    }

    /// `measure(pixels:)` for neutral pixels (luminance only).
    public static func measure(luminances: [Double]) -> AutoTone {
        measure(pixels: luminances.map { Sample(neutral: $0) })
    }

    public static func measure(pixels: [Sample]) -> AutoTone {
        let valid = pixels.filter { $0.luminance.isFinite && $0.luminance >= 0 && $0.peak.isFinite && $0.peak >= 0 }
        let unclipped = valid.filter { $0.peak < clipLine }
        // The pixels whose highlights are protected: not clipped, not near-black by their brightest channel.
        let pool = unclipped.filter { $0.peak >= blackFloor }.sorted { $0.peak < $1.peak }
        // The pixels that say how bright the scene is: the same, by luminance.
        let included = pool.map(\.luminance).filter { $0 >= blackFloor }.sorted()
        guard !included.isEmpty, Double(included.count) >= minimumShare * Double(valid.count) else { return .neutral }

        let median = percentile(included, 0.5)
        let key = keyFraction * log2(midGrey / median)
        let peaks = pool.map(\.peak)
        let headroom = log2(clipLine / percentile(peaks, highlightPercentile))

        // Whether `tone` takes more of the protected pixels to the clip line than the share the
        // picture may lose (the share the old Auto's percentile check disregarded). Only the
        // brightest `guardShare` of the pool is evaluated: Shadows lifts by luminance, so a
        // saturated pixel (high channel, low luminance) can clip where a neutral one at the
        // same channel does not, which is why the brightest pixel alone is not enough.
        let guards = pool.suffix(max(Int((Double(pool.count) * guardShare).rounded(.up)), 1))
        let allowed = Int(minimumShare * Double(pool.count))
        func clips(_ tone: AutoTone) -> Bool {
            var count = 0
            for pixel in guards where rendered(pixel, tone) >= clipLine {
                count += 1
                if count > allowed { return true }
            }
            return false
        }

        // Shadows: lift the lower tones to the shadow line, and cover what Exposure could not.
        let low = percentile(included, shadowPercentile)
        func shadows(for exposure: Double) -> Double {
            let needed = max(key - exposure, 0, log2(shadowLine / (low * exp2(exposure))))
            guard needed > exposureStep else { return 0 }
            let perSlider = LocalToneCurve(shadows: 1, recovery: 0).stops(luminance: low * exp2(exposure))
            return (min(perSlider > 1e-9 ? needed / perSlider : 1, 1) * 100).rounded()
        }
        func values(exposure: Double, recovery: Double) -> AutoTone {
            AutoTone(exposure: exposure, highlights: -recovery * 100, shadows: shadows(for: exposure),
                     whites: -recovery * 100)
        }

        // Exposure: the key, held where the sliders can still keep the top.
        var exposure: Double
        if key <= headroom {
            exposure = min(rounded(key), roundedDown(headroom))
        } else {
            exposure = roundedDown(largest(in: headroom...key) { !clips(values(exposure: $0, recovery: 1)) })
        }
        exposure = min(max(exposure, -exposureLimit), exposureLimit)

        // Highlights and Whites: the smallest shared fraction that keeps the top. When even the
        // whole range cannot, the Shadows lift that reaches the top goes back instead.
        var tone = values(exposure: exposure, recovery: 0)
        if clips(tone) {
            if clips(values(exposure: exposure, recovery: 1)) {
                tone = values(exposure: exposure, recovery: 1)
                tone.shadows = largest(in: 0...tone.shadows) { shadows in
                    var candidate = tone
                    candidate.shadows = shadows
                    return !clips(candidate)
                }.rounded(.down)
            } else {
                let fraction = smallest(in: 0...1) { !clips(values(exposure: exposure, recovery: $0)) }
                // Rounded up, so the top never ends above the line for the slider's step.
                let amount = (fraction * 100 - 1e-9).rounded(.up)
                tone = values(exposure: exposure, recovery: amount / 100)
            }
        }

        // Blacks: only a flat picture, in proportion to how far its darkest tones lie above the
        // shadow line; none for a high-key one (above mid grey the slider has no reach), and none
        // where they would change the median included tone by under `blacksMinimumChange` (R13).
        let darkest = percentile(unclipped.map(\.luminance).sorted(), blackPercentile) * exp2(exposure)
        let blacks = proposedBlacks(darkest: darkest)
        if blacks < 0, medianChange(ofBlacks: blacks, in: tone, over: included) >= blacksMinimumChange {
            tone.blacks = blacks
        }
        return tone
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
    static func medianChange(ofBlacks blacks: Double, in tone: AutoTone, over luminances: [Double]) -> Double {
        guard !luminances.isEmpty else { return 0 }
        let median = luminances.sorted()[luminances.count / 2]
        var with = tone
        with.blacks = blacks
        var without = tone
        without.blacks = 0
        let before = rendered(median, without), after = rendered(median, with)
        guard before > 0, after > 0 else { return 0 }
        return abs(log2(after / before))
    }

    // MARK: The renderer's curves

    /// The luminance a pixel of `luminance` ends at after `tone`, for a
    /// neutral pixel: Exposure in linear light, the local gain (Shadows and
    /// negative Highlights) taken from the pixel's own luminance in place of
    /// the smoothed estimate, then the tone table in the sRGB encoding, as
    /// `AdjustmentRenderer.globalSteps` orders them.
    static func rendered(_ luminance: Double, _ tone: AutoTone) -> Double {
        rendered(Sample(neutral: luminance), tone)
    }

    /// The brightest channel of `pixel` after `tone`. Exposure scales every
    /// channel; the local gain reads the pixel's luminance (so a saturated
    /// pixel of low luminance is lifted by Shadows as much as a grey one of
    /// that luminance, which is why the renderer can clip it); the tone table
    /// acts on each channel, the brightest included.
    static func rendered(_ pixel: Sample, _ tone: AutoTone) -> Double {
        let scale = exp2(tone.exposure)
        let local = LocalToneCurve(shadows: tone.shadows / 100, recovery: max(-tone.highlights, 0) / 100)
        let lifted = pixel.peak * scale * local.gain(luminance: pixel.luminance * scale)
        let table = ToneTable(highlights: max(tone.highlights, 0) / 100, whites: tone.whites / 100,
                              blacks: tone.blacks / 100)
        return decode(table.tone(encode(lifted)))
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

    private static func rounded(_ ev: Double) -> Double { (ev / exposureStep).rounded() * exposureStep }

    private static func roundedDown(_ ev: Double) -> Double { (ev / exposureStep + 1e-9).rounded(.down) * exposureStep }

    /// The largest value of `range` for which `holds` is true, given that it is
    /// true at the lower end and holds for every smaller value.
    private static func largest(in range: ClosedRange<Double>, where holds: (Double) -> Bool) -> Double {
        if holds(range.upperBound) { return range.upperBound }
        var low = range.lowerBound, high = range.upperBound
        for _ in 0..<40 {
            let middle = (low + high) / 2
            if holds(middle) { low = middle } else { high = middle }
        }
        return low
    }

    /// The smallest value of `range` for which `holds` is true, given that it
    /// is true at the upper end and holds for every larger value.
    private static func smallest(in range: ClosedRange<Double>, where holds: (Double) -> Bool) -> Double {
        var low = range.lowerBound, high = range.upperBound
        for _ in 0..<40 {
            let middle = (low + high) / 2
            if holds(middle) { high = middle } else { low = middle }
        }
        return high
    }
}
