Issue: #344 · Complexity: Routine

# Auto Tone: status

Owner: swift-macos-engineer. Branch `feature/auto-tone`. Spec: the PRD (issue #344's body, approved
2026-12-04) and [`design.md`](design.md).

**State: Blocked on one item.** Round 2 (the PRD's revision of 2026-12-04, rulings 8 to 11) is built and
tested except AC11's snow scene: R13's definition, followed as written, leaves the snow scene at Blacks
-77 (Requirements issue 1). Every other criterion, AC1 to AC9 and AC12, is built and tested; AC6 and the
undo name are also checked in the bundle with the debug script (round 1); AC10 is the owner's manual
check. No Design questions. Done needs the PRD's ruling on that item.

## Build and test

| Check | Command | Result |
| --- | --- | --- |
| Baseline before any change | `swift build` | Build complete, no failures |
| Baseline, round 2 | `swift build` | Build complete, clean tree |
| New suites | `swift test --filter "AutoTone\|Auto Tone\|Auto adjustments"` | 25 tests in 2 suites passed, 2 known issues (AC11's snow scene, below) |
| Guide, strings, branding | `swift test --filter "HelpBook\|InAppHelp\|Localization\|Branding"` | 60 tests in 4 suites passed |
| Full tests | `swift test` | 1896 tests in 248 suites passed (112 s), 2 known issues (the same), on the final sources |
| CI toolchain | `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3` | Build complete (Swift 6.2.4, round 2 sources); no warning or error |
| Bundle | `Scripts/build-app.sh` | built and signed in round 1 (53 topics); not rebuilt in round 2, which changes no resource, string or guide text |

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
- R13: `largestChange(ofBlacks:in:over:)` is the largest change in stops, by the model, that the Blacks
  value makes to any included tone; `proposedBlacks(darkest:)` is the flat-picture value as before.
  Blacks is set only when the change is at least `blacksMinimumChange` (0.05). Blacks is searched after
  Highlights and Whites; those are found with Blacks 0, which can only leave the top slightly lower.

## The measurement (summary; the doc comment on `AutoTone` is the full account)

Pixels whose brightest channel is at or above 0.98 are clipped and ignored (R2); pixels whose luminance
is under 0.18/32 (five stops below grey) are near-black and ignored for the key (R3); fewer than 0.5 % of the picture left means no measurement. Over the rest:

- **Exposure**: the median brought half way to mid grey in stops (so the scene's key is kept, R4; an
  average scene stays put, R11), held where the 99.5th percentile would pass 0.98 unless Highlights and
  Whites at their full strength can keep it (R1: no one-stop allowance), then floored to 0.05 EV, ±4.
- **Highlights and Whites**: the smallest equal fraction, both negative, for which the top percentile,
  taken through the renderer's curves, ends at or under 0.98. Never positive.
- **Shadows**: lift the 10th percentile to two stops under grey, plus whatever part of the key Exposure
  was not allowed; solved with `LocalToneCurve.stops`, which is linear in the slider.
- **Blacks**: never lift; only a flat picture (1st percentile above two stops under grey and not above
  grey) gets them, 0 at the line to -100 at mid grey, and only when that changes some included tone by
  0.05 EV or more (R13).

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
| AC11 R13 | **Blocked in part** (Requirements issue 1) | `blacksNeedAChange` (a scene whose Blacks value would be -4 and changes its darkest tone by under 0.05 EV, change computed by `largestChange`, gets 0; the flat scene's -51 changes tones by 0.20 EV and is set), `blacksNeverRaised` (seven scenes, never above 0), `blacksOnlyForAFlatPicture` (flat below 0; average, dark, high-key 0). `snowGetsNoBlacks` asserts the model's -77 and keeps the two assertions that fail (change under 0.05 EV; Blacks 0) inside `withKnownIssue`: the change is 0.317 EV |
| AC12 R1, R2 | Done | `blueIsProtected` (90 % 0.001, 9 % 0.045, 1 % blue 0.7: headroom 0.485 EV and the patch's luminance headroom over 4 EV asserted; after Auto the blue channel ends at 0.9775, no pixel at or above 0.98; the luminance-only measurement of the same scene gives +1.0 and blue ends at 1.40 with 1 % clipped); `blueStaysUnderWhite` (blue 0.3, 0.5, 0.7, 0.9); `clippedBlueIsIgnored` (B = 1.0: the whole result equals the rest of the picture's, Exposure +1.0); `rendererKeepsBlue` (a real image through `AdjustmentRenderer` with Auto's values: blue patch at or under 0.98, within 3 % of the model, no new clipping). **Fails on the luminance-only code**: with `measure(pixels:)` temporarily reading only the luminances, `blueIsProtected`, `blueStaysUnderWhite` and `rendererKeepsBlue` fail (blue ends at 1.40, 1.0, 1.8 in the model and 1.401 in the renderer); reverted |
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

Two limits, one now closed:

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
- **Blacks on a bright photo**: ruling 9 asks for 0 where the value would change little. See Requirements
  issue 1: by R13's definition as written the test's snow scene still gets -77.
- The engine-bay result on the real photo is unknown (no CR2 here): on the test's dark scene (median 2.6
  stops under grey, a 1 % bright patch at 0.55) it gives (round 2 values: see the tests) about Exposure +1.25, Highlights -23, Whites -23,
  Shadows +49, Blacks 0, where the old math gave +1.45.

## Requirements issues (for the product manager)

1. **R13 and AC11 disagree on the snow scene (blocking AC11).** R13 reads "the largest change it makes
   to any included tone"; AC11 expects Blacks 0 on the snow scene (`AutoToneTests.bright`, the scene
   that asked for -77) with that change under 0.05 EV. Measured with `AutoTone.rendered`, the -77 changes
   the snow scene's included tones by up to **0.317 EV**, so R13 as written keeps -77 there and AC11's
   first sentence cannot hold. The cause is the maximum: it is set by the darkest tail of the scene
   (one tone in 20 000), where the slider's reach is largest. In stops, for Blacks -77 on that scene:
   median tone 0.015, 10th percentile 0.054, 1st percentile 0.118, maximum 0.317; on the flat scene
   (Blacks -51, which should stay): median 0.064, 10th 0.099, 1st 0.136, maximum 0.196. No scene can
   satisfy both "darkest included tones above mid grey" and "the model asked for -77": Blacks is only
   proposed when the 1st percentile after Exposure is at or under mid grey, and then the slider moves
   the tones around it by 0.09 EV or more at -100 and by more than 0.05 EV for any value of about -20 or
   lower, so R13 as defined only ever zeroes values of a few points (the test scene with -4).
   Options: (a) keep R13 as written: snow keeps -77 (ruling 9's intent is not met; AC11 and its test
   change); (b) read the change at the median included tone instead of the maximum: snow 0.015 -> 0,
   flat 0.064 -> -51, a change in `largestChange` and its call (one line, a day's test edit);
   (c) read it at the 10th percentile: snow 0.054, so snow is not zeroed; no help. **Recommendation: (b)**,
   it separates the two scenes the owner has in mind, and "the picture hardly moves" is about typical
   tones, not one pixel in 20 000. Until ruled, the code follows R13 as written and the two failing
   assertions of `snowGetsNoBlacks` sit inside `withKnownIssue`, so the suite is green and any change
   that makes them pass reports itself.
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

- AC10: press Auto Tone on the engine-bay CR2 and check that the figure and the yellow box keep their
  detail, the engine bay still looks like a dark scene, and the photo is better than before. If the
  figure looks flat, the first thing to change is `AutoTone.keyFraction` or the shared Highlights and
  Whites (Judgments above).
- Design M1 to M4: the wand next to the Light heading's check box at 280 pt inspector width; the tooltip
  "Auto Tone"; the dimming during a slow raw's measurement; Edit shows "Undo Auto Tone"; Customize
  Toolbar shows "Auto Tone" with the sparkle wand and a toolbar that had the item keeps it.
