# RAW: a small negative Exposure brightens highlights: code review

Owner: code-reviewer. Date: 2026-12-06. Step 4 of `docs/WORKFLOW.md`.
Reviewed: `bug/raw-negative-exposure-brightens-highlights`, 54e3721..c84ba7f
(170748c repro test, a3175a2 fix, c84ba7f goldens; base is `origin/develop`).
Build and tests: `swift build` clean; full `swift test` 1938 tests in 250
suites passed with 1 known issue (Highlights −1, #354), macOS 27.2.1 (26B131),
the seven RAW goldens compared (not skipped). `RAWEdgeSmearTests` and
`RAWDecodeGraphTests` with `RAW_EDGE_SAMPLES` on the owner's Kayaking RW2 pair:
15 tests passed. The new tests (`RAWDecodeTests`, `AutoToneRawDecodeTests`,
`AdjustmentsModelTests`, `LiveSessionTests/negativeExposureDecodes`, 26 tests):
30 of 30 runs passed, each with only the expected known issue.

## Verdict

Not ready for QA yet. The core of the fix is right: Exposure is applied exactly
once on every path I traced (loupe, 100 % region, previews, export, Auto Tone,
swatches), LibRaw raws and non-raws are untouched, the pipeline is bumped and
the golden commit is clean. But moving Exposure below 0 into the decode puts it
ahead of the Color Fringes step, which the chromatic-aberration design ruled
must not see tone adjustments (§14 point 2, §19 DQ-1). On a system raw a pick
can now stop removing its fringe when Exposure is lowered (C1), and the slot
swatch no longer follows Exposure (C2). Both need a design ruling before QA;
the ruling may be "accepted exception", in which case only docs change.

## Findings

| # | Severity | Where | Finding | Failure | Rule |
|---|---|---|---|---|---|
| C1 | Blocker (until the designer rules) | `Sources/PhotoCore/Edits/AdjustmentRenderer.swift:1049` with `LensRenderer.swift:25-34, 153-157`, `LensKernels.swift:137-139, 156-160` | The fringe step, the fringe map and picking work on the decoded image (`lens` and `fringeInput` run before `globalSteps`). With E1 that decode now carries Exposure below 0, so the fringe step's edge rule sees it. The edge weight is `smoothstep(0.2, 0.4, range of sRGB-encoded luma)` over the window: an absolute contrast, so a darker decode gives less weight. Before the fix, the fringe step saw the extended decode for any Exposure below 0, whose midtones are within 2–4 % of the standard ones (status.md, Bug table), independent of how far below 0. | A system raw (RW2, ARW, RAF) with a fringe along an edge between linear luma 0.1 and 0.4. Encoded 0.349 and 0.665, range 0.316, weight 0.62: the slot grays it. Set Exposure −2: the decoder's exposure darkens those midtones about ×0.2 (measured on P1040027.RW2: mean linear 0.203 at 0, 0.041 at −2), so 0.02 and 0.08, encoded 0.153 and 0.313, range 0.16, weight 0. The picked fringe comes back in full, silently, while the Exposure slider moves. Fringe map and new picks change with it. | `docs/features/chromatic-aberration/design.md` §14 point 2 ("A pick keeps finding the same fringe when other adjustments change later … If the engineer's choice can't hold this, it is a Design question back to me, not a quiet trade-off") and §19 DQ-1 (only a raw's White Balance and Profile are the accepted exception; "tone … is held"). See Design question DQ-A. |
| C2 | Should fix (same ruling) | `Sources/PhotoApp/Model/AdjustmentEditor.swift:60-63`, `LensRenderer.swift:164-184` | The swatch context now carries the stack's current decoder exposure, so `swatch` applies no Exposure below 0. That is right only when the slot was picked at the Exposure the photo has now: the slot stores the OkLab color read from the decode at pick time (`FringePicker.samplePixels`), and nothing records which Exposure that decode had. | Pick a fringe at Exposure 0 on a system raw, then set Exposure −1: the photo's fringe darkens (decoder, ~×0.4 to ×0.5) but the swatch keeps its brightness (gain −1 − (−1) = 0). Pick at −1 then return to 0: the swatch stays as dark as at −1 while the fringe brightens. Before the fix the swatch was the stored color times 2^EV, which followed the slider. The status's claim ("the colors come from a decode with it, so the swatch does not apply it again") holds only while Exposure is unchanged since the pick. | Design §14 point 3 ("The swatch looks like the fringe on screen … as a pixel of that color would look in the photo now"); `refreshFringeSwatches` doc ("The swatches follow the values"). |
| C3 | Nit | `Sources/PhotoCore/Edits/LiveRegionRenderer.swift:121-127` | The doc of `shouldDecode(whileMoving:)` still lists "Exposure crossing 0" among the controls that change the decode settings once. Exposure below 0 now changes them on every frame, like White Balance, so it never settles while it moves and the 100 % region waits for the pause. The behavior is the one status.md describes; the comment is stale. | A reader concludes an Exposure drag below 0 at 100 % refines during the drag; it does not. | Docs in step with code. |

## Questions

- **DQ-A (for apple-ui-designer, then the owner if it changes E1):** Exposure
  below 0 on a raw macOS decodes now comes before the Color Fringes step, the
  fringe map, picking and the slot swatch (C1, C2). Is it an accepted
  exception to §14 point 2 and 3, as White Balance and Profile are (§19
  DQ-1), recorded in the design and the user guide? Or must the fringe step
  hold it? Options the engineer could cost: (a) accept and document; (b) the
  fringe step, fringe map and picks read a copy brought back up by
  2^−decoderExposure for the edge rule and the chroma gate (an approximation:
  the decoder's curve is not a gain); (c) store the decoder exposure with the
  pick and use it in the swatch (fixes C2 only); (d) the fringe input comes
  from a decode without the decoder's exposure (a second decode per frame,
  which E1 already made costlier). Not my call which.
- **Same root, not measured (for the designer, with DQ-A):** Color
  Alignment's automatic measurement (`ColorAlignmentMeasurement.measure`
  counts edges on encoded values) and Auto White Balance on a system raw
  (`AutoAdjuster.whiteBalance` applies `decodeSettings`, then ignores
  "very dark pixels") now measure a decode darkened by Exposure below 0. I did
  not show a wrong result for either; with Exposure at −2 or lower they may
  find fewer edges or more dark pixels than at 0.
- **Auto Tone on a system raw (for the product manager, follow-up):** the model
  predicts Exposure as a gain, but below 0 the decoder applies it, darkening
  midtones more (status.md, Open), so Auto's result on a bright raw comes out
  darker than the model aimed; R1 (no new clipping) still holds. Also, each
  candidate the check's back-off tries with a different negative Exposure is
  one more decode (up to 8 more per photo when the bisection runs, against at
  most 2 before); not measured on a camera raw. Whether either needs an issue
  is the product manager's call; the engineer proposed one.

## Checked and fine

- **Exposure applied once.** `globalSteps` applies `ev − context.decoderExposure`;
  `decoderExposure` is read back from the filter that decoded, only when the
  settings asked for it (`PreviewGenerator.decodeRAW`), and is 0 for LibRaw,
  ImageIO, HDR non-raw and video poster contexts. Every render path takes its
  context from the decode it renders over: `PreviewGenerator.image`/`rendering`,
  `hdrImage`, `gainMapHDRImage`, `SharedDecode.image`, `LiveRenderSession`
  (bases keyed by settings; drafts copy the context and change only the scale),
  `LiveRegionRenderer` (renders only when `base.settings` matches),
  `SharpeningMapRefiner`, `FringePicker.samplePixels`. A stack rendered over a
  decode made with other settings still gets the difference. Masks' local
  exposure uses a fresh context (`applyLocal`), so it is never offset. Group
  turned off: `decodeSettings` and the renderer both use `effective`.
- **Tolerance.** `exposureTolerance` 1e-6 covers the `Float` round trip
  (|ev| ≤ 5, error ≤ 3·10⁻⁷ EV); skipping gains below it is invisible.
- **Decoder range.** `CIRAWFilter.exposure` holds −5 (the slider's minimum)
  and applies it: on P1040027.RW2, mean linear 0.203, 0.098, 0.041, 0.016,
  0.0069, 0.0030 at 0, −1 … −5, monotone, nothing clamped (scratch probe).
- **LibRaw raws and non-raws.** `whiteBalanceOnly` drops `exposure`;
  `SystemRAWDecoder.settings`, `decodeKey` and `Decoder.decodesAlike(.libRaw)`
  ignore it, so a LibRaw raw never decodes again for Exposure and keeps the
  full gain. `AdjustmentEditor.renderContextKind` gives decoder exposure only
  when `isRaw` (system decoder).
- **Auto Tone.** The measuring decode is the neutralized stack's (Exposure 0);
  the re-measure decode is the proposed values with Exposure 0, so it differs
  from the baseline only for Highlights below 0; the check renders each
  candidate over its own decode. `brightRawMeasuresWithoutDecoderExposure`'s
  mutation run (status.md) shows it is not vacuous.
- **Concurrency and cancellation.** The new `cancellation?.check()` in
  `LiveRenderSession.render` runs on the session actor before `base(for:)`;
  no main-actor decode added; `RenderContext` stays a `Sendable` value type.
  The swatch task still runs detached at utility priority.
- **Pipeline version** 13 → 14 with its history line; `AutoToneTests` pins it.
  No edit-stack format change: no new operation, render hash and
  `AdjustmentParameters.swift` untouched, defaults still left out.
  `RAWDecodeSettings` is not persisted.
- **Goldens.** c84ba7f holds only golden PNGs, fingerprints and the two test
  lists that name them (no `Sources/`); its message gives the reason. No
  tolerance changed in `GoldenTests`. The five unchanged RAW PNGs are byte for
  byte develop's; they were made on 27.2 (26B123) and are compared, not
  re-stamped: on this Mac with the new fingerprints `rawDecodeMatchesGolden`
  is enabled and passed all 7 cases within `GoldenTests.tolerance`. No module
  golden changed. `EditStackCorpusTests` keeps the old name, as for the
  retired Look goldens.
- **RAWEdgeSmearTests.** CLAUDE.md asks for it on every new macOS; it was last
  recorded on 27.2 (26B123, `raw-edge-smear/qa.md`), and this branch moves the
  RAW goldens to 27.2.1 and adds a decoder setting. Run here on 27.2.1 with the
  RW2 pair: all passed. No need for QA to repeat it for this branch.
- **Tests against the Bug section.** `negativeLightDoesNotBrighten` (the Bug's
  failing test; Exposure cases plain, Highlights −1 `withKnownIssue` #354 with
  `failsUntilFixed`), `exposureBelowZeroIsMonotone`, `exposureBelowZeroIsTheDecoders`,
  `negativeExposureIsTheDecoders`, `rendererAppliesTheRestOfExposure`,
  `negativeExposureDecodes`. Swift Testing, no sleeps. Determinism:
  30 clean runs of the four suites in parallel (26 tests each), which rules
  out a flake rate of about 1 in 10 or worse at roughly 95 %, nothing finer.
  The status's structural argument (one decode of a fixed
  synthetic file, no shared state or timing) also holds; the exact-equality
  check in `exposureBelowZeroIsTheDecoders` is the one most exposed to
  run-to-run Core Image variation (#321), and it held.
- **Rules not touched:** no migration, no originals or sidecars written, no
  pair writes, no undo or `persist` change, no UI strings, no branding, no new
  dependency, no parser, subprocess, network or file writing outside the
  library. `USER_GUIDE.md`'s sentence matches the new order.

## Follow-up

Second pass, 2026-12-06: ebe1e3c (designer's ruling DQ-5) and 2f3a673 (the
engineer's fixes). See **Second pass** below for what was run.

| # | Resolution | Commit |
|---|---|---|
| C1 | **Withdrawn as a finding: ruled exception.** DQ-5 (option a, `chromatic-aberration/design.md` §19, §14 point 2) accepts Exposure below 0 on a system raw ahead of the fringe step, as White Balance is. No code change was asked for or made; the user guide's Color Fringes paragraph is the designer's sentence word for word, and status.md records the QA manual check (pick at 0, lower to −2, Fringe Map). | ebe1e3c, 2f3a673 |
| C2 | **Withdrawn as a finding: correct as built (DQ-5).** Pinned by `AdjustmentsModelTests.swatchIgnoresTheDecodersExposure` (system raw: swatch at −1 equals swatch at 0; LibRaw-like context: still halves). The doc comments of `renderContextKind`, `refreshFringeSwatches`, `LensRenderer.swatch` and `FringePicker.swatch` no longer claim the swatch follows every value. No decoder exposure stored with a pick, as ruled. | 2f3a673 |
| C3 | **Fixed.** `LiveRegionRenderer.shouldDecode(whileMoving:)` lists Exposure below 0 with White Balance and Noise Reduction, and "Highlights crossing 0" as the one-time change. | 2f3a673 |
| DQ-A | **Ruled** as DQ-5. Its "same root" note is fixed per DQ-5 point 4: `ColorAlignmentMeasurement.decodeSettings` and `AutoAdjuster.whiteBalanceDecodeSettings` drop `exposure`. | ebe1e3c, 2f3a673 |

## Second pass

Reviewed `54e3721..2f3a673`, new commits only (ebe1e3c, 2f3a673; 5f1a85f is
this file). Build and tests: `swift build` clean; full `swift test` 1941 tests
in 250 suites passed with 1 known issue (Highlights −1, #354), macOS 27.2.1
(26B131); `rawDecodeMatchesGolden` ran its 7 cases and passed (not skipped).
`DEVELOPER_DIR=/Applications/Xcode_26.3.app/… swift build --build-tests
--scratch-path .build-xcode26.3`: complete (already built at this head).

### Verdict

Ready for QA. Every first-pass finding is fixed or ruled (table above), the
DQ-5 changes are exactly what the ruling asked for, and no new finding.

### What I checked

- **The two measurement changes.** `ColorAlignmentMeasurement.measure` and
  `AutoAdjuster.whiteBalance` (system-raw branch) now take their settings from
  the new static helpers, which are the old lines plus `exposure = nil`; the
  helpers are the only path to the decode in each. The measured image's
  context comes from that decode (`decoderExposure` 0), and `lensCorrected`
  applies only Distortion and Lens Vignetting, so nothing else shifts.
  Extended range still follows Highlights only, as the test checks. The
  LibRaw and non-raw branches were already exposure-free
  (`whiteBalanceOnly`, plain `decode`). Every caller (`AdjustmentEditor`
  1557, 2180, 2223, `AdjustmentActions` 72, `LibraryCommands` 233) passes the
  stack and gets the change. The other decodes that read stack settings are
  renders or the ruled exception (`FringePicker.samplePixels`,
  `SharpeningMapRefiner`, the live session and region); `MaskDetector.input`
  decodes with default settings. Nothing missed.
- **No rendering change in 2f3a673.** The touched rendering files
  (`LensRenderer`, `FringePicker`, `LiveRegionRenderer`, `AdjustmentEditor`)
  change only comments; the measurement results are stored values computed
  on demand, not a render of a stack. So no pipeline bump and no golden, as
  status.md says.
- **Tests fail without the fix (mutation runs on a scratch copy of the
  tree; nothing under `Sources/` in the worktree was touched).**
  - `exposure = nil` removed from `AutoAdjuster.whiteBalanceDecodeSettings`:
    `measurementsDecodeWithoutTheDecodersExposure` failed (4 issues) and
    `autoWhiteBalanceIgnoresTheDecodersExposure` failed (the solved white
    balance at −2 differs from 0 on the synthetic DNG). The engineer's claim
    holds.
  - `exposure = nil` removed from `ColorAlignmentMeasurement.decodeSettings`:
    `measurementsDecodeWithoutTheDecodersExposure` failed (4 issues, the
    system-reads cases). Color Alignment is tested at the settings level
    only, which is what DQ-5 point 4 asked for.
  - `swatchIgnoresTheDecodersExposure` pins first-pass behavior rather than a
    fix in this commit; it builds the context as
    `AdjustmentEditor.renderContextKind` does, by hand, since PhotoApp has no
    test target. Its second half (gain context halves Y within 1 %) shows the
    comparison is not vacuous.
- **Determinism.** The three DQ-5 tests: 30 of 30 runs passed. That rules
  out a flake rate of about 1 in 10 or worse at roughly 95 %, nothing finer;
  the engineer's structural argument (identical settings and Core Image graph
  on both sides of each equality, a fixed synthetic file, no shared state or
  timing) holds on reading and is the stronger evidence for the two exact
  equalities.
- **Docs.** USER_GUIDE.md's sentence matches DQ-5 point 3; status.md has the
  Review findings table, the QA manual check and the DQ-5 note so QA does not
  file the exception as a bug.

### Question (for apple-ui-designer, minor; not blocking)

- The guide's new last sentence, "Raising Exposure above 0 does not
  matter.", holds for a fringe picked at Exposure 0 or above. A fringe picked
  while Exposure was below 0 on a system raw was read from a darkened decode,
  so raising Exposure afterwards (back to 0 or past it) changes the decode as
  much as lowering it does and can make the pick go stale the same way. Should
  the sentence say "after changing Exposure below 0" (or "a pick made at
  Exposure 0 or above is not affected by raising it")? Wording is the
  designer's; I did not measure a fringe returning in that direction.

## Third pass

Date: 2026-12-06. Reviewed: c5ef220..25d3035 (the designer's DQ-5
Revision 1 and the engineer's guide change). Tests: `swift test --filter
"HelpBookTests|InAppHelpTests"`, 50 tests in 2 suites pass.

### Verdict

Ready for QA. The second pass's question is answered and the guide follows
the ruling word for word; no findings.

### What I checked

- **Second pass question: answered.** design.md §19 DQ-5 Revision 1 makes
  the exception symmetric (a pick made below 0 goes stale when Exposure is
  raised to 0 or past it, too) and rewords item 3's sentence; the change log
  at the end of design.md records it.
- **Guide text matches the ruling exactly.** With whitespace normalized and
  the design's quote markers removed, the whole Color Fringes parenthetical
  in `docs/USER_GUIDE.md` (lines 1045–1050), from "(For a raw file" to "does
  not matter.)", is identical to DQ-5 item 3. The old wording ("Raising
  Exposure above 0", "lowering Exposure a lot") is gone from the guide. The
  Lens Vignetting sentence (line 980) is unchanged, as the ruling says.
- **Help Books.** The guide-reading suites pass (above), including AC1's
  line-for-line check of the book against the guide. The edit adds no
  markers, links or headings.
- **Nothing else changed.** c5ef220 touches only
  `docs/features/chromatic-aberration/design.md`; 25d3035 only
  `docs/USER_GUIDE.md` and this bug's `status.md`. Nothing under `Sources/`,
  `Tests/`, `Scripts/` or `Package.swift`, so no build or golden concern.
- **status.md.** The USER_GUIDE note names Revision 1; the Help Books row
  records the rebuild; the QA manual check has the second leg (pick at −1,
  raise to 0, show the Fringe Map), as Revision 1 asks.
