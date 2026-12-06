Issue: #346 · Complexity: Hard

# RAW: a small negative Exposure brightens highlights: status

Owner: swift-macos-engineer. Branch `bug/raw-negative-exposure-brightens-highlights`
(off `develop` at 54e3721). Bug fix: no PRD or design; this file's **Bug**
section is the spec.

**State: Done** (2026-12-06, second pass). The code review's findings C1,
C2 and C3 are answered: C1 and C2 are the ruled exception DQ-5
(chromatic-aberration design §19), pinned by a test and documented; Color
Alignment's measurement and Auto White Balance no longer see the decoder's
exposure, as DQ-5 asks; C3's comment is fixed (see **Review findings**).
`swift build`, the full `swift test` and the Xcode 26.3 build pass (see
**Build and test**). Next: code-reviewer's second pass (on opus), then
qa-tester. No UI changed, so no design review unless the main session wants
one.

First pass (same day): the owner ruled DQ1 (E1 and H1, below). On a raw the
system decoder reads, Exposure below 0 is applied by the decoder, before its
tone curve, and no longer turns on extended range. Highlights below 0 still
does, as ruled; its jump is #354.

Earlier (Blocked, same day): the defect was reproduced and its root cause
found, and the decision went back as DQ1. Every fix that keeps highlight
recovery and makes the sliders monotone changes how existing raw edits look,
well beyond the switch-on point.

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

**Tests that fail without the fix.** `RAWDecodeTests.negativeLightDoesNotBrighten`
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
are in the test as guards. With the fix the Exposure cases are plain
expectations and pass. Highlights −1 still fails, as ruled (H1), and stays
inside `withKnownIssue` naming #354 (`failsUntilFixed: true`), which fails the
run if it stops failing. The failure is deterministic, not probabilistic: one
decode of a fixed file, no shared state or timing.

`RAWDecodeTests.exposureBelowZeroIsMonotone` (added with the fix) steps the
same ramp from 0 to −2 EV by 0.05 and expects no pixel brighter than the
step before, and each step darker on average. With the old rule put back
(extended range for Exposure below 0, no decoder exposure), it fails, as does
the Exposure −0.05 case: both run on 2026-12-06.

## Design question

**Ruling (owner, 2026-12-06): E1 and H1.** Negative Exposure is applied
inside the decoder (`CIRAWFilter.exposure`), on the standard decode, for
values below 0 only and unscaled. Positive Exposure, and files the system
decoder does not read (raws LibRaw decodes, JPEG, HEIC…), keep the linear
gain. Highlights keeps extended range as today; its jump is filed as #354
(Bug, Complexity Hard).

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

## What was built (E1, H1)

- **`RAWDecodeSettings.exposure`** (`Sources/PhotoCore/Edits/EditStackRenderer.swift`):
  the decoder's `exposure` in EV, applied by `apply(to:)`. `whiteBalanceOnly`
  leaves it out, so a raw LibRaw decodes never gets it.
- **`RenderContext.decoderExposure`**: what the decode applied (read back
  from the filter), 0 for every other decode. `PreviewGenerator.decodeRAW`
  sets it.
- **`Adjustments.rawDecodeSettings`** (`AdjustmentRenderer.swift`): extended
  range only for Highlights below 0; `exposure` for Exposure below 0
  (`Adjustments.decoderExposure`).
- **`AdjustmentRenderer.globalSteps`**: the linear gain is the stack's Exposure
  minus `context.decoderExposure`, skipped under `exposureTolerance` (the
  `Float` rounding of the value). So it is never applied twice, and a stack
  rendered over a decode made without it still gets all of it.
- **Swatches** (`AdjustmentEditor.renderContextKind`): a system raw's context
  carries the stack's decoder exposure, so the swatch never applies it a
  second time. The swatch shows the color the slot matches, as a pixel of the
  decode; it does not follow Exposure below 0 on such a raw (DQ-5, below).
- **Measurements** (second pass, DQ-5 point 4): Color Alignment's automatic
  measurement (`ColorAlignmentMeasurement.decodeSettings`) and Auto White
  Balance on a system raw (`AutoAdjuster.whiteBalanceDecodeSettings`) decode
  without the decoder's exposure. Each was a one-line change; the settings
  moved into a small static function so a test can read them.
