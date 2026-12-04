Issue: #344 · Complexity: Routine

# Auto Tone: status

Owner: swift-macos-engineer. Branch `feature/auto-tone`. Spec: the PRD (issue #344's body, approved
2026-12-04) and [`design.md`](design.md).

**State: Done.** Every criterion AC1 to AC9 is built and has a test; AC6 and the undo name are also
checked in the bundle with the debug script; AC10 is the owner's manual check. Nothing is blocked. Two
Requirements issues and no Design questions (below).

## Build and test

| Check | Command | Result |
| --- | --- | --- |
| Baseline before any change | `swift build` | Build complete, no failures |
| New suites | `swift test --filter "AutoTone\|Auto adjustments"` | 17 tests in 2 suites passed |
| Guide, strings, branding | `swift test --filter "HelpBook\|InAppHelp\|Localization\|Branding"` | 60 tests in 4 suites passed |
| Full tests | `swift test` | 1888 tests in 248 suites passed (114 s), on the final sources |
| CI toolchain | `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3` | Build complete (Swift 6.2.4); no warning from the files this branch touches |
| Bundle | `Scripts/build-app.sh` | built and signed; the help book has 53 topics (52 before: the new Auto Tone topic) |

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

## The measurement (summary; the doc comment on `AutoTone` is the full account)

Pixels at or above 0.98 are clipped and ignored (R2); pixels under 0.18/32 (five stops below grey) are
near-black and ignored (R3); fewer than 0.5 % of the picture left means no measurement. Over the rest:

- **Exposure**: the median brought half way to mid grey in stops (so the scene's key is kept, R4; an
  average scene stays put, R11), held where the 99.5th percentile would pass 0.98 unless Highlights and
  Whites at their full strength can keep it (R1: no one-stop allowance), then floored to 0.05 EV, ±4.
- **Highlights and Whites**: the smallest equal fraction, both negative, for which the top percentile,
  taken through the renderer's curves, ends at or under 0.98. Never positive.
- **Shadows**: lift the 10th percentile to two stops under grey, plus whatever part of the key Exposure
  was not allowed; solved with `LocalToneCurve.stops`, which is linear in the slider.
- **Blacks**: never lift; only a flat picture (1st percentile above two stops under grey and not above
  grey) gets them, 0 at the line to -100 at mid grey.

## Acceptance criteria

