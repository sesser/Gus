Issue: #344 · Complexity: Routine

# Auto Tone: status

Owner: swift-macos-engineer. Branch `feature/auto-tone`. Spec: the PRD (issue #344's body, approved
2026-12-04) and [`design.md`](design.md).

**State: Done.** Every criterion AC1 to AC9 and AC11 to AC13 is built and has a test; AC6 and the undo
name are also checked in the bundle with the debug script (round 1); AC13's loupe path was checked in the
bundle too (below); AC10 is the owner's manual check. Rounds 2 and 3 (rulings 8 to 14, code review C1 to
C5, design review F1, F2) are built. Nothing is blocked. No Design questions, no open Requirements issues.

## Build and test

| Check | Command | Result |
| --- | --- | --- |
| Baseline before any change | `swift build` | Build complete, no failures |
| Baseline, round 2 | `swift build` | Build complete, clean tree |
| New suites | `swift test --filter "AutoTone\|Auto Tone"` | 33 tests in 2 suites passed (after the review fixes) |
| Guide, strings, branding | `swift test --filter "HelpBook\|InAppHelp\|Localization\|Branding"` | 60 tests in 4 suites passed |
| Full tests | `swift test` | 1904 tests in 248 suites passed (115 s), on the final sources (after the review fixes) |
| CI toolchain | `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3` | Build complete (Swift 6.2.4, final sources after the review fixes); no warning or error |
| Bundle | `Scripts/build-app.sh` | rebuilt and signed after the review fixes (53 topics; the guide gained one sentence, no string) |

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

**Ruling 14** (R1 and R2 are guaranteed only for photos without Dehaze, Clarity, a look-up table, Color Mixer or Color Grading,
best-effort otherwise): no code change; every test here and the renderer tests use stacks without those, and the model does not
claim more. Contrast and the point curves are modelled exactly (C2). Recorded here for the product manager (SCOPE).

## The measurement (summary; the doc comment on `AutoTone` is the full account)

Pixels whose brightest channel is at or above 0.98 are clipped and ignored (R2); pixels whose luminance
is under 0.18/32 (five stops below grey) are near-black and ignored for the key (R3); nothing to measure (fewer than 0.5 %
of the picture left) gives no values and no change (R14); fewer than 0.5 % of the picture left means no measurement. Over the rest:

- Highlight protection checks every pixel: it keeps each under 0.97 (a percent under the clip line), through the
  renderer's table including the photo's own Contrast and curves.
- **Exposure**: the median brought half way to mid grey in stops (so the scene's key is kept, R4; an
  average scene stays put, R11), held where the 99.5th percentile would pass 0.98 unless Highlights and
  Whites at their full strength can keep it (R1: no one-stop allowance), then floored to 0.05 EV, ±4.
- **Highlights and Whites**: the smallest equal fraction, both negative, for which the top percentile,
  taken through the renderer's curves, ends at or under 0.98. Never positive.
- **Shadows**: lift the 10th percentile to two stops under grey, plus whatever part of the key Exposure
  was not allowed; solved with `LocalToneCurve.stops`, which is linear in the slider.
- **Blacks**: never lift; only a flat picture (1st percentile above two stops under grey and not above
  grey) gets them, 0 at the line to -100 at mid grey, and only when that changes the median included tone
  by 0.05 EV or more (R13).

## Acceptance criteria

