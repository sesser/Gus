Issue: #346 · Complexity: Hard

# RAW: a small negative Exposure brightens highlights: status

Owner: swift-macos-engineer. Branch `bug/raw-negative-exposure-brightens-highlights`
(off `develop` at 54e3721). Bug fix: no PRD or design; this file's **Bug**
section is the spec.

**State: Blocked** (2026-12-06) on a look decision (see **Design question**
below). The defect is reproduced and its root cause found, and a regression
test is in place (as a known issue until the fix). No source changed:
every fix that keeps highlight recovery and makes the sliders monotone changes
how existing negative-Exposure and negative-Highlights raw edits look, well
beyond the switch-on point, and there are several reasonable answers with
different costs. The brief said to stop and ask in that case.

## Bug

**Steps to reproduce.** Open a camera raw the system decoder reads (a Sony
ARW, a Panasonic RW2 or a Fujifilm RAF here) with bright areas. Note the
highlights at Exposure 0. Set Exposure to −0.05. The same happens with
Highlights −1.

**Expected.** The picture gets very slightly darker. Lowering Exposure or
Highlights never makes any part of the photo brighter than it was at 0.

**Actual.** Bright areas jump brighter. On the owner's raws, at Exposure
−0.05, 22 % of the RAF's pixels get brighter by more than one 8-bit step, and
the brightest display values rise up to 1.26 times (RAF), 1.37 (RW2) and 1.62
(ARW). In linear values before the output clips, up to 2.86 times. Highlights
−1: 26 % of the RAF's pixels brighter, up to 1.30 to 1.68 times on display.

**Root cause.** `Adjustments.rawDecodeSettings`
(`Sources/PhotoCore/Edits/AdjustmentRenderer.swift`, around line 1028) sets
`extendedDynamicRange = 1` whenever `tone.highlights < 0 || exposure.ev < 0`,
so the decode switches from the standard rendition to the extended one at the
first step below 0. The extended rendition is not "the same picture plus the
values above white". It is a different tone curve: the decoder's standard
decode compresses its whole upper range into a shoulder that ends at white,
and the extended decode replaces that shoulder with one reaching about 3 times
white. Measured on the owner's raws (decoder versions 7 and 8), binned by the
standard decode's luminance:

| Standard decode | Extended decode, amount 1 (RAF) | (RW2) |
| --- | --- | --- |
| below 0.6 | within 2 % | within 4 % |
| 0.80 to 0.85 | 1.02 to 1.23 times | 1.02 to 1.43 times |
| 0.90 to 0.95 | 1.06 to 1.98 times | 1.06 to 1.61 times |
| 0.95 to 1.00 | 1.12 to 2.96 times | 1.12 to 2.62 times |

Exposure is a linear gain after the decode (`CIExposureAdjust`) and the
Highlights recovery (`LocalToneCurve`) is about 0 at −1, so neither cancels
this. The jump is not limited to small values: the renders are brighter than
the photo at 0 until the gain brings the extended shoulder under the standard
one, about −log2(2.96) ≈ −1.6 EV on these files. Exposure −1 is still up to
1.11 times brighter on display than Exposure 0 (RAF), and Highlights −50 up to
1.24 (RAF) to 1.53 (ARW).

Which raws: it needs a decoder that supports extended range for the file. The
Sony A7 III ARW, the Panasonic ZS100 RW2 and the Fujifilm X-E3 RAF show it in
full. The Canon 5D Mark II CR2 shows at most 1.7 % at amount 1 (below one
8-bit step at −0.05); the Olympus E-M5 III ORF shows nothing. LibRaw raws,
JPEGs and HEICs are unaffected (LibRaw applies only the white balance from the
settings).

**Highlights.** The same discontinuity applies to Highlights below 0 (same
condition, same decode). Its fix differs from Exposure's (see the options), so
it is reported here and not fixed silently.