- **Auto Tone** (`AutoAdjust.swift`): the model measures again over the
  proposed values' decode with Exposure at 0. That decode differs from the
  baseline's only when Highlights is below 0, so the decoder's exposure never
  darkens the picture the model measures, and the measurement still takes at
  most two decodes. The check renders each candidate over its own decode, the
  decoder's exposure included, so its counts are the loupe's. Docs of
  `SharedDecode`, `AutoAdjuster.tone` and `AutoTone` updated.
- **Live render session**: no change to how it decodes. A new decode setting
  gives a new base (`base(for:)`, keyed by the settings, three kept), as a
  white balance drag does. So every distinct Exposure value below 0 decodes
  again, a half-size draft decode while dragging. The editor's latest-wins
  loop (`requestRender`) drops superseded frames. The 100 % region renderer
  decodes the full master only after a pause or once a moving value's
  settings stop changing (`shouldDecode(whileMoving:)`), as for white
  balance. Added: `render` checks its cancellation before the decode, so a
  refinement cancelled before it starts makes no decode (before, it decoded
  and then threw). A decode under way is not interrupted, as before.
- **Pipeline version 14** (`PreviewCacheKey`), with its history line.
- **USER_GUIDE.md**: the Lens Vignetting order sentence now says that on a
  raw macOS decodes, Exposure below 0 comes before it (in the decode). The
  Color Fringes paragraph's parenthetical is the designer's sentence from
  DQ-5 Revision 1 (Exposure below 0 joins White Balance; show the Fringe Map
  after a large change to Exposure below 0, lowering it or raising it back
  up from below 0).

What a person sees: on a raw the system decoder reads, lowering Exposure
darkens the picture from the first step and brings highlight detail back
gradually. Midtones darken by about 1.4 stops per −1 EV (the decoder's
curve), against 1 stop before and above 0; highlights darken less than
midtones. Existing raw edits with Exposure below 0 render differently
(previews are made again, pipeline 14). Raws LibRaw decodes, JPEGs and
HEICs are unchanged.

## Tests

| Check | Test | Result |
| --- | --- | --- |
| Exposure −0.05 and −0.5 never brighten a raw (Bug) | `RAWDecodeTests.negativeLightDoesNotBrighten` (exposure cases, plain) | Pass; −0.05 failed before (1.206) |
| Exposure 0 → −2 EV is monotone and darkens at each 0.05 step | `RAWDecodeTests.exposureBelowZeroIsMonotone` | Pass |
| The decoder applies it once, the context says so | `RAWDecodeTests.exposureBelowZeroIsTheDecoders` (render = decode with `exposure: -1`, bit for bit; decode without is brighter) | Pass |
| Highlights −1 still brightens (H1) | `negativeLightDoesNotBrighten` highlights −1, `withKnownIssue` #354 | Known issue (1.236) |
| Highlights −50 not brighter on the ramp | same test, plain | Pass |
| Decode settings: Exposure < 0 → `exposure`, no extended range; ≥ 0 → none; group off → none; LibRaw's settings drop it | `AdjustmentsModelTests.negativeExposureIsTheDecoders` | Pass |
| The renderer applies the rest of the Exposure only | `AdjustmentsModelTests.rendererAppliesTheRestOfExposure` | Pass |
| Extended range (now asked for by Highlights) keeps values above white | `RAWDecodeTests.extendedRangeKeepsAboveWhite` (was Exposure −1, now Highlights −1) | Pass |
| Live session: each negative value decodes again, positive ones share one decode; a frame cancelled before it starts makes no decode; −0.6 EV is nowhere brighter than 0 (8-bit, one step of slack) | `LiveSessionTests.negativeExposureDecodes` | Pass |
| Auto Tone measures without the decoder's exposure, checks with it | `AutoToneRawDecodeTests.brightRawMeasuresWithoutDecoderExposure` (fails with the Exposure-at-0 line removed: mutation run) | Pass |
| Auto Tone's shared decodes are the loupe's | `AutoToneRawDecodeTests.sharedDecodesAreTheLoupesDecodes` (3 decodes of the raw now: baseline, extended range, decoder exposure) | Pass |
| DQ-5: a slot's swatch on a system raw at Exposure −1 equals the swatch at 0; where Exposure is a gain (LibRaw raw) it still halves | `AdjustmentsModelTests.swatchIgnoresTheDecodersExposure` | Pass |
| DQ-5: Color Alignment's and Auto White Balance's decode settings at Exposure −2 equal those at 0 (Highlights 0 and −50; extended range still from Highlights) | `AdjustmentsModelTests.measurementsDecodeWithoutTheDecodersExposure` | Pass; fails with either `exposure = nil` removed (mutation run, 2026-12-06) |
| DQ-5: Auto White Balance on the synthetic raw solves the same temperature and tint at Exposure −2 as at 0 | `AutoAdjustTests.autoWhiteBalanceIgnoresTheDecodersExposure` | Pass; fails with the line removed (mutation run) |

