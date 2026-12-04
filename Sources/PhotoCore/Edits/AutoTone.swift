import Foundation

/// What Auto Tone sets: Exposure and the Highlights, Shadows, Whites and
/// Blacks sliders of the Light group, as plain slider values (issue #344).
/// Contrast and every other module are left alone.
///
/// `measure(luminances:)` is the whole decision and is pure: it reads the
/// luminance of a reduced render made with the Light values it sets (and only
/// those) at their defaults, so pressing Auto again measures the same picture
/// and gives the same values (R9). Nothing here is a new operation: the result
/// is written into `Exposure` and `Tone`, which render as they always did.
///
/// How the numbers are chosen, and why each one is where it is:
///
/// - **Which pixels count.** Pixels at or above `clipLine` (0.98, the line the
///   old Auto used) are already clipped and say nothing about how far the rest
///   may rise (R2); pixels below `blackFloor` (five stops under mid grey) are
///   near-black and do not say how bright the scene is (R3). Every statistic
///   below is taken over the pixels between the two. With fewer than half a
///   percent of the picture between them (the share the old Auto's highlight
///   check already disregarded) there is no measurement and nothing is set.
/// - **Exposure.** The median of those pixels says how bright the scene is. It
///   is brought `keyFraction` of the way to mid grey, in stops, not all of it
///   (R4): a map x -> x^(1/2) in log space keeps the order of every scene, so a
///   dark scene stays darker than an average one after Auto, and an average
///   scene (already at mid grey) is left where it is (R11). The result is
///   capped so the 99.5th percentile of those pixels does not pass `clipLine`
///   (R1), the percentile the old Auto used; unlike the old Auto there is no
///   one-stop allowance. Where the key asks for more than that cap, the
///   Highlights and Whites sliders hold the top (below).
/// - **Highlights and Whites** share the load: both are set to the same
///   fraction `t` of their range (negative: recover). `t` is the smallest
///   value for which the 99.5th percentile, taken through the renderer's own
///   curves (`LocalToneCurve.stops`, `ToneTable.tone`), ends at or below
///   `clipLine`. Exposure may rise past the cap only as far as `t = 1` can
///   hold the top. They are never positive: Auto does not push highlights up.
/// - **Shadows** lift the 10th percentile to `shadowLine` (two stops under
///   mid grey) and make
///   up any part of the key's Exposure that the highlights did not allow.
///   Solved with `LocalToneCurve.stops`, which is linear in the slider.
/// - **Blacks** are only lowered, and only for a flat picture: when the 1st
///   percentile of the unclipped pixels, near-black ones included, lies above
///   `shadowLine`, Blacks go from 0 at the line to -100 at mid grey, in
///   proportion to the stops between. A picture with real blacks is left
///   alone, Blacks never lift (Shadows open a dark scene), and above mid
///   grey (a high-key picture) the slider, which acts on the lower tones
///   only, has no reach to speak of, so it stays at 0.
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

    /// Luminance (linear, working space) from which a pixel counts as clipped.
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
    static let exposureStep = 0.05
    static let exposureLimit = 4.0

    // MARK: Measurement

    public static func measure(luminances: [Double]) -> AutoTone {
        let valid = luminances.filter { $0.isFinite && $0 >= 0 }.sorted()
        let unclipped = valid.prefix { $0 < clipLine }
        let included = unclipped.filter { $0 >= blackFloor }
        guard !included.isEmpty, Double(included.count) >= minimumShare * Double(valid.count) else { return .neutral }

        let median = percentile(included, 0.5)
        let key = keyFraction * log2(midGrey / median)
        let top = percentile(included, highlightPercentile)
        let headroom = log2(clipLine / top)

        // Exposure: the key, held where the sliders can still keep the top.
        var exposure: Double
        if key <= headroom {
            exposure = min(rounded(key), roundedDown(headroom))
        } else {
            let holdable = largest(in: headroom...key) { ev in
                rendered(top, AutoTone(exposure: ev, highlights: -100, whites: -100)) <= clipLine
            }
            exposure = roundedDown(holdable)
        }
        exposure = min(max(exposure, -exposureLimit), exposureLimit)
        var tone = AutoTone(exposure: exposure)

        // Shadows: lift the lower tones to the shadow line, and cover what Exposure could not.
        let gain = exp2(exposure)
        let shortfall = max(key - exposure, 0)
        let low = percentile(included, shadowPercentile) * gain
        let needed = max(shortfall, log2(shadowLine / low))
        if needed > exposureStep {
            let perSlider = LocalToneCurve(shadows: 1, recovery: 0).stops(luminance: low)
            let amount = perSlider > 1e-9 ? min(needed / perSlider, 1) : 1
            tone.shadows = (amount * 100).rounded()
        }

        // Blacks: only a flat picture, in proportion to how far its darkest tones lie above the
        // shadow line; none for a high-key one (above mid grey the slider has no reach).
        let darkest = percentile(Array(unclipped), blackPercentile) * gain
        if darkest > shadowLine, darkest <= midGrey {
            let flatness = log2(darkest / shadowLine) / log2(midGrey / shadowLine)
            tone.blacks = -(flatness * 100).rounded()
        }

        // Highlights and Whites: the smallest shared fraction that keeps the top.
        func topEnd(_ fraction: Double) -> Double {
            var candidate = tone
            candidate.highlights = -fraction * 100
            candidate.whites = -fraction * 100
            return rendered(top, candidate)
        }
        if topEnd(0) > clipLine {
            let fraction = topEnd(1) > clipLine ? 1 : smallest(in: 0...1) { topEnd($0) <= clipLine }
            // Rounded up, so the top never ends above the line for the slider's step.
            let amount = (fraction * 100 - 1e-9).rounded(.up)
            tone.highlights = -amount
            tone.whites = -amount
        }
        return tone
    }

    // MARK: The renderer's curves

    /// The luminance a pixel of `luminance` ends at after `tone`, for a
    /// neutral pixel: Exposure in linear light, the local gain (Shadows and
    /// negative Highlights) taken from the pixel's own luminance in place of
    /// the smoothed estimate, then the tone table in the sRGB encoding, as
    /// `AdjustmentRenderer.globalSteps` orders them.
    static func rendered(_ luminance: Double, _ tone: AutoTone) -> Double {
        let exposed = luminance * exp2(tone.exposure)
        let local = LocalToneCurve(shadows: tone.shadows / 100, recovery: max(-tone.highlights, 0) / 100)
        let lifted = exposed * local.gain(luminance: exposed)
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