**Test that fails without the fix.** `RAWDecodeTests.negativeLightDoesNotBrighten`
(`Tests/PhotoCoreTests/RAWDecodeTests.swift`), on a synthetic DNG: a grey ramp
of raw values from 0 to white, 1536 × 1152, read by the system decoder (a
512 × 64 ramp decoded the same with and without extended range, so the test
uses the size the code review of #344 used). It renders the ramp at 0 and with
each value, and expects no channel of any pixel above 5 % to be brighter than
at 0, within two half-float roundings (2⁻¹⁰ relative). Without the
known-issue wrapper, on develop's code (54e3721):

```
✘ … control → "exposure", value → -0.05 … Expectation failed: largest <= 1 + 0x1p-10
↳ exposure -0.05: largest ratio to the photo at 0 is 1.2064055
✘ … control → "highlights", value → -1.0 … Expectation failed: largest <= 1 + 0x1p-10
↳ highlights -1.0: largest ratio to the photo at 0 is 1.236153
✘ Test "A small negative Exposure or Highlights does not brighten a raw (#346)" with 4 test cases failed … with 2 issues.
```

Exposure −0.5 and Highlights −50 pass on the ramp (its extended shoulder is
only 1.24 times the standard one) but fail on the camera raws (above). They
are in the test as guards that pass now and must keep passing. The two
failing cases are committed inside `withKnownIssue` (`failsUntilFixed: true`)
so the suite stays green; the fix turns them into plain expectations, and
`withKnownIssue` fails the run if they stop failing before that. The failure
is deterministic, not probabilistic: one decode of a fixed file, no shared
state or timing.

## Design question

**DQ1: what should negative Exposure and negative Highlights do on a raw?**
For the designer and the owner. Each option below was measured on the owner's
RAF, RW2 and ARW (768-pixel decodes, read-only from the library's folders; no
library opened). "Detail" is the standard deviation, in the sRGB encoding, of
the pixels the standard decode puts at 0.95 or above: a flat, blown area is
near 0.005.

**Exposure.**

- **E1. Exposure inside the decoder, before its tone curve** (`CIRAWFilter.exposure`),
  on the standard decode, for values below 0. Measured: 40 steps from 0 to
  −2 EV, no pixel ever brighter than the step before (all three files); −0.05
  brightens nothing. It recovers highlight detail at least as well as the
  extended range does today: linear detail in the top region 0.10 to 0.15 at
  −2 EV against 0.07 to 0.12 (in linear values, not the sRGB encoding), and
  almost no clipped pixels by −2 EV in either (82 of the RAF's 134,918 top
  pixels with E1, none today).
  This is how Exposure behaves in most raw converters. Costs: (a) midtones
  darken by about 1.4 stops per −1 EV (×0.38, the contrast of the decoder's
  curve), not 1 stop, so the slider is stronger below 0 than above, unless
  the value is scaled or positive values move into the decoder too (which
  changes every positive-Exposure raw edit: highlights would roll off instead
  of clipping); (b) every Exposure drag frame re-decodes the raw, as a white
  balance drag does today (about 0.1 s per 768-pixel decode here), instead of
  only re-rendering; (c) LibRaw raws and other files keep the linear gain, so
  Exposure behaves differently by decoder.
- **E2. Exposure no longer switches extended range on** (one line). Linear
  gain on the standard decode: continuous and monotone by construction, cheap.
  Loses recovery from Exposure alone: the decoder's shoulder holds little
  detail, so bright areas go flat grey (top-region detail 0.003 to 0.005 at
  −1 and −2 EV, against 0.052 to 0.088 today). A person recovers with
  Highlights instead, which keeps extended range.
- **E3. Fade the extended amount in with the slider** (amount = min(1, −EV/E₀)).
  Continuous at 0 but not monotone: the decoder's brightening grows faster
  than the gain darkens. Stepping by 0.05 EV, with E₀ = 1 EV some steps were up
  to 3 % brighter than the step before (RAF, RW2, ARW); with E₀ = 0.5 EV, 10 %. It would need E₀ of about 2 EV or
  more, and the margin depends on the decoder. Not recommended.
- **E4. Blend the standard and extended decodes.** The fastest blend that
  stays monotone reaches the extended rendition only at −log2(ratio at white)
  ≈ −1.6 EV, with the brightest areas not darkening at all until then; two
  decodes per render. Not recommended.

**Highlights.** Recovery needs data above the standard decode's white, and any
rendition that has it is brighter than the standard one as Highlights leaves
0. So:

- **H1. Keep extended range for Highlights** and file the Highlights jump as a
  follow-up (it stays: Highlights −1 is up to 1.68 times brighter on display).
- **H2. Drop extended range for Highlights too.** Monotone and cheap; recovery
  only compresses the shoulder: top-region detail at −100 is 0.007 to 0.050
  against 0.028 to 0.083 today, and the RAF's sky stays nearly flat.
- **H3. Rebuild Highlights on the decoder's exposure:** decode darker
  (E1's mechanism) and lift the tones under the knee back with a local gain,
  so only the highlights come down. Continuous at 0 by construction;
  monotonicity has to be shown for the gain. New work with its own design and
  re-decodes per drag frame; not a bug fix.

**Recommendation.** E1 for Exposure, for negative values only, unscaled (the
decoder's own curve decides the midtone strength; scaling it would be a
constant tuned by trial), and H1 now with H3 as a follow-up enhancement. E1
is the only measured option that is monotone and keeps recovery. If the
re-decode on every Exposure drag frame or the stronger midtones are not
acceptable, E2 with H1 is the cheap fix that removes the Exposure jump and
leaves recovery to Highlights.

Whatever is chosen: it changes how existing raw stacks with Exposure below 0
(and, for H2 or H3, Highlights below 0) render, so it bumps
`PreviewCacheKey.currentPipelineVersion` (13 today) and updates the RAW
goldens that have a negative value, in a separate commit. Auto Tone (#344)
writes negative Highlights on almost every photo and measures on the decode
the stack gets, so its results on such raws change with H2 or H3, and its
AC14 tests must be run again. `RAWDecodeTests.extendedRangeKeepsAboveWhite`,
`AdjustmentsTests` (around line 135) and `LiveSessionTests` (around line 243)
assert today's rule and change with E1 or E2.

## Build and test

| When | `swift build` | `swift test` |
| --- | --- | --- |
| Baseline and latest (2026-12-06, 54e3721 plus the new test) | Pass, no new warnings | 1932 tests in 250 suites pass, with 2 known issues (the two #346 cases) |
| CI toolchain | `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3` passes (2026-12-06; `/Applications/Xcode_26.3.app` is present) | |

No source changed, so no pipeline version bump and no golden touched
(`UPDATE_GOLDENS` not run).

## Open

- DQ1 above. Resume from this file once it is ruled.

## README

Nothing.