The three DQ-5 tests are deterministic by construction, not by run count:
the settings test is pure value comparison; in the swatch and Auto White
Balance tests the two sides being compared are made with identical decode
settings and an identical Core Image graph (the gain below the tolerance is
skipped, not applied as 0), on a fixed synthetic file, with no shared state
or timing. Each was run once passing; the two measurement tests also failed
once with the fix removed.

Tests changed for the new rule: `RAWDecodeTests.extendedRangeKeepsAboveWhite`
(Highlights asks for extended range), `AutoToneTests` (pipeline version 14),
`AutoToneRawDecodeTests.sharedDecodesAreTheLoupesDecodes` (decode count),
and a comment in `LibRawDecoderTests`. `AdjustmentsTests` (~135) and
`LiveSessionTests.aboveWhite` (~243) assert extended range for negative
Highlights, which still holds: unchanged, plus a check that Highlights adds no
decoder exposure.

`LiveSessionTests.negativeExposureDecodes` allows one 8-bit step: next to
black the decoder's output moved up by one step in 4 of 307,200 values (each
at most 2 of 255). The ramp tests, in linear values above 5 %, need no slack.

## Goldens

A separate commit: "Goldens: Exposure below 0 is the RAW decoder's (#346)".

- `raw-extendedRange-exposureMinus1` is now `raw-exposureMinus1`: the same
  stack (Exposure −1), renamed because it no longer uses extended range.
  What differs: before, it was the extended decode halved. Now it is the
  decoder's exposure −1 on the standard decode, darker in the midtones (×0.42
  of the photo at 0, against ×0.50) and brighter at the top (largest value
  0.80, against 0.62), where the standard shoulder holds the highlights.
- `raw-extendedRange-highlightsMinus50` is new, so extended range keeps a
  golden.
- The RAW goldens were fingerprinted on macOS 27.2 (26B123) and are skipped
  on this Mac (27.2.1, 26B131, decoder 8.dng). `UPDATE_GOLDENS=1` compared
  them here: the other five PNGs were within tolerance and were not rewritten.
  Their fingerprints were rewritten to this build, since the set must share
  one (`rawFingerprintsAgree`). No module (non-RAW) golden changed.
- `EditStackCorpusTests` still builds the old name's stack
  (`raw-extendedRange-exposureMinus1`), as it does for the retired Look
  goldens, since the corpus is matched by name and never rewritten.

## Build and test