| AC | Result | Test or check |
| --- | --- | --- |
| AC1 R1, R2 | Done | `AutoToneTests.neverNewlyClips` (dark, average, bright, crowded scenes: near-white share after, through the renderer's curves, is not above before + 0.5 pp); `clippedSkyIsIgnored` (10, 30 and 60 % clipped sky: the result equals the one with the sky cropped out, every value) |
| AC2 R1, R3 | Done | `nearBlackDoesNotDriveExposure` (the PRD's scene: headroom 0.971, Exposure at most 0.996 and the patch at or under 0.98; old math reproduced in the test: mean -9.20 EV, +6.73, held to +5.73, clamped +4; new at least 3 EV lower); `nearBlackShareDoesNotMatter` |
| AC3 R4 | Done | `keepsTheKey` (median after: dark < average < bright; dark above its value before) |
| AC4 R5, R6 | Done | `setsTheToneSliders` (dark: Shadows > 0 and Exposure > 0; crowded: Highlights < 0, Whites <= 0; Highlights, Whites, Blacks never positive); `leavesTheRest` (Contrast and the other modules equal). See Requirements issue 1 on "Blacks below 0" |
| AC5 R7 | Done | `plainSliderValues` (same render hash as the values entered by hand; only the `exposure` and `tone` operations; whole steps in range; `PreviewCacheKey.currentPipelineVersion == 13` pinned). No golden or pipeline change |
| AC6 R8 | Done | `AutoToneFileTests.oneUndoStep` (catalog: one change, undone to the exact earlier stack, redone to the same values). In the bundle, with the debug script, clicking the button (`click`) on a photo with Exposure 2, Contrast 15, Highlights 30 gives Exposure -0.15, Contrast 15, Highlights gone; `print undo` says `'Auto Tone'`; one `undo` restores 2 / 15 / 30; redo is offered as `'Auto Tone'` |
| AC7 R9 | Done | `AutoToneFileTests.idempotent` (the values applied then measured again are equal; hand-set Light values, the group turned off and the stored-stack round trip all measure the same; Contrast changes the result, as it must). Bundle: pressing Auto twice gives the same stack |
| AC8 R10, R11 | Done | `gridAndTabAgree` (the live values and the stack the grid reads, `Adjustments(stack:)`, give identical values, three photos; both call `AutoAdjuster.tone`); `averageSceneStaysClose` (Exposure within 0.3 EV of the old math, the other four within ±20) |
| AC9 R12 | Done | `rawsByEitherDecoder` (the existing synthetic DNG fixtures: `AutoAdjuster.tone` through whichever decoder this Mac gives each, and LibRaw's decode of the same file measured directly; where the system does not read the file the two agree within 0.5 EV). On this Mac the system reads these DNGs, so the LibRaw path is the direct measurement |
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

Two limits, neither fixed here (A4 asked for the 256 px size and R1 names luminance):

1. **Luminance, not the brightest channel.** The clipping test reads Rec. 2020 luminance, as the old
   one did. A saturated color clips in one channel at a luminance well under 0.98 (pure blue at
   luminance 0.06), so a saturated light or sky can still lose a channel when Exposure rises. The
   owner's yellow box (red and green high) is close to its luminance, so it should be fine; a blue
   subject is the risk. Measuring the highest channel instead is a small change to the measurement
   and an enhancement, proposed below.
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
- **Blacks on a bright photo**: a high-key picture whose darkest tone is under mid grey (snow) gets a
  large negative Blacks value (-77 on the test's snow scene); the slider acts on the low tones only, so
  the picture hardly moves, but the number looks big. Say if it should be 0 there.
- The engine-bay result on the real photo is unknown (no CR2 here): on the test's dark scene (median 2.6
  stops under grey, a 1 % bright patch at 0.55) it gives Exposure +1.25, Highlights -23, Whites -23,
  Shadows +49, Blacks 0, where the old math gave +1.45.

## Requirements issues (for the product manager)

1. **AC4's "Blacks below 0 (opening the shadows)".** In the renderer a negative Blacks value deepens
   the blacks and a positive one lifts them, so below 0 does not open anything. AC4 says "Shadows
   above 0 or Blacks below 0", and Shadows above 0 is what the test checks; Blacks is only ever lowered
   (for a flat picture). Wording slip, no requirement change needed.
2. **R4 and R11 pull against each other for a scene that is only a little dark or bright.** Auto Tone
   keeps its key (half the distance to grey) where today's Auto goes all the way; R11 is met for
   an average scene only. Confirm that is what the owner wants for a scene one stop under.

## Design questions

None. The design was followed as written. The button sits in a 20 pt slot as designed; the debug script's
`buttons` lists the hosted control at 16 pt, as it lists the reset arrows.

## Proposed follow-ups (for the main session to file)

- **enhancement**: "Auto Tone: protect the brightest channel, not only luminance". Body: the highlight
  headroom reads luminance; a saturated color (blue lights, sky) clips a channel under luminance 0.98.
  Measure the highest of R, G, B for the headroom (and the model in `AutoTone.rendered`), keeping the
  luminance for the key. From #344's open question 7.
- **bug (tooling)**: "Debug script: `click` is not an undo-grouped command". A `click` that changes a
  photo (any inspector button that registers undo asynchronously, such as Auto Tone) crashes the app
  with SIGSEGV in `LibraryMenuState.init` because `click` is missing from `changing` in `DebugScript`
  (CLAUDE.md names the hazard). Adding it made the same click work here (checked, not committed).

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