| AC | Result | Test or check |
| --- | --- | --- |
| AC1 R1, R2 | Done | `AutoToneTests.neverNewlyClips` (dark, average, bright, crowded scenes: near-white share after, through the renderer's curves, is not above before + 0.5 pp; neutral pixels, so brightest channel = luminance; the coloured case is AC12); `clippedSkyIsIgnored` (10, 30 and 60 % clipped sky: the result equals the one with the sky cropped out, every value) |
| AC2 R1, R3 | Done | `nearBlackDoesNotDriveExposure` (the PRD's scene: headroom 0.971, Exposure at most 0.996 and the patch at or under 0.98; old math reproduced in the test: mean -9.20 EV, +6.73, held to +5.73, clamped +4; new at least 3 EV lower); `nearBlackShareDoesNotMatter` |
| AC3 R4 | Done | `keepsTheKey` (median after: dark < average < bright; dark above its value before) |
| AC4 R5, R6 | Done | `setsTheToneSliders` (dark: Shadows > 0 and Exposure > 0; crowded: Highlights < 0, Whites <= 0; Highlights, Whites, Blacks never positive); `leavesTheRest` (Contrast and the other modules equal). Wording corrected by ruling 11 (Shadows above 0, Blacks never raised): `setsTheToneSliders` asserts Shadows and Exposure above 0 for dark, Highlights below 0 for crowded, and Blacks at most 0 for every scene |
| AC5 R7 | Done | `plainSliderValues` (same render hash as the values entered by hand; only the `exposure` and `tone` operations; whole steps in range; `PreviewCacheKey.currentPipelineVersion == 13` pinned). No golden or pipeline change |
| AC6 R8 | Done | `AutoToneFileTests.oneUndoStep` (catalog: one change, undone to the exact earlier stack, redone to the same values). In the bundle, with the debug script, clicking the button (`click`) on a photo with Exposure 2, Contrast 15, Highlights 30 gives Exposure -0.15, Contrast 15, Highlights gone; `print undo` says `'Auto Tone'`; one `undo` restores 2 / 15 / 30; redo is offered as `'Auto Tone'` |
| AC7 R9 | Done | `AutoToneFileTests.idempotent` (the values applied then measured again are equal; hand-set Light values, the group turned off and the stored-stack round trip all measure the same; Contrast changes the result, as it must). Bundle: pressing Auto twice gives the same stack |
| AC8 R10, R11 | Done | `gridAndTabAgree` (the live values and the stack the grid reads, `Adjustments(stack:)`, give identical values, three photos; both call `AutoAdjuster.tone`); `averageSceneStaysClose` (the average scene only: Exposure within 0.3 EV of the old math, the other four within ±20); `oneStopUnderGetsHalf` (R4: a scene one stop under gets Exposure +0.5 ±0.1, not the old +1, and is not compared with the old math) |
| AC9 R12 | Done | `rawsByEitherDecoder` (the existing synthetic DNG fixtures: `AutoAdjuster.tone` through whichever decoder this Mac gives each, and LibRaw's decode of the same file measured directly; where the system does not read the file the two agree within 0.5 EV). On this Mac the system reads these DNGs, so the LibRaw path is the direct measurement |
| AC11 R13 | Done | `snowGetsNoBlacks` (the model's -77 is what the rule would set; its change at the median included tone is 0.015 EV, under 0.05; Auto's Blacks is 0), `blacksNeedAChange` (a scene whose value would be -4 changes its median tone by under 0.05 EV and gets 0; the flat scene's -51 changes its median by 0.064 EV and is set), `blacksNeverRaised` (seven scenes, never above 0), `blacksOnlyForAFlatPicture` (flat below 0; average, dark, high-key 0) |
| AC12 R1, R2 | Done | `blueIsProtected` (90 % 0.001, 9 % 0.045, 1 % blue 0.7: headroom 0.485 EV and the patch's luminance headroom over 4 EV asserted; after Auto the blue channel ends at 0.9775, no pixel at or above 0.98; the luminance-only measurement of the same scene gives +1.0 and blue ends at 1.40 with 1 % clipped); `blueStaysUnderWhite` (blue 0.3, 0.5, 0.7, 0.9); `clippedBlueIsIgnored` (B = 1.0: the whole result equals the rest of the picture's, Exposure +1.0); `rendererKeepsBlue` (a real image through `AdjustmentRenderer` with Auto's values: blue patch at or under 0.98, within 3 % of the model, no new clipping). **Fails on the luminance-only code**: with `measure(pixels:)` temporarily reading only the luminances, `blueIsProtected`, `blueStaysUnderWhite` and `rendererKeepsBlue` fail (blue ends at 1.40, 1.0, 1.8 in the model and 1.401 in the renderer); reverted |
| AC13 R14 | Done | `nothingToMeasure`, `nothingToMeasureInFiles`; loupe path in the bundle (Round 3). The grid selection of one such photo plus one normal photo: manual check (below) |
| AC10 R1 to R5 | Open: manual | The owner's engine-bay CR2 (below) |

Also: `rendererAgreesWithTheModel` renders a real image (a deep shadow with a mid-bright and a bright
block) through `AdjustmentRenderer` with the values Auto gives: the share of near-white pixels does not
grow, and the middle of the bright block ends within 3 % of the model. Existing tests that called the
old function were moved to `tone` (`AdjustmentsTests`, `HDRChoiceTests`, `LibRawDecoderTests`,
`RAWDecodeGraphTests`); the old `exposureAimsForMidGrey` test is gone with the math it tested.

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
2. **Local Highlights is smoothed.** Negative Highlights is the renderer's local tone curve, which
   reads a smoothed luminance, so the pixels at the edge of a small bright patch next to deep shadow
   get a little less recovery than the model says (about 0.15 EV in the rendered test, edge pixels
   only; the patch's middle is within 1 %). Whites, which is per pixel, is shared with it for that
   reason. The share test stays inside the 0.5 pp tolerance.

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
  stops under grey, a 1 % bright patch at 0.55) it gives (round 2 values: see the tests) about Exposure +1.25, Highlights -23, Whites -23,
  Shadows +49, Blacks 0, where the old math gave +1.45.

## Requirements issues (for the product manager)

1. **R13 and AC11 disagreed on the snow scene** (resolved, ruling 12). R13 read the largest change over every
   included tone, which is 0.317 EV for the snow scene's -77 (set by its darkest tail), so Blacks stayed at
   -77. Measured at the median instead: snow 0.015 EV (Blacks 0), flat scene 0.064 EV (-51 stays). The owner
   chose that (option (b)); built as `medianChange`.
2. **R4 and R11** (round 1, resolved by ruling 8, kept for the record): confirmed as built.
3. **AC4's "Blacks below 0"** (round 1, resolved by ruling 11): corrected in the PRD.

## Design questions

None. The design was followed as written. The button sits in a 20 pt slot as designed; the debug script's
`buttons` lists the hosted control at 16 pt, as it lists the reset arrows.

## Follow-ups

- "Debug script: `click` is not an undo-grouped command" is filed as #345 (a `click` that changes a photo
  crashes the app because `click` is missing from `changing` in `DebugScript`). Not fixed here.
- The "brightest channel" enhancement proposed in round 1 is no longer a follow-up: it is in scope (ruling
  10, AC12) and built.

## README

Nothing for `README.md`: no requirement, build command or layout change. `docs/SCOPE.md` line 55 says
"Auto Exposure" in the list of grid batch commands, and the Adjust tab's Auto behavior is described
there for the product manager to bring in line at Ship.

## For a person (AC10 and the designer's checks)

- AC13 in the grid: select an almost black (or blown) photo and a normal one, run Auto Tone: only the normal one
  changes; Edit shows "Undo Auto Tone" once and one undo restores it. With only the black photo selected nothing
  changes and Edit offers no new Undo.
- AC10: press Auto Tone on the engine-bay CR2 and check that the figure and the yellow box keep their
  detail, the engine bay still looks like a dark scene, and the photo is better than before. If the
  figure looks flat, the first thing to change is `AutoTone.keyFraction` or the shared Highlights and
  Whites (Judgments above).
- Design M1 to M4: the wand next to the Light heading's check box at 280 pt inspector width; the tooltip
  "Auto Tone"; the dimming during a slow raw's measurement; Edit shows "Undo Auto Tone"; Customize
  Toolbar shows "Auto Tone" with the sparkle wand and a toolbar that had the item keeps it.