| When | `swift build` | `swift test` |
| --- | --- | --- |
| Baseline (2026-12-06, 54e3721 plus the reproducing test) | Pass, no new warnings | 1932 tests in 250 suites pass, with 2 known issues (the two #346 cases) |
| First pass (2026-12-06, the fix and goldens) | Pass; `swift build --build-tests` has only the two older warnings (`SmartAlbumTests`, `VirtualCopiesTests`) | 1938 tests in 250 suites pass, with 1 known issue (Highlights −1, #354) |
| First pass, CI toolchain | `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3` passes (2026-12-06; `/Applications/Xcode_26.3.app` is present) | |
| Latest (2026-12-06, review fixes and DQ-5) | `swift build --build-tests` passes, no new warnings | 1941 tests in 250 suites pass, with 1 known issue (Highlights −1, #354) |
| CI toolchain (latest) | `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3` passes (2026-12-06) | |
| Help Books (DQ-5 Revision 1 guide text, 2026-12-06) | The `help-book` tool builds both books from the edited guide (library: 53 topics, importer: 3), into a scratch folder; the Color Fringes page has the revised sentence | `swift test --filter "HelpBookTests\|InAppHelpTests\|RemoteBoundaryTests\|DetectionMaskSourceTests\|LocalizationTests\|BrandingTests"` (the suites that read the guide, plus strings and branding): 68 tests in 6 suites pass |

`Scripts/build-app.sh` was not run (no bundling change); no debug-script check
was made (nothing on screen changed but the picture).

## Manual checks for QA and the owner

- On a Sony, Panasonic or Fujifilm raw with bright areas (the system decoder
  reads it), drag Exposure from 0 down to −2: the picture darkens from the
  first step, nothing jumps brighter, and sky or highlight detail comes back
  as it darkens. Drag above 0: unchanged from before.
- The drag below 0 re-decodes each frame (as white balance does): check it
  still follows the hand acceptably, also at 100 %.
- Highlights −1 still jumps brighter on those raws (#354, as ruled).
- A raw LibRaw decodes and a JPEG: Exposure below 0 behaves as before.
- DQ-5 (the ruled exception, not a bug): on a system raw, pick a fringe at
  Exposure 0, lower Exposure to −2, and note whether the fringe comes back
  (and on which kind of edge; the designer asks for this to revisit after
  M1). Show the Fringe Map. Read the slot's swatch: it stays as picked and
  does not darken with the slider. Second leg (DQ-5 Revision 1): pick a
  fringe at Exposure −1, raise Exposure to 0, and note whether the fringe
  comes back; show the Fringe Map again.

## Review findings

From `code-review.md` (first pass, 54e3721..c84ba7f) and the designer's
ruling DQ-5 (`docs/features/chromatic-aberration/design.md` §19, with §14
points 2 and 3 edited).

| # | Finding | Answer |
| --- | --- | --- |
| C1 | Exposure below 0 on a system raw now comes before the Color Fringes step, the fringe map and picking, so lowering it a lot can bring a picked fringe back | **Ruled exception (DQ-5, option a)**, as White Balance is (DQ-1). No change to the render or the picker. The user guide's Color Fringes paragraph says so and tells the person to show the Fringe Map and pick again. QA: do not file this as a bug; the manual check above is the designer's revisit data. |
| C2 | The swatch does not follow Exposure below 0 on a system raw | **Correct as built (DQ-5).** The swatch shows the color the slot matches, as a pixel of the decode; a swatch that followed the slider would show a color the slot no longer matches. Pinned by `swatchIgnoresTheDecodersExposure` (commented "DQ-5"). Doc comments of `AdjustmentEditor.refreshFringeSwatches`, `renderContextKind`, `LensRenderer.swatch` and `FringePicker.swatch` now say this instead of "the swatches follow the values". The decoder exposure is not stored with a pick. |
| C3 | Stale comment on `LiveRegionRenderer.shouldDecode(whileMoving:)` | Fixed: Exposure below 0 on a system raw is listed with White Balance and Noise Reduction as changing the decode every frame. |
| Same root | Color Alignment's measurement and Auto White Balance measure a decode darkened by Exposure below 0 | **Fixed, per DQ-5 point 4:** both decode with `exposure = nil`. Tested at the settings level and, for Auto White Balance, on the synthetic raw. |

No rendering changed in this pass: no pipeline bump and no golden update.

## Open

- #354 (Highlights jump), filed; not this branch.
- Auto Tone's model predicts Exposure as a gain. On a system raw, Auto's
  negative Exposure is the decoder's, which darkens midtones about 1.4 times
  as much in stops, so such a photo comes out a little darker than the model
  aimed for. The check still holds R1 (darker never clips more). Proposed
  follow-up below, in the report.

## README

Nothing.
