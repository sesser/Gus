Issue: #344 · Complexity: Hard

# Auto Tone: status

Owner: swift-macos-engineer. Branch `feature/auto-tone`. Spec: the PRD (issue #344's body, approved
2026-12-04) and [`design.md`](design.md).

**State: Done.** Every criterion AC1 to AC9 and AC11 to AC15 is built and has a test; AC6 and the undo
name are also checked in the bundle with the debug script (round 1); AC13's loupe path was checked in the
bundle too (below); AC10 is the owner's manual check. Rounds 2 to 5 (rulings 8 to 17, code review C1 to
C10, design review F1, F2) and round 6 (QA Q1, Q2) are built. Round 7 (the owner's sign-off finding O1, ruling 18,
AC15) and round 8 (C13, rulings 19 and 20, AC15 (e) and (f)) are below. Nothing is blocked. No Design questions; Requirements issues item 5 is a note for the product manager.

## Build and test

| Check | Command | Result |
| --- | --- | --- |
| Baseline before any change | `swift build` | Build complete, no failures |
| Baseline, round 2 | `swift build` | Build complete, clean tree |
| Baseline, round 4 | `swift build` | Build complete, clean tree |
| New suites | `swift test --filter "AutoTone\|Auto Tone"` | 46 tests in 3 suites passed (round 4, with `Auto Tone verification`: 13 tests) |
| Baseline, round 5 | `swift build` | Build complete, clean tree (66c2ffb) |
| Auto Tone and neighbours, round 5 | `swift test --filter "AutoTone\|Auto Tone\|AutoAdjust\|Auto adjustments\|AdjustmentsTests\|HDRChoice\|LibRawDecoderTests\|LibRawFallback\|RAWDecodeGraph\|GPUDemosaicDecode\|PreviewGenerator\|Localization\|Branding\|HelpBook\|InAppHelp"` | 245 tests in 26 suites passed (`Auto Tone verification` 14, `Auto Tone on a raw's decodes` 5, new) |
| Guide, strings, branding | `swift test --filter "HelpBook\|InAppHelp\|Localization\|Branding"` | 60 tests in 4 suites passed (round 4, the guide's Auto Tone paragraph reworded) |
| Full tests | `swift test` | 1924 tests in 250 suites passed (116 s), on the final sources of round 6 (round 5: 1923 in 250; round 4: 1917 in 249) |
| Auto Tone suites, round 6 | `swift test --filter "AutoTone\|Auto Tone"` | 53 tests in 4 suites passed |
| CI toolchain | `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3` | Build complete (Swift 6.2.4, round 5 sources); no warning or error from this branch (the two warnings, `VirtualCopiesTests.swift:170` `#require` and `SmartAlbumTests.swift:165` unused result, are in files this branch does not touch) |
| Bundle | `Scripts/build-app.sh` | rebuilt and signed after round 5 (53 topics); debug-script check in Round 5 |
| Auto Tone suites, round 7 | `swift test --filter "AutoToneTests\|AutoToneVerificationTests\|AutoToneRawDecodeTests\|AutoToneFileTests"` | 53 tests in 4 suites passed after the change, before the new tests; `AutoToneTests` with the AC15 tests: 39 tests in 2 suites passed |
| Full tests, round 7 | `swift test` | 1929 tests in 250 suites passed (116 s) |
| CI toolchain, round 7 | `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3` | Build complete (27.8 s, incremental), exit 0, no warning or error |
| `swift build --build-tests`, round 7 | default toolchain | Build complete; only the two warnings named above, in files this branch does not touch |
| Bundle, round 7 | `Scripts/build-app.sh` | rebuilt (release, 125 s) and signed, 53 topics; debug-script check in Round 7 |

`/Applications/Xcode_26.3.app` exists on this Mac (a symlink to `Xcode-26.3.0.app`), so the pinned path
was used.

## What was built

- `Sources/PhotoCore/Edits/AutoTone.swift` (new): `AutoTone`, the five values, and `measure(luminances:)`,
  the pure measurement. `rendered(_:_:)` is the model of what the renderer does to a neutral pixel, built
  from the renderer's own `LocalToneCurve.stops` and `ToneTable.tone` (nothing tuned by trial: each
  constant has its reason in the type's doc comment).
- `AutoAdjuster.exposure` and its old math are gone; `AutoAdjuster.tone(source:adjustments:)` measures a
  256 px draft render with Exposure, Highlights, Shadows, Whites and Blacks at their defaults (Light group
  on, so Contrast counts as it will once the group is on) and every other adjustment as it is. The
  Adjust tab's button and the grid's batch command both call it and write the result with
  `AutoTone.apply(to:)`.
- `AdjustmentEditor.autoTone()`, `LibraryModel.autoTone()` (renamed from `autoExposure`, the debug
  script's `auto` word unchanged), one undo step "Auto Tone" in both.
- UI per design: the Light heading's `wand.and.sparkles` icon-only `AppKitButton` (tooltip and label
  "Auto Tone", hint, disabled while measuring), the Adjust menu item, the toolbar item (`id: "auto"`
  kept, label and symbol changed), the context menu item, the Activity row ("Measuring tone n of m").
- String Catalog: `Auto Exposure` renamed `Auto Tone`, `Measuring exposure %lld of %lld` renamed
  `Measuring tone %lld of %lld`, the hint added, the old tooltip removed (it had no other user).
  `NSImage(systemSymbolName: "wand.and.sparkles")` is non-nil on this Mac (macOS 27.2); the macOS 15
  availability is not checked (no macOS 15 here, and none is asked for).
- `docs/USER_GUIDE.md`: a new topic "Auto Tone" under Editing (design §4: the wand icon at the right of
  the **Light** heading, Adjust ▸ Auto Tone, the five values, Contrast left alone, hand-set values
  replaced, Undo, each photo measured on its own); the one old mention now says Auto Tone; "Auto
  Exposure" no longer appears in the guide.

### Round 2 (rulings 8 to 11, issue #344's revised PRD)

- `AutoTone.measure(pixels:)` takes `AutoTone.Sample`s (Rec. 2020 luminance and brightest channel);
  `measure(luminances:)` stays as the neutral-pixel form (peak = luminance) the scene tests use.
  `PixelSample.samples()` builds them from the RGBA the measuring render already read back
  (`luminances()` stays for the tests that use it). `AutoAdjuster.tone` calls it.
- Clipping and headroom (R1, R2, AC12) read the brightest channel: a pixel at or above 0.98 in any
  channel is clipped and ignored; the Exposure cap is the 99.5th percentile of the brightest channel;
  luminance still sets the median, the key, Shadows' percentile and Blacks' (R3, R4).
- `AutoTone.rendered(Sample, tone)` models the renderer for a coloured pixel: Exposure scales every
  channel, the local gain (Shadows, negative Highlights) reads the pixel's luminance, and the tone table
  acts on the brightest channel. This matters: Shadows lifts by luminance, so a saturated pixel of low
  luminance is lifted as a grey one is, and Highlights (local, by luminance) barely touches it; Whites
  (per channel) is what holds it. Hence the search is no longer on one "top" number: `clips(tone)` counts
  how many of the brightest 2 % of the protected pixels (by brightest channel) end at or above 0.98 and
  allows half a percent of the pool, as the old percentile check did. Highlights/Whites take the smallest
  shared fraction for which that holds; if even the whole range does not hold it, Shadows come back
  until it does (exercised by a blue patch at 0.9 in the scene tests' output: Exposure 0.1, Shadows 55).
- Near-black stays luminance for the key and the included set, and by brightest channel for the pool of
  protected pixels, so a dark but saturated pixel is not left unguarded.
- R13 (ruling 12): `medianChange(ofBlacks:in:over:)` is the change in stops, by the model, that the Blacks
  value makes to the median included tone; `proposedBlacks(darkest:)` is the flat-picture value as before.
  Blacks is set only when the change is at least `blacksMinimumChange` (0.05). (First built as the largest
  change over every included tone; that gave 0.317 EV on the snow scene, set by its darkest tail, and the
  owner ruled for the median.) Blacks is searched after
  Highlights and Whites; those are found with Blacks 0, which can only leave the top slightly lower.

### Round 3: code review (C1 to C5), design review (F1, F2), rulings 13 and 14

| # | Fix | Test (fails without the fix) |
| --- | --- | --- |
| C1 Blocker | `clips` checks **every** protected pixel, not the brightest 2 %: the pool is sorted by brightest channel, the output grows with it, so the check renders only the pixels from the first that would reach the line with the most local lift in the pool (the lowest luminance), found by binary search, and counts those that do. Exact, and as cheap as before for ordinary pictures (Shadows 0 and Exposure near 0 leave almost nothing to render; the whole auto-tone suite runs in 0.4 s). A protected pixel is kept under `protectLine` 0.97, a percent below the clip line (a pixel already between the two is kept under 0.98): the model reads each pixel's own luminance where the renderer reads a smoothed one, and with the model putting the blue sign at 0.9796 the renderer put it at 0.9801, which counted it clipped. The Exposure cap uses the same line | `blueBesideALampModel`, `redSignBesideALamp` (the reviewer's scenes and a red sign under lamps of 0.85, 0.6, 0.3), `rendererBlueBesideALamp` (the reviewer's image through `AdjustmentRenderer`: 0 pixels newly clipped; with the old top-2 % check the three fail, the renderer one with 729 of 49 152 pixels, 1.5 %, newly clipped). Note for readers of the reviewer's scratch test: its sign index `33 * 256 + 33` is at the bottom of the image in CIImage rows but the readback counts rows from the top, so it read the black frame; the test here uses `(192 - 1 - 33) * 256 + 33` |
| C2 | The measuring render has Contrast 0 and a flat curve (`neutralized`). `rendered` takes the photo's own Contrast and curves as `AutoTone.Finish` (built from the stored Contrast and the curve as it renders, `adjustments.effective.toneCurve`) and applies them where the renderer does: Exposure, local gain, then `ToneTable` (Whites, Blacks, Contrast) and the composite curve and each channel's curve; with per-channel curves the largest of the three channels is taken (the brightest channel is not known; an upper bound, exact for the composite alone) | `rendererWithContrastAndCurve` (contrast -50, 50, -100, an RGB curve, a blue curve with contrast -30, each through `AdjustmentRenderer`: the measuring render shows the patch as drawn (0.6), nothing newly clipped, the model within 3 % of the renderer; with the old measurement the clipping check fails for contrast -50 and the model check for every case), `contrastIsInTheModel` (the held top differs by Contrast and ends under the line in each table) |
| C3 | Highlights and Whites are whole numbers: the amount searched and written is the integer (`values(exposure:amount:)`), never `-(n/100)*100`; `0` not `-0.0` | `wholeSteps` (the reviewer's blue-and-lamp scene and 18 crowded scenes with the patch moved from 0.80 to 0.97: at least 5 different amounts, all whole, and the stack's render hash equals the one built from the rounded values; with `-(amount / 100) * 100` it fails on both) |
| C4 | AC9 can fail and goes through `AutoAdjuster.tone`: `rawsByEitherDecoder` requires a measurement (not "nothing") for both DNGs and, where the system does not read the file (it does not, here), compares with LibRaw's own decode within 0.5 EV; `rawOnlyLibRawDecodes` uses the small X-Trans DNG (`GPUDemosaicDecodeTests`, gated by `systemReadsSmallXTrans` like the tests there), asserts the system does not read it, that `AutoAdjuster.tone` is not nil and not `.neutral`, matches LibRaw's decode within 0.5 EV (Exposure) and 25 points (Shadows), and differs on another white balance. The `(-4...4)` check in `LibRawDecoderTests.autoWhiteBalanceFollowsTheDecoder` is now `!= nil` | with `tone` returning `AutoTone(exposure: 99)` both AC9 tests fail (99.15 and 99.65 EV apart) |
| C5 + ruling 13 (R14, AC13) | `AutoTone.measure` returns nil, and `AutoAdjuster.tone` returns nil, when there is too little to measure. The Adjust tab's `measure` helper returns no change closure then (no `change`, so no undo step, the stack untouched), and the grid's batch skips the photo and returns before `changeAdjustments` when no photo was measured, so the one undo step covers only the photos that changed. The doc comment now says this | `nothingToMeasure` (empty, zeros, 1.5, dust, NaN, 99.9 % near-black, 99.9 % clipped, clipped in one channel only: nil; a picture with 1 % to measure: not nil), `nothingToMeasureInFiles` (a black file and a blown file, each with a 0.1 % patch: nil; a normal file: not nil; a hand-set stack is equal before and after; in a three-photo selection only the normal one is measured). Bundle: see AC13 below |
| F1 | Comments say Auto Tone (`AdjustmentEditor.swift:88`, `AdjustControls.swift:696`) | none (comments) |
| F2 | The history labels in `LibraryRemovalTests` and `StoredLookTests` say "Auto Tone" | none |

**AC13 in the bundle** (rebuilt bundle, copy with its own bundle identifier, scratch library of three JPEGs, one all black;
loupe path only: the debug script has no key window for the grid's menu, `menupress`, and no `open` was used): on the
normal photo `adjust auto tone` records `undo 'Auto Tone'` and one `undo` restores; on the black photo with Exposure -2 and
Highlights 30 set by hand, `adjust auto tone` leaves the same render hash (`05c9841b5bcd`) and both values, and the undo menu
still offers `'Debug highlights'`, not Auto Tone (the script's own undo group for the command stays open and empty, which
shows as an empty name for one `print`; one `undo` pops it and changes nothing). The grid with one such photo plus one normal
photo is a manual check (below): the code skips the photo by construction, `nothingToMeasureInFiles` covers the selection logic.

**Ruling 14** (R1 and R2 guaranteed only for photos without Dehaze, Clarity, a look-up table, Color Mixer or Color Grading,
best-effort otherwise): was no code change, and is **superseded by ruling 15** (round 4, below), which makes R1 and R2 hold for
every adjustment at the measuring resolution. Contrast and the point curves are still modelled exactly (C2).

### Round 4: second code review (C6 to C9, Q3), ruling 15 (R15, AC14)

**Ruling 15** (supersedes ruling 14, which is gone with it: no list of adjustments to be best-effort with): Auto Tone
verifies its values with a real render. R1 and R2 now hold for every adjustment in the stack, at the measuring
resolution.

How it works (`AutoTone.verified`, called by `AutoAdjuster.tone`; `AutoAdjuster.tone(adjustments:engine:render:)` is the seam):

1. One decode of the photo (`PreviewGenerator.sharedDecode`, new, internal: the decode and geometry of `rendering`,
   rendered once per stack), long edge 256 px, draft. **Superseded in round 5 (C10):** one decode per distinct decode
   the stacks get, at most two. The measuring render (the five Light values at their defaults,
   Contrast and the curves too, `neutralized`) is made as before, and the renderer's smoothed luminance of it is read
   back beside it (C6).
2. The model proposes the values (`AutoTone.measure`).
3. **"Before Auto", exactly** (`AutoTone.baseline`): the photo's stack with Exposure, Highlights, Shadows, Whites and
   Blacks at 0 and the Light group on, and **everything else as the photo has it**: Contrast and the tone curves,
   Saturation, masks, the rest. It never depends on the Light values the photo has now (Auto overwrites them), so
   pressing Auto again judges against the same picture (R9). When the photo has no Contrast and no curve this is the
   measuring render itself and is not rendered again.
4. A pixel is **newly clipped** when its brightest channel is at or above 0.98 with the proposed values applied to the
   baseline stack and was below 0.98 in the baseline render, counted per pixel (not the share of clipped pixels, so a
   pixel Highlights brings back cannot offset one that clips). **Tolerance**: 0.5 % of the picture's pixels (A2), rounded
   down (`allowedNewlyClipped`: 245 of 49 152 here).
5. If the real render passes, the model's values are returned **unchanged** (AC14: where the model is right the check
   changes nothing; `rightModelIsUntouched`). If not, one parameter, how far from the proposed values to the strongest
   back-off, is bisected 6 times (to 1/64 of the range): the strongest back-off is Exposure -4, Highlights and Whites -100,
   each rounded to its slider's step, and **only these three move** (Shadows and Blacks are the model's; `pulledBack` in
   the tests). Only values a render has shown to pass are returned: at most 1 + 6 + 1 = 8 renders. If not even the strongest
   back-off passes (an adjustment that brightens whatever Exposure does), the answer was `.neutral`, the five values at their
   defaults. **Superseded in round 5 by ruling 17:** nil, and nothing changes (`nothingPasses`, `nothingPassesThroughTheSeam`).
6. The result is plain slider values (whole numbers for Highlights and Whites, Exposure on its 0.05 step, no `-0`:
   `backOffValues`), one undo step as before. A render that gives no pixels throws `AutoAdjuster.Failure.renderFailed`
   and nothing changes.
7. **Cancellable**: `tone` checks `Task.checkCancellation()` before each render and throws `CancellationError`. The
   detached measurement does not inherit a cancel, so both callers pass it on (`withTaskCancellationHandler`): the grid's
   batch (Stop cancels the batch task, which cancels the photo being measured and writes nothing) and the Adjust tab
   (`AdjustmentEditor.autoMeasureTask`, new, cancelled when the photo changes, which also clears `isMeasuring`; a cancelled
   measurement writes nothing and leaves the state to whatever is open now). Off the main actor as before.

| # | Fix | Test (fails without the fix) |
| --- | --- | --- |
| C6 Blocker | The model reads the renderer's smoothed luminance for the local gain (`Sample.local`, from `AdjustmentRenderer.smoothedLuminance` of the measuring render, read back as the guide to the power 4); the binary search's bound uses the lowest smoothed luminance in the pool (still exact: `stops` falls as luminance rises). Where the render has nothing smoothed (the pure-model tests) `local` is the pixel's own luminance. Reviewer's lights grid, through the real renderer, model alone: 600 / 2400 / 2400 / 1632 pixels newly clipped before, 0 / 0 / 0 / 0 now (blue 12 px: 84, under the 245 allowed) | `smallLights` (five scenes: the model before C6, `smoothing: false`, clips 3 % to 5 % of the picture through `AdjustmentRenderer`, over the tolerance; with the check it is within it; the smoothed model is within it alone), `rendererBlueBesideALamp` and `rendererWithContrastAndCurve` now run the model with the smoothed luminance and assert its predicted count of clipped pixels (the lamp scene: 12 and 12, asserted within 25 pixels so a different GPU's rounding does not flake it; the contrast cases within 25 pixels, Contrast 50 within 110 because its steep table magnifies a one percent difference at the ring; all under the 245 allowed) |
| C6, the 0.97 line | **`protectLine` is now 0.965**, justified by measurement: with the smoothed luminance in the model, the renderer ends a pixel at most **1.26 % above** the model (and up to 3 % below it) over the lamp and seven scenes of small lights; 0.98 / 0.965 is 1.55 %, so no pixel the model puts under the line is at or over the clip line in these scenes (0 pixels, `rendererResidual`, which asserts it). 0.97 (1.03 %) was under the 1.26 %. A wider margin would darken pictures to cover what the check now covers; whatever is beyond it is pulled back by the real render. AC2's Exposure bound (log2(0.965 / 0.5) = 0.948, so at most 0.90 against the PRD's 0.996), AC12 and AC1 hold (suite green) | `rendererResidual` |
| C7 | Covered by the check, as the reviewer allowed and ruling 15 asks (Saturation is not modelled). | `saturationAndVibrance` (Saturation +50 on a red patch (0.35, 0.02, 0.0), +100 on blue and red, Vibrance +100 on red and orange: the model alone newly clips 1600 pixels each, 3.3 %, 6.5 times the tolerance; with the check 0 to 156 pixels (the 156 is Saturation +100 on blue at Exposure 0: nothing Exposure can do); only Exposure, Highlights and Whites differ from the model's; green patches the model gets right: the values equal the model's), `smallLightsWithVibrance` (the lights grid with Vibrance +100), `maskedBrightening` (a radial mask with Exposure +1 over a grey patch: a mask is in the check), `idempotentAfterPullingBack` (pressing twice gives the same values, whatever the Light values before and with the group off). The reviewer's own red (0.45, 0.05, 0.02) at Saturation +50 is, with C6 and the new line, 16 pixels under the model alone (see Requirements issues, item 4) |
| C8 | The guide's Auto Tone topic says Auto Tone "tries to hold the highlights", that it checks its values on a small copy of the photo with all the other adjustments applied, pulls Exposure, Highlights and Whites back until, apart from a small allowance, nothing that was not blown out becomes so, and that on the small copy a tiny bright detail can still be blown out. No claim about full-resolution detail | `HelpBook`, `InAppHelp` suites (the guide builds) |
| C9 | Stale numbers and lines in this file: the measurement summary (0.98 and 0.97 lines, the doubled "fewer than 0.5 %" sentence), the AC12 row's 0.9775, Open question 7's limit 2 (now closed by C6) | none (docs) |

**The check against the model's own tests.** The model-only tests (`AutoToneTests`) are unchanged in what they assert except the two
renderer ones above; they run on `AutoTone.measure` and `rendered` without the check, so they keep testing the model. AC14 is
`AutoToneVerificationTests` (13 tests): each scene is counted by the test itself from two renders (the baseline and the result),
not by the production code. The tests show the failure without the check by asserting, on the same scene, that the unverified
values clip more than the tolerance and then that the verified ones do not: the lights grid with the model as it was before C6
(`verifying: false, smoothing: false`; after C6 the smoothed model alone passes it, which is C6's point), the three C7 scenes with
the model alone.

**Cost of the check** (this Mac, Apple silicon, the test engine, a debug test run with PhotoCore optimized; synthetic
files, no camera raw here: a raw's first render, its decode, is not measured, and each render of a shared decode is as
cheap as any other for these files, so a raw's cost is the one decode plus these):

| Case | Before (model only, the old measurement's renders) | Now |
| --- | --- | --- |
| Typical: 6000 x 4000 JPEG, plain stack, the model passes | 1 render + readback, 8 ms (20 ms cold) | 2 renders (the smoothed luminance, and the check; the baseline is the measuring render), 8 ms (the same, noise) |
| Heavy stack (Contrast 20, Dehaze, Clarity, Vibrance, Saturation, a radial mask), model passes | 1 render, 24 ms | 3 renders (the baseline differs: Contrast), 19 to 27 ms |
| DNG 1536 x 1152, heavy stack | 47 ms | 32 ms warm (121 ms on the first run) |
| Worst: the model fails and the search runs (Saturation +100 over a blue patch) | n/a | 8 renders and the model, 17 ms on a solid-colour image |
| The model's own work (65 536 samples, 5 % near the top, a deliberately loose bound) | 22 ms | 22 to 29 ms (the lowest smoothed luminance in the pool sets the bound for the binary search) |

So a press costs one or two renders more of the 256 px copy in the usual case and at most eight more in the worst, each 2 to
15 ms here on these files; on a real full-stack photo each is the cost of the one measuring render it already paid. The
grid's batch pays it per photo, off the main actor, with the progress and Stop as before.

**In the bundle** (rebuilt bundle, a copy with its own bundle identifier, a scratch library imported from `photobench`'s JPEGs, `--library-root`
on the launch, no `open`, no activated launch; the loupe path with `adjust auto tone`, not `click`): on a photo with Saturation 100,
Exposure 2 and Highlights 30 set by hand, `adjust auto tone` leaves Saturation 100 and sets Exposure -0.2 and no Highlights
(`undo 'Auto Tone'`); a second `adjust auto tone` leaves the same render hash (`337d9e5f5e4f`); on another photo with the same hand-set
values, one `undo` brings back Exposure 2, Highlights 30 and Saturation 100, and the undo menu then offers `'Debug highlights'`, not
Auto Tone, with `redo 'Auto Tone'`. The grid path is unchanged in structure and is a manual check (below).

### Round 5: third code review (C10), rulings 16 and 17 (Complexity Hard)

The owner raised the issue's Complexity to **Hard** on 2026-12-04; this round is a fresh engineer on that tier, started from
this file and `code-review.md`.

| # | Fix | Test (fails without the fix) |
| --- | --- | --- |
| C10 Blocker | **Every render Auto Tone makes is over the decode the loupe and export give that stack.** `PreviewGenerator.SharedDecode` (now a small non-`Sendable` class, made and used inside one synchronous measurement) keeps one decode per distinct decode a stack gets: geometry plus `renderer.decodeSettings(for:)` as the decoder that read the file applies them (`Decoder.decodesAlike`: the system decoder applies every setting; LibRaw's color step only the white balance, the machine learning request falling back to the same classical decode; ImageIO none). A missing decode is made through `PreviewGenerator.decode`, so a raw's comes from `RAWDecodeGraph.output(of:)` with a graph of its own; no decode's prepared graph is used for another's (the CLAUDE.md rule). Auto Tone's stacks differ only in the five Light values, and of those only Highlights < 0 or Exposure < 0 changes the settings (`extendedDynamicRange`), so a raw the system reads gets at most two decodes and anything else one. The doc comment says this now. `rawDecodeSettings` and how every existing stack renders are unchanged (#346 is the pre-existing behaviour). | `darkRawWithBrightPatches` (the reviewer's case, a computed mosaic so the file is the same bytes every run: a dark ramp to 4 % of white with two patches at 0.75 and 0.85 of white, 1.5 % of the frame; `AutoAdjuster.tone(source:)`, then newly clipped pixels counted from `generator.image` for the baseline and the result, one decode per stack: **137 and 91** of 49 152, 245 allowed; **on ce4e4cc's sources it fails with 672 and 623**, run with this branch's test file over a stash of the sources). `sharedDecodesAreTheLoupesDecodes` (four stacks, Contrast 10 with Highlights/Whites -40, Exposure -0.5, Exposure +1 with Shadows: the shared decode's readback is bit-identical to `generator.image`'s for the system raw and a JPEG; 2 decodes for the raw, 1 for the JPEG; `decodesAlike` as expected). `libRawDecodesOnce` (the X-Trans DNG only LibRaw decodes, gated as the AC9 test: bit-identical, 1 decode for Highlights -40, another white balance is another decode) |
| C10, the model's basis | **The model measures the decode its values will be rendered from.** It measures the neutralized stack over the baseline's decode as before. If its values would be rendered from another decode (`decodesAlike` false: Highlights or Exposure below 0 on a raw the system reads), it renders the neutralized stack once more over that decode and measures again, with "already clipped" (R2) taken from the baseline decode (`Sample.clipped`, new, by default `peak >= clipLine`; `PixelSample.samples(clipped:)`). Why: the model predicts the picture from the pixels it measures; the extended decode is up to 1.11, 1.16 and 1.23 times brighter in the highlights of these files with patches at 0.75, 0.85 and 0.95 of white, so measured on the standard decode the model under-recovers and the check has to pull back with its one-parameter bisection, which lowers Exposure too: 1.35 and 1.20 EV instead of 1.45 on the two files (the scene darker than the key asks, R4). Measured on its own decode the model is right and the check passes it untouched (AC14). Why "clipped" from the baseline decode: ruling 16's "before Auto" is that decode, and a pixel the brighter decode puts over the line was not clipped before and must be held under it, not ignored. If the second measurement's values would be rendered from the standard decode after all (not seen), they are used anyway: the check renders each candidate over its own decode, so R1 holds whatever the model says | `theModelMeasuresItsOwnDecode` (dark raw at 0.75: the model alone, `verifying: false`, clips 137, within 245; the model measured on the decode at 0 only clips 672 once its values are rendered from their own decode; `AutoAdjuster.tone` returns the model's values unchanged). `clippedComesFromTheDecodeBeforeAuto` (pure model: 2 % of pixels at 1.1 that were not clipped before Auto are held under the clip line with Highlights below 0; the same pixels flagged clipped are ignored and give the measurement without them; `samples(clipped:)` takes the flags) |
| Ruling 16 (Q4) | "Before Auto" stays the baseline: the photo with the five Light values at 0, Light on, everything else as it is (`AutoTone.baseline`). No code change. Its decode is the one those values get (the standard decode on a raw), which is what this round's `before` render uses. For SCOPE at Ship: "before Auto: with the Light values at 0" (the reviewer's request) | `idempotent`, `idempotentAfterPullingBack` (unchanged) |
| Ruling 17 (Q5) | If even the strongest pull-back fails the check, Auto Tone changes nothing: `AutoTone.verified` returns nil (was `.neutral`, which also changed Shadows and Blacks), `AutoAdjuster.tone` returns nil, and the callers' R14 path applies (no values change, no undo step, the grid skips the photo). The guide says so | `nothingPasses` (nil; the strongest back-off was the last render and `.neutral` was never tried; 8 renders), `nothingPassesThroughTheSeam` (a render seam in which every stack with any Light value set renders blown out: `AutoAdjuster.tone` returns nil after 1 + 8 renders, while the model alone gives values). The callers' handling of nil is R14's (`nothingToMeasureInFiles`) |

**Fourth code review (C11, Nit), fixed:** the nil-path comments in `AdjustmentEditor.autoTone` and the grid's batch
(`BatchActions`) now name both reasons for nil: nothing to measure (R14) and no values that pass the check (ruling 17).
Comments only; `swift build` clean.

**Cost of the second decode** (this Mac, debug test build with PhotoCore optimized, five warm runs of a whole `AutoAdjuster.tone(source:)` on a dark raw with a bright patch, whose values have Highlights below 0; synthetic uncompressed Bayer DNGs, no camera raw here):

| File | ce4e4cc (one decode) | Now (two decodes, and the model's second measurement) |
| --- | --- | --- |
| DNG 1536 x 1152 | 33 to 38 ms | 54 to 70 ms |
| DNG 6000 x 4000 | 102 to 105 ms | 175 to 184 ms |
| JPEG 1536 x 1152 / 6000 x 4000 | 11 / 15 ms | 10 to 14 / 14 to 15 ms (one decode, as before) |

Broken down on the 6000 x 4000 DNG: the extended decode with its first render takes 53 to 57 ms against 21 to 24 ms for another render of a decode already made, so the decode itself is about 32 ms; the rest of the added time is the model's second measuring render and its smoothed luminance. A camera raw's draft decode at this size is slower than these uncompressed files' (not measured: no camera raw here), and the added cost is one such decode per press, or per photo in the grid's batch (off the main actor, with progress and Stop as before). A raw whose values have Highlights and Exposure at or above 0, and every JPEG, HEIC and LibRaw-only raw, pay nothing more.

**In the bundle** (round 5: `Scripts/build-app.sh`, a copy with bundle identifier `test.autotone.scratch`, a new scratch library
imported with `addfolder` from a folder holding a `photobench` JPEG and DNG and the two dark raws of `darkRawWithBrightPatches`;
`--library-root` on every launch, the executable run directly, no `open`, no activated launch; the loupe path with `adjust auto tone`,
never `click`): `dark075` gets Exposure 1.45, Highlights -60, Shadows 61, Whites -60 (the test's values), `undo 'Auto Tone'`; a second
`adjust auto tone` leaves the same render hash (`9a424f395c89`) and adds no step; `dark085` gets Exposure 1.45, Highlights and Whites
-62, Shadows 61, saved (hash `0cc939004e42` after a relaunch). The `photobench` DNG is an average scene whose values are all 0, so
nothing changes (R11; confirmed by `AutoAdjuster.tone` on the same file in a test). Ruling 17 cannot be reached from the debug script
(no adjustment brightens whatever Exposure does); the seam test covers it.

Determinism (round 5): the new file tests write one computed mosaic (no Core Graphics drawing, so the same bytes every run) and render it
on one GPU in a serialized suite, with no clock, shared state or waits; the pure test is a function of fixed data. The thinnest margins:
137 against 245 allowed, and the ce4e4cc-style model at 672 against 245 (2.7 times). The shared-decode test asserts bit-identical
readbacks of two separate decodes of the same file with the same settings (the same graph on the same context). Run 20 times
(`AutoToneRawDecodeTests` and `Auto Tone verification` together): 20 of 20 passed, which rules out a flake rate above about 15 % at
95 %; below that the structural argument is the evidence.

### Round 6: QA findings (Q1, Q2)

| # | Fix | Test (fails without the fix) |
| --- | --- | --- |
| Q1 Should | Auto wrote Exposure as `n × 0.05` (`AutoTone.rounded`, `roundedDown`), so 2.3 was stored as 2.3000000000000003 (60 of the 161 steps differ from the decimal) and the render hash differed from the same value typed by hand (R7, AC5). Now a whole number of steps divided by `stepsPerEV` (20), as the old Auto wrote it and as the value typed is stored (a slider drag stores `n × 0.05`, filed as #347; code review C12): `n / 20` is the double nearest the decimal, the same double a literal or a typed "2.3" gives. The check's pull-back (`backedOff`) goes through the same rounding. No render changes (one ulp, below anything the renderer resolves); no pipeline version change | `plainSliderValues` (now 11 scenes on different Exposure steps; the hand-built stack takes Exposure as the two-place decimal typed, `typed`, never Auto's own double; asserts the scenes reach at least two steps where `n × 0.05` is not the decimal: **6 issues on the old rounding**, render hashes and values differ), `exposureStepsAreDecimals` (every step from -4 to +4, from just under, on and just over it, `rounded`, `roundedDown` and a pull-back give the decimal: **301 issues on the old rounding**) |
| Q2 Nit (test) | `keepsTheKey` (AC3) now also measures a dark scene with nothing bright in it (median 0.03, no patch to cap Exposure), so only the key rule keeps it dark: it must end brighter than before, at least half a stop under mid grey and under the average scene after Auto, and its Exposure must be half the stops to mid grey within a step | With `keyFraction` 1.0 (QA's mutation M2) `keepsTheKey` **fails with 3 issues** (0.5 stop under grey and the average scene, and the half-way Exposure); with 0.5 it passes (it ends 0.93 stops under grey: Exposure brings it to 1.3, Shadows lift it a little) |

**Sixth code review (C12, Nit), fixed:** the comment on `AutoTone.rounded` and the Q1 row said Exposure is written "as the slider
writes it"; a slider drag stores `n × 0.05`, and Auto's `n / 20` is the value typed. Both now say so (comments and this file only;
the slider is #347). `swift build` clean.

### Round 7: owner's sign-off finding (O1), ruling 18 (R5, AC15)

**O1 (owner, at sign-off, 2026-12-04).** Auto Tone's Shadows is too aggressive: the result looks flat, like faux HDR. On the
owner's engine-bay CR2 Auto gave Exposure +1.35, Highlights -68, Shadows +76, Whites -68, Blacks 0; on a normally exposed
sunlit photo (green grass, trees with deep shade, a truck) it gave Exposure -0.20, Highlights -3, Shadows +100, Whites -3. QA had
flagged it as Q3 (`qa.md`). **Ruling 18**: Shadows moves the dark tones half the distance to its target, as `keyFraction` does
for the key, and no longer makes up for Exposure the highlights held back.

Root cause: the old rule lifted the 10th-percentile tone (after Exposure) **all the way** to the shadow line (two stops under mid
grey), and on top of that asked Shadows for whatever part of the key Exposure was not allowed (`needed = max(key - exposure, 0,
log2(shadowLine / low))`). A sunlit picture with a tenth of it in deep shade has its 10th percentile two or more stops under the
line, which takes the whole slider (+100: the full curve lifts a tone at 0.01 by about 2.1 stops); and on a dark picture whose
highlights held Exposure back, the missing stops went into Shadows too.

| # | Fix | Test (fails without the fix) |
| --- | --- | --- |
| O1, ruling 18 | `AutoTone.shadowsLift(low:)` (new, the whole rule): the stops wanted are `keyFraction` (the existing 0.5, no new constant) times `log2(shadowLine / low)`, `low` the 10th-percentile included luminance after Auto's Exposure; the value is those stops over what the whole slider lifts a tone at `low` (`LocalToneCurve.stops`, the renderer's curve, linear in the slider), rounded to a whole step, at most 100, and 0 when the lift wanted is under 0.05 stops (Exposure's step, as before) or the tone is at or above the line. `key` no longer enters it: no spillover. Everything else is unchanged: R1's protection and the real-render check (Shadows still comes back when the whole range of Highlights and Whites cannot hold a saturated top), R13 Blacks, the nil paths (R14, ruling 17), Exposure on `n / 20`, whole-number sliders, idempotence (the rule reads the same measuring render as before). No render, pipeline or stored-format change | `shadowsGoHalfWay` AC15 (a), four scenes 0.5, 1, 1.5, 2 stops under the line, Exposure 0: the lift Shadows makes to the 10th-percentile tone is D/2 within one slider step's effect, and the unhalved value (computed in the test, through `LocalToneCurve.stops`) lifts it D and is twice the value within 2. `noSpillover` AC15 (b), the same dark scene (median 0.0225, key +1.5) with a saturated blue patch that holds Exposure to +0.85, and without it (Exposure +1.5), the shade placed so both 10th-percentile tones after Exposure are 0.0319: Shadows 18 and 18; the old rule gives 47 and 36. `wellExposedGetsNoShadows` AC15 (c), three average scenes with the 10th percentile at or above 0.045: Shadows 0 (passes on the old rule too: it gave 0 there). `darkSceneShadowsAreModest` AC15 (d), the engine-bay-style `dark` scene: the old rule's value, computed in the test, is 49; now 25; and on six scenes Shadows never passes the value that lifts the 10th percentile to the line. `wideRangeShadowsAreModest`, below. **On the old rule** (`shadows(for:)` restored, this branch's tests): (a), (b), (d) and the wide-range test fail (13 issues); (c) passes, as expected |

**The well-exposed wide-range scene** (`AutoToneTests.wideRange`, synthetic: 68 % grass and trees around mid grey, 20 % sky and
sunlit paint near 0.85, 12 % deep shade around 0.01, a little over two stops under the shadow line; deeper shade would be
near-black and not count, R3): Exposure -0.15, Highlights 0, Whites 0, Blacks 0 both before and after; **Shadows +100 before
(the old rule, the full slider, and short of the line even so), +51 now**: the shade's 10th percentile (0.0106 after Exposure, 2.08
stops under the line) is lifted about 1.04 stops instead of 2.08 and stays about a stop under the line.

**Every scene of the suite, before and after** (pure model; only Shadows changed):

| Scene | Before | Now |
| --- | --- | --- |
| `dark` (engine-bay style, median 2.6 stops under grey) | E +1.25, H/W -24, S 49 | E +1.25, H/W -24, **S 25** |
| `crowded` | E +0.85, H/W -38, S 18 | E +0.85, H/W -38, **S 9** |
| dark with nothing bright (`keepsTheKey`) | E +1.25, S 50 | E +1.25, **S 25** (median after 1.13 stops under grey, was 0.93) |
| `average`, `bright` | S 0 | S 0 |
| `wideRange` | E -0.15, S 100 | E -0.15, **S 51** |

**What the owner's two photos would roughly get now: synthetic stand-ins, not the photos.** No CR2 or the truck photo is here. I
searched synthetic luminance scenes for the ones whose old values come nearest the owner's and measured them with the new rule.
Stand-ins are neutral pixel lists through the model alone (no real render, no smoothed luminance, no colour), so they show the
direction and rough size, nothing more.

| Stand-in for | Stand-in's old values | Now |
| --- | --- | --- |
| Engine bay (median 0.015, 2 stops of spread, a 4 % figure at 0.95, a 3 % box at 0.25); owner's photo gave E +1.35, H/W -68, S +76 | E +1.35, H/W -55, S 68 | E +1.35, H/W -55, **S 34** |
| Sunlit truck (median 0.25, 10 % sky at 0.9, 15 % shade around 0.01); owner's photo gave E -0.20, H/W -3, S +100 | E -0.20, H/W 0, S 92 | E -0.20, H/W 0, **S 46** |

So roughly: the engine bay about +30 to +38 (half its +76, less if some of that +76 was spillover from the held-back Exposure),
the sunlit photo about +45 to +60. The owner's +100 may have been the slider's limit with more wanted; even so, the new rule has a
ceiling of about +65 when Exposure is near 0: the darkest tone that counts is `blackFloor` (five stops under grey, three under the
line), half of three stops is 1.5, and the full slider lifts a tone there about 2.35 stops. Whether +45 to +60 still looks flat on
that photo is the owner's call at the next sign-off (Requirements issues, item 5).

**In the bundle** (round 7: `Scripts/build-app.sh` after the change, a copy with bundle identifier `test.autotone.scratch`, a new
empty scratch library with `addfolder` of a folder holding the `photobench` JPEG and DNG, round 5's `dark075` and `dark085` raws and
QA's `engine`, `average` and `snow` scenes; `--library-root` on the launch, the executable run directly, no `open`, no activated
launch; the loupe path with `adjust auto tone`, never `click`). Each photo: `adjust auto tone`, `print adjustments`, `print undo`,
then the same again:

| Photo | Before ruling 18 (round 5, `qa.md`) | Now | Second press |
| --- | --- | --- | --- |
| `engine` (QA's synthetic engine bay) | E 2.3, H/W -73, S 42 | E 2.3, H/W -73, **S 21** | same hash `95952c9fa1b0`, no new step |
| `dark075` | E 1.45, H/W -60, S 61 | E 1.45, H/W -60, **S 30** | same hash `3c6922625396`, no new step |
| `dark085` | E 1.45, H/W -62, S 61 | E 1.45, H/W -62, **S 30** | same hash `b3256a248a27`, no new step |
| `average` (flat card) | E -0.05, Blacks -93 | the same, hash `b10ba97c71d7` as in `qa.md` | same |
| `snow` | E -1.05 | the same, hash `b659db2ed3d0` as in `qa.md` | same |
| `photobench` JPEG | E -0.15 | the same | same |

Every first press records `undo 'Auto Tone'`; the second shows the script's own empty group (`undo ''`), as in round 3.

Determinism (round 7): the five new tests are pure functions of fixed data (constant pixel lists and the suite's fixed-seed
scenes, no render, clock, shared state or waits), so they give the same result every run; that is the structural argument, not a
run count.

**Round 7 follow-up (owner's re-check, 2026-12-04).** The owner first reported the truck photo still at Shadows +100. Diagnosed
on copies of the two raws (read-only, in the session's scratchpad; not in the repository), clean stack, each bundle copied with its
own bundle identifier and run on a new scratch library with `--library-root` and `adjust auto tone`: the bundle that gave +100 was
the sign-off copy built at 19:03, **before round 7**. It reproduces the owner's original values exactly; the round-7 bundle does not.

| Bundle | Truck | Engine bay |
| --- | --- | --- |
| Sign-off copy (pre-round-7) | E -0.20, H/W -3, S +100 | E +1.35, H/W -68, S +76 |
| Round 7 (`build/Gus.app`) | E -0.15, H/W 0, **S +51** | E +1.35, H/W -67, **S +38** |

The owner re-checked with the round-7 build: **Shadows now looks fine on both photos** (truck +51, engine bay +38). No further
change to the rule (the other options considered were not taken).

Measurements on the real files (round 7, the 256 px measuring render, luminance after Auto's Exposure):

| | Truck (E -0.15) | Engine bay (E +1.35) |
| --- | --- | --- |
| Near-black share (luminance under 0.005625, five stops under grey) | 11.4 % | 32.8 % |
| Included tones p10 / p25 / p50 | 0.0104 / 0.0437 / 0.194 | 0.0165 / 0.0235 / 0.059 |
| 10th-percentile tone under the target (0.045) | 2.11 stops | 1.45 stops |
| Half-way lift; what Shadows 100 lifts that tone (`LocalToneCurve.stops`) | 1.05; 2.07 stops | 0.72; 1.81 stops |
| Shadows: round 7 / the old full-distance rule | 51 / 100 (needed 102 %, clamped) | 38 / 76 |
| Lift at that tone in the real render (Shadows as set; at 100) | 1.03 stops; 2.01 | 0.69 stops; 1.80 |

Minor note, left unchanged: Shadows is computed at the model's Exposure and is not recomputed when the real-render check pulls
Exposure back (the check moves only Exposure, Highlights and Whites, R15). On the engine bay the model proposed +1.45, the check
wrote +1.35, and Shadows stayed 38; at +1.35 the rule would give 40.

**Guide**: the Auto Tone topic said "it lifts what is too dark"; it now says it lifts what is too dark only part of the way, so
deep shade still looks like shade. No other wording changes.

### Round 8: eighth code review (C13), rulings 19 and 20 (AC15 (e), (f))

| # | Fix | Test (fails under the matching mutation) |
| --- | --- | --- |
| C13 Nit | `docs/USER_GUIDE.md`: the Auto Tone paragraph's 133-character line re-wrapped to the guide's wrap (Markdown joins the lines; the book is unchanged) | none (docs) |
| Ruling 20 (Q7), AC15 (e) | No code change: the floor stays. `shadowsLift` gives 0 when the lift wanted is 0.05 stops or less (Exposure's step, the smallest change Auto Tone makes, as R13's floor for Blacks), that is a 10th-percentile tone 0.1 stop or less under the line, on it included | `shadowsFloor` (AC15 (a)'s scene, Exposure 0, the 10th percentile 0, 0.05, 0.09, 0.1, 0.11 and 0.15 stop under the line: Shadows 0 up to 0.1, above 0 at 0.11 and 0.15; for the tones under the line the half-way rule without the floor is checked to give more than 0). **With the floor removed** (`wanted > 0`): 3 issues (0.05, 0.09, 0.1 get Shadows) |
| Ruling 19 (Q6), AC15 (f) | No code change: Shadows is computed at the Exposure the model proposes, before the real-render check, and is not recomputed when the check lowers Exposure (the check moves only Exposure, Highlights and Whites, R15). On the owner's engine bay this is 38 where the final Exposure would give 40 (Round 7 follow-up) | `shadowsAtTheModelsExposure` (`Auto Tone verification`: Saturation +50 over a red patch with a darker area at 0.008 as the 10th percentile; the model proposes E +1.25, H/W -45, S 36; the check writes E +1.15, H/W -46, **S 36**; the test checks that 36 is the rule at +1.25 and that the rule at +1.15 is another value, 38). **With Shadows recomputed after the check** (a mutation in `AutoAdjuster.tone`): fails, Shadows 38 |

**Ninth code review (C14, Nit), fixed:** `shadowsFloor`'s case at exactly 0.1 stop sat one ulp under the floor (the lift wanted
came out 0.049999999999999975), so it could not tell `>` from `>=` and could flip on another libm. The case inside the floor is now
0.0999 stop (0.11 stays the one beyond it), with a comment that exactly 0.05 cannot be pinned in binary floating point. Tests only;
Auto Tone suites after the fix: 60 tests in 4 suites passed.

Results (round 8): Auto Tone suites (`swift test --filter "AutoToneTests|AutoToneVerificationTests|AutoToneRawDecodeTests|AutoToneFileTests"`)
60 tests in 4 suites passed; full `swift test` 1931 tests in 250 suites passed (114 s); CI toolchain
(`DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3`) Build
complete, exit 0, no warning or error. Both new tests are pure or single renders of fixed images on one GPU in serialized suites (no
clock, shared state or waits); structural argument, not a run count. No bundle rebuild: no app code changed (the guide's re-wrap
changes no rendered text).

## The measurement (summary; the doc comment on `AutoTone` is the full account)

Pixels whose brightest channel is at or above 0.98 are clipped and ignored (R2); pixels whose luminance
is under 0.18/32 (five stops below grey) are near-black and ignored for the key (R3); fewer than 0.5 % of
the picture left to measure gives no values and no change (R14). Over the rest:

- Highlight protection checks every pixel: it keeps each under `protectLine` 0.965 (1.5 % under the clip line,
  see C6 below), through the renderer's table including the photo's own Contrast and curves, with the local gain
  read from the renderer's smoothed luminance (`Sample.local`).
- **Exposure**: the median brought half way to mid grey in stops (so the scene's key is kept, R4; an
  average scene stays put, R11), held where the 99.5th percentile would pass 0.965 unless Highlights and
  Whites at their full strength can keep it (R1: no one-stop allowance), then floored to 0.05 EV, ±4.
- **Highlights and Whites**: the smallest equal whole amount, both negative, for which at most half a
  percent of the protected pixels, taken through the renderer's curves, end at or over their line
  (0.965; 0.98 for one already between the two). Never positive.
- **Shadows** (ruling 18, round 7): lift the 10th percentile, after Exposure, half the stops to two stops
  under grey (`keyFraction`), nothing for Exposure the highlights held back; solved with `LocalToneCurve.stops`,
  which is linear in the slider (`shadowsLift`).
- **Blacks**: never lift; only a flat picture (1st percentile above two stops under grey and not above
  grey) gets them, 0 at the line to -100 at mid grey, and only when that changes the median included tone
  by 0.05 EV or more (R13).
- **The check with a real render** (R15, ruling 15; round 4, below) follows all of this and pulls Exposure,
  Highlights and Whites back where the real render clips more than R1 allows.

## Acceptance criteria

| AC | Result | Test or check |
| --- | --- | --- |
| AC1 R1, R2 | Done | `AutoToneTests.neverNewlyClips` (dark, average, bright, crowded scenes: near-white share after, through the renderer's curves, is not above before + 0.5 pp; neutral pixels, so brightest channel = luminance; the coloured case is AC12); `clippedSkyIsIgnored` (10, 30 and 60 % clipped sky: the result equals the one with the sky cropped out, every value) |
| AC2 R1, R3 | Done | `nearBlackDoesNotDriveExposure` (the PRD's scene: headroom 0.971, Exposure at most 0.996 and the patch at or under 0.98; old math reproduced in the test: mean -9.20 EV, +6.73, held to +5.73, clamped +4; new at least 3 EV lower); `nearBlackShareDoesNotMatter` |
| AC3 R4 | Done | `keepsTheKey` (median after: dark < average < bright; dark above its value before; round 6, QA Q2: a dark scene with no bright patch ends at least half a stop under mid grey and the average scene, Exposure half the key; fails with `keyFraction` 1.0) |
| AC4 R5, R6 | Done | `setsTheToneSliders` (dark: Shadows > 0 and Exposure > 0; crowded: Highlights < 0, Whites <= 0; Highlights, Whites, Blacks never positive); `leavesTheRest` (Contrast and the other modules equal). Wording corrected by ruling 11 (Shadows above 0, Blacks never raised): `setsTheToneSliders` asserts Shadows and Exposure above 0 for dark, Highlights below 0 for crowded, and Blacks at most 0 for every scene |
| AC5 R7 | Done | `plainSliderValues` (same render hash as the values typed by hand, Exposure as its two-place decimal, over 11 scenes on different steps; only the `exposure` and `tone` operations; whole steps in range; `PreviewCacheKey.currentPipelineVersion == 13` pinned), `exposureStepsAreDecimals` (round 6, QA Q1). No golden or pipeline change |
| AC6 R8 | Done | `AutoToneFileTests.oneUndoStep` (catalog: one change, undone to the exact earlier stack, redone to the same values). In the bundle, with the debug script, clicking the button (`click`) on a photo with Exposure 2, Contrast 15, Highlights 30 gives Exposure -0.15, Contrast 15, Highlights gone; `print undo` says `'Auto Tone'`; one `undo` restores 2 / 15 / 30; redo is offered as `'Auto Tone'` |
| AC7 R9 | Done | `AutoToneFileTests.idempotent` (the values applied then measured again are equal; hand-set Light values, the group turned off and the stored-stack round trip all measure the same; Contrast changes the result, as it must). Bundle: pressing Auto twice gives the same stack |
| AC8 R10, R11 | Done | `gridAndTabAgree` (the live values and the stack the grid reads, `Adjustments(stack:)`, give identical values, three photos; both call `AutoAdjuster.tone`); `averageSceneStaysClose` (the average scene only: Exposure within 0.3 EV of the old math, the other four within ±20); `oneStopUnderGetsHalf` (R4: a scene one stop under gets Exposure +0.5 ±0.1, not the old +1, and is not compared with the old math) |
| AC9 R12 | Done | `rawsByEitherDecoder` (the existing synthetic DNG fixtures: `AutoAdjuster.tone` through whichever decoder this Mac gives each, and LibRaw's decode of the same file measured directly; where the system does not read the file the two agree within 0.5 EV). On this Mac the system reads these DNGs, so the LibRaw path is the direct measurement |
| AC11 R13 | Done | `snowGetsNoBlacks` (the model's -77 is what the rule would set; its change at the median included tone is 0.015 EV, under 0.05; Auto's Blacks is 0), `blacksNeedAChange` (a scene whose value would be -4 changes its median tone by under 0.05 EV and gets 0; the flat scene's -51 changes its median by 0.064 EV and is set), `blacksNeverRaised` (seven scenes, never above 0), `blacksOnlyForAFlatPicture` (flat below 0; average, dark, high-key 0) |
| AC12 R1, R2 | Done | `blueIsProtected` (90 % 0.001, 9 % 0.045, 1 % blue 0.7: headroom 0.485 EV and the patch's luminance headroom over 4 EV asserted; after Auto the blue channel ends under the clip line (0.9775 with round 3's 0.97 line, now at most 0.965 in the model), no pixel at or above 0.98; the luminance-only measurement of the same scene gives +1.0 and blue ends at 1.40 with 1 % clipped); `blueStaysUnderWhite` (blue 0.3, 0.5, 0.7, 0.9); `clippedBlueIsIgnored` (B = 1.0: the whole result equals the rest of the picture's, Exposure +1.0); `rendererKeepsBlue` (a real image through `AdjustmentRenderer` with Auto's values: blue patch at or under 0.98, within 3 % of the model, no new clipping). **Fails on the luminance-only code**: with `measure(pixels:)` temporarily reading only the luminances, `blueIsProtected`, `blueStaysUnderWhite` and `rendererKeepsBlue` fail (blue ends at 1.40, 1.0, 1.8 in the model and 1.401 in the renderer); reverted |
| AC13 R14 | Done | `nothingToMeasure`, `nothingToMeasureInFiles`; loupe path in the bundle (Round 3). The grid selection of one such photo plus one normal photo: manual check (below). Ruling 17 takes the same nil path when no values pass the check (`nothingPasses`, `nothingPassesThroughTheSeam`) |
| AC14 R1, R15 | Done | `AutoToneVerificationTests` (13 tests; see Round 4): `smallLights`, `smallLightsWithVibrance`, `saturationAndVibrance`, `maskedBrightening` (the real render, counted by the test, within the tolerance; the unverified values beyond it; only Exposure, Highlights and Whites pulled back), `rightModelIsUntouched` (the same values as the model's), `idempotentAfterPullingBack` (R9), the search (`passingValues`, `pullingBack`, `nothingPasses`, `backOffValues`), `cancellation`, `cancellationBetweenRenders` (CancellationError, deterministic: the task cancels itself before the render it is told about), `rendererResidual`. Round 5, on a raw's decodes (C10): `darkRawWithBrightPatches` (counted through `generator.image`, fails on ce4e4cc), `theModelMeasuresItsOwnDecode`, `sharedDecodesAreTheLoupesDecodes`, `libRawDecodesOnce`, `clippedComesFromTheDecodeBeforeAuto`; ruling 17: `nothingPasses`, `nothingPassesThroughTheSeam` |
| AC15 R5, R11 | Done | Round 7: `shadowsGoHalfWay` (a), `noSpillover` (b), `wellExposedGetsNoShadows` (c), `darkSceneShadowsAreModest` (d), `wideRangeShadowsAreModest`; round 8: `shadowsFloor` (e, ruling 20), `shadowsAtTheModelsExposure` (f, ruling 19) |
| AC10 R1 to R5 | Open: manual | The owner's engine-bay CR2 (below); after round 7 also the sunlit photo of O1 |

Also: `rendererAgreesWithTheModel` renders a real image (a deep shadow with a mid-bright and a bright
block) through `AdjustmentRenderer` with the values Auto gives: the share of near-white pixels does not
grow, and the middle of the bright block ends within 3 % of the model. Existing tests that called the
old function were moved to `tone` (`AdjustmentsTests`, `HDRChoiceTests`, `LibRawDecoderTests`,
`RAWDecodeGraphTests`); the old `exposureAimsForMidGrey` test is gone with the math it tested.

Determinism (round 4): the verification tests are single Core Image renders on one machine in a serialized suite, with no clock,
shared state or waits; the search tests are pure functions with a counted closure; the cancellation tests cancel the task from
inside it before the render they test, so scheduling cannot change the outcome. Not run repeatedly: the structural argument. The
margins that depend on the GPU: the model-alone scenes exceed the tolerance by 6.5 times (C7) or 2.4 to 10 times (lights, as the
reviewer measured), and the checked results are 0 to 156 against 245 allowed (Saturation +100 on blue, 156, is the thinnest).

Determinism: the scene tests are pure functions of fixed-seed data (a linear congruential generator,
no clock, no shared state, no waits). The file tests write each JPEG once and measure that file, never
two drawings of one scene, in a serialized suite. Not run repeatedly; that is the structural argument,
not a run count.

## Open question 7 (the PRD's): is the 256 px measurement enough?

For percentiles, yes. 256 × 171 is about 44 000 samples, so the 99.5th percentile rests on 220 pixels
and the 1st on 440; a highlight smaller than half a percent of the included pixels is disregarded on
purpose, as the old Auto disregarded it, and the reduction averages away single hot pixels. Cost is
what it was (one 256 px draft render, sorting 44 000 numbers, a few dozen evaluations of the curves).
The measure also agrees with the renderer where it matters (`rendererAgreesWithTheModel`).

Two limits, one now closed (round 2):

1. **Luminance, not the brightest channel**: closed in round 2 (ruling 10, AC12): the headroom and the
   clipping test read the brightest of R, G, B.
2. **Local Highlights is smoothed**: closed in round 4 (C6). The model reads the renderer's own smoothed
   luminance for the local gain, so the edge pixels of a small bright feature over a dark area, which the
   pixel's own luminance mispredicted by up to 25 %, are modelled to within +1.26 % / -3 % (see C6), and the
   real-render check (ruling 15) covers what remains.

## Judgments made (the PRD leaves them to the engineer; owner or designer may overrule)

- **Half way to mid grey** (`keyFraction`) is the one number that trades R4 (a dark scene stays dark)
  against how much Exposure does on a scene that is a little off: such a scene gets half of today's
  correction. R11 only asks for average scenes. Raising it toward 1 brings back today's Auto and
  loses R4.
- **Highlights and Whites move together** (the same percentage). The PRD asks only that both help.
- **Whites, Highlights and Blacks are never positive**, Shadows never negative: Auto Tone never pushes
  tones up, and Blacks never lifts (it would raise true blacks and fight "stays dark").
- **Blacks on a bright photo**: ruling 9 asks for 0 where the value would change little; by ruling 12 "little"
  is a change under 0.05 EV at the median included tone, which the test's snow scene meets (0.015) and gets 0.
- The engine-bay result on the real photo is unknown (no CR2 here): on the test's dark scene (median 2.6
  stops under grey, a 1 % bright patch at 0.55) it gives Exposure +1.25, Highlights -24, Whites -24,
  Shadows +25 (+49 before ruling 18), Blacks 0, where the old math gave +1.45. Round 7 has the owner's own values and stand-ins.

## Requirements issues (for the product manager)

1. **R13 and AC11 disagreed on the snow scene** (resolved, ruling 12). R13 read the largest change over every
   included tone, which is 0.317 EV for the snow scene's -77 (set by its darkest tail), so Blacks stayed at
   -77. Measured at the median instead: snow 0.015 EV (Blacks 0), flat scene 0.064 EV (-51 stays). The owner
   chose that (option (b)); built as `medianChange`.
2. **R4 and R11** (round 1, resolved by ruling 8, kept for the record): confirmed as built.
3. **AC4's "Blacks below 0"** (round 1, resolved by ruling 11): corrected in the PRD.
4. **Note on AC14 (b), no ruling needed.** AC14 names "a red patch with Saturation +50" as a scene the model alone gets wrong. With C6 and
   `protectLine` 0.965 the reviewer's red (0.45, 0.05, 0.02) is within the tolerance without the check (16 pixels; with the
   old 0.97 line and no smoothing it was 304 to 1600, depending on the build of the model). The test uses a red the model alone does
   get wrong, (0.35, 0.02, 0.0), and AC14's wording holds for it. Which scenes the model alone fails depends on the model's margin, so
   the AC's scenes are examples, and the check is the guarantee. Also for SCOPE at Ship: the check is made on the 256 px copy
   (tiny specular detail may still clip at full resolution), which the PRD already lists.

5. **Note on ruling 18, no ruling needed** (the owner found +51 and +38 fine on the round-7 build). Built as ruled. Two things for the owner's next look, not decided here: (a) the
   new rule's ceiling is about +65 on a scene with Exposure near 0 (see Round 7), so a sunlit photo with deep shade still gets
   something like +45 to +60; if that still looks flat, the levers are requirements, not tuning: the percentile Shadows reads
   (`shadowPercentile`, the 10th), the target (two stops under grey) or the fraction (`keyFraction`, shared with the key by the
   ruling). (b) Shadows depends steeply on how much of the shade sits just above near-black (five stops under grey): shade at 0.006
   counts and gets lifted, at 0.0055 it does not (R3). This was already so before ruling 18, at twice the size.

## Design questions

None. The design was followed as written. The button sits in a 20 pt slot as designed; the debug script's
`buttons` lists the hosted control at 16 pt, as it lists the reset arrows.

## Follow-ups

- The pre-existing rule that any raw the system decodes renders its highlights brighter at Highlights or Exposure just below 0
  than at 0 (`rawDecodeSettings`' extended range; the reviewer's C10 observation) is filed as #346. Not changed here: Auto Tone
  now renders each stack from the decode it gets, whatever that rule is.
- The Exposure slider's drag stores `n × 0.05` (2.3000000000000003), not the decimal a typed value gives, so a dragged and a typed
  Exposure can have different render hashes; filed as #347 (code review C12). Auto Tone writes the typed value's double.
- "Debug script: `click` is not an undo-grouped command" is filed as #345 (a `click` that changes a photo
  crashes the app because `click` is missing from `changing` in `DebugScript`). Not fixed here.
- The "brightest channel" enhancement proposed in round 1 is no longer a follow-up: it is in scope (ruling
  10, AC12) and built.

## README

Nothing for `README.md`: no requirement, build command or layout change (rounds 4 and 5 add internal test files and no command). `docs/SCOPE.md` line 55 says
"Auto Exposure" in the list of grid batch commands, and the Adjust tab's Auto behavior is described
there for the product manager to bring in line at Ship.

## For a person (AC10 and the designer's checks)

- AC13 in the grid: select an almost black (or blown) photo and a normal one, run Auto Tone: only the normal one
  changes; Edit shows "Undo Auto Tone" once and one undo restores it. With only the black photo selected nothing
  changes and Edit offers no new Undo.
- O1 (round 7): checked by the owner on the round-7 build, 2026-12-04: Shadows looks fine on both photos (+51, +38).
- AC10: press Auto Tone on the engine-bay CR2 and check that the figure and the yellow box keep their
  detail, the engine bay still looks like a dark scene, and the photo is better than before. If the
  figure looks flat, the first thing to change is `AutoTone.keyFraction` or the shared Highlights and
  Whites (Judgments above).
- Round 4, the grid: select several photos (one with Saturation or Vibrance at 100 helps) and run Auto Tone; Stop in Activity
  while it measures writes nothing; one Undo restores all. Look at whether the highlights of a photo with strong Saturation
  keep their detail (the check is on a 256 px copy: a tiny specular highlight may still clip).
- Design M1 to M4: the wand next to the Light heading's check box at 280 pt inspector width; the tooltip
  "Auto Tone"; the dimming during a slow raw's measurement; Edit shows "Undo Auto Tone"; Customize
  Toolbar shows "Auto Tone" with the sparkle wand and a toolbar that had the item keeps it.
