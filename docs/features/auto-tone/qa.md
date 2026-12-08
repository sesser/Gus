# Auto Tone: QA

Owner: qa-tester. Date: 2026-12-04. Step 4 of `docs/WORKFLOW.md`.
Tested: `feature/auto-tone` at d8a37b0 (the code and tests are final there; HEAD 439abc6 adds only a paragraph to
`code-review.md`, checked with `git diff --stat d8a37b0 HEAD`), on a Mac16,8 (Apple silicon), macOS 27.2.1 (26B131),
macOS 27.2 SDK. Issue #344, Complexity Hard. Model: claude-sonnet-5-5.
Latest rerun (see Follow-up, "Rerun 2026-12-04, round 8"): `a312475`, whose `Sources/` are those of d7d6c3f (rulings 18
to 20); the tables below are from the first run and several Shadows values and hashes in them are superseded there.

## Verdict

Passes: all 13 criteria that a machine can check pass by test (and by the debug script on the bundle where the
loupe or grid shows them), and none fails. Two small findings go to the engineer (Q1: Auto writes Exposure as
`n × 0.05`, so 2.3 EV is stored as 2.3000000000000003 and hand-entering the same values gives another render
hash, which AC5's test cannot see; Q2: AC3's test passes with the old full-key correction). AC10 (the owner's
engine-bay CR2) and the designer's on-screen checks stay open for a person (P1 to P8).

**Update, round 8 (2026-12-04):** still passes. Ruling 18 (Shadows half way, no spillover) and rulings 19 and 20 are
covered by AC15 (a) to (f), all by test (each fails under its own mutation) and the Shadows values by script on the
bundle. Q1 and Q2 were fixed earlier; Q3 is closed by ruling 18 and the owner's re-check. P1 and the Shadows part of P3 were
checked by the owner (status.md, Round 7 follow-up); P2, P4 to P7 and the saturated-colour part of P3 stay open.

## Acceptance criteria

All test names are in `Tests/PhotoCoreTests` (`AutoToneTests` suite "Auto Tone", `AutoToneFileTests` suite "Auto Tone
on files", `AutoToneVerificationTests` suite "Auto Tone verification", `AutoToneRawDecodeTests` suite "Auto Tone on a
raw's decodes"). Scripts S1 to S8 are under Scripts below. "Mutation" is a run in a scratch clone of the branch outside
the checkout (see Mutations): the test named fails when the behavior is broken.

| AC | How | Evidence | Result |
| --- | --- | --- | --- |
| AC1 (R1, R2): no new near-white; a clipped sky does not darken the rest | Test, Script | `neverNewlyClips`, `clippedSkyIsIgnored`, `blueBesideALampModel`, `redSignBesideALamp`; mutation M4 (protect line removed) fails 10 tests. S2: on the engine scene the figure goes 223 to 241 and the box 215 to 252 (of 255, in the snapshot), nothing at 255 | Pass |
| AC2 (R1, R3): near-black does not set the key; Exposure at most 0.971 + 0.025 on the PRD's scene | Test, Script | `nearBlackDoesNotDriveExposure` (reproduces the old math: +6.73, held to +5.73, clamped +4), `nearBlackShareDoesNotMatter`. S2: the engine scene (90 % near-black) gets Exposure +2.3 with Highlights and Whites -73, not +4 | Pass |
| AC3 (R4): median orders dark < average < bright; dark rises | Test, Script | `keepsTheKey`, `oneStopUnderGetsHalf` (R4's half-way: Exposure +0.5 on a scene one stop under). `keepsTheKey` passes with the half-way rule removed (mutation M2), so only `oneStopUnderGetsHalf` pins R4: Q2. S2: engine background 9 to 44 of 255, still the darkest picture of the set | Pass (Q2 fixed, see Follow-up) |
| AC4 (R5, R6): Shadows and Exposure above 0 on dark; Highlights below 0 when crowded; Blacks never raised; Contrast and the rest untouched | Test, Script | `setsTheToneSliders`, `leavesTheRest`, `blacksNeverRaised`. S2: engine Exposure +2.3, Highlights -73, Shadows +42, Whites -73, no Blacks; S5: hand-set Contrast 15 and Saturation 100 are still there after Auto | Pass |
| AC5 (R7): plain slider values, same render hash as the same values by hand; no new operation, no pipeline bump | Test, Script | `plainSliderValues` (pins `currentPipelineVersion == 13`). S2: the stack holds only the `exposure` and `tone` operations. S9: the same values typed by hand give another hash (88c7b32e3c78 against 5d7608c8e8e7), because of Q1; the test hands Auto's own Double to the hand-built stack, so it cannot fail on this | Pass (Q1 fixed, see Follow-up: the bundle now gives 88c7b32e3c78 both ways) |
| AC6 (R8): one undo step named "Auto Tone", undone exactly, redone | Test, Script | `oneUndoStep`. S5: `undo 'Auto Tone'`; one undo gives back hash 0b064bda7473 (Exposure 2, Contrast 15, Highlights 30), redo gives hash 38a661f27e8b again; with the Light group off first, one undo gives back the off state. Names: S1 `buttons` lists `'Auto Tone'`; the grid's context menu lists `Auto Tone` before `Reset All Adjustments` | Pass |
| AC7 (R9): pressing twice gives the same values | Test, Script | `idempotent`, `idempotentAfterPullingBack`. S3: second press gives the same hash on eight photos (the loupe path) and adds no undo step; S4: Saturation 100 and Vibrance 100 pulled back to -99 and pressed twice, same hash; hand-set Exposure 2, Highlights 30, Shadows -20 give the same result as a clean photo (hash 5d7608c8e8e7) | Pass |
| AC8 (R10, R11): grid and tab give identical values; an average scene stays near today's | Test, Script | `gridAndTabAgree`, `averageSceneStaysClose`, `oneStopUnderGetsHalf`. S6: `contextmenu cell 0 Auto Tone` over a ten-photo selection gives the loupe's hashes on engine, snow, bench (DNG), bench1, saturated and average. R11 on a wide-range scene: see Q3 | Pass (Q3 resolved, ruling 18) |
| AC9 (R12): a raw by either decoder | Test, Script | `rawsByEitherDecoder`, `rawOnlyLibRawDecodes` (both ran, none skipped, on this Mac). S3: the `photobench` DNG measures (Exposure -0.55), saved, pressed twice, same hash | Pass |
| AC10 (R1 to R5): the engine-bay CR2 | Person | P1 | Pass (checked by the owner, status.md "Round 7 follow-up"; not seen by QA) |
| AC11 (R13): Blacks 0 on a snow scene, set on a flat one, never above 0 | Test, Script | `snowGetsNoBlacks`, `blacksNeedAChange`, `blacksNeverRaised`, `blacksOnlyForAFlatPicture`; mutation M3 (threshold 0) fails the first two. S3: the snow photo gets Exposure -1.05 and no Blacks; a flat grey card gets Blacks -93 | Pass |
| AC12 (R1, R2): saturated blue and the brightest channel | Test, Script | `blueIsProtected`, `blueStaysUnderWhite`, `clippedBlueIsIgnored`, `rendererKeepsBlue`; mutation M4 fails them. S3: the saturated photo (blue 0,0,215 and red 225,20,10 patches) gets Exposure +0.85 with Highlights and Whites -97; see the note under S3 on what a snapshot shows | Pass |
| AC13 (R14): nothing to measure changes nothing and adds no undo step | Test, Script | `nothingToMeasure`, `nothingToMeasureInFiles`. S7 (loupe): an all-black and an all-white photo with hand-set Exposure -2, Highlights 30 keep the same hash and values; after the press one undo gives back `'Debug highlights'`, not Auto Tone. S6 (grid): a selection of all ten photos changes the eight normal ones and leaves black and blown without operations; one undo restores all; one selected black photo, or one blown, gives no undo step | Pass |
| AC14 (R1, R15): the real render holds where the model alone does not; nothing passes means nothing changes | Test, Script | `smallLights`, `smallLightsWithVibrance`, `saturationAndVibrance`, `maskedBrightening`, `rightModelIsUntouched`, `nothingPasses`, `nothingPassesThroughTheSeam`, `cancellation`, `cancellationBetweenRenders`, `darkRawWithBrightPatches`, `theModelMeasuresItsOwnDecode`, `sharedDecodesAreTheLoupesDecodes`, `libRawDecodesOnce`; mutation M1 (check off) fails seven of them with 29 issues. S4: Saturation 100 and Vibrance 100 on the saturated photo give Highlights and Whites -99 (the model alone: -97) and a render with 0.12 % newly clipped in Display P3 (see S4) | Pass |
| AC15 (R5, R11, rulings 18 to 20): Shadows | Test, Script | (a) `shadowsGoHalfWay` (0.5, 1, 1.5, 2 stops under the line: lift = D/2 within one step; the unhalved value is twice it). (b) `noSpillover` (held-back and whole-key scenes with the same shade tone get the same Shadows). (c) `wellExposedGetsNoShadows`. (d) `darkSceneShadowsAreModest` (+49 under the old rule, less now, never past the line) and `wideRangeShadowsAreModest`. (e) `shadowsFloor` (0, 0.05, 0.09, 0.0999 stops under the line: 0; 0.11, 0.15: above 0). (f) `shadowsAtTheModelsExposure` (`Auto Tone verification`: the check lowers Exposure, Shadows stays the model's). Mutations M5 (no halving: (a), (b), (d), (e), wide-range fail, 16 issues), M6 (floor `wanted > 0`: (e) fails for 0.05, 0.09, 0.0999), M7 (Shadows scaled with the lowered Exposure: (f) and the back-off search test fail). Script S3/S6 rerun: engine Shadows 21 (was 42), spread 34 (was 68), saturated 17 (was 48); average, snow, bluelit, bench1, bench unchanged | Pass |

Requirements without their own AC, checked in the bundle:

| Requirement | How | Evidence | Result |
| --- | --- | --- | --- |
| R8 the Adjust tab button is a wand icon named "Auto Tone" | Script | S1: the Light group's button is `'Auto Tone'`, 16 pt wide, at x 679 (the check box column starts at 703); the debug name comes from the accessibility label | Pass (look: P4) |
| R8 the Adjust menu item | Script | S1 `menuitems Auto`: `Adjust/Auto Tone` exists (disabled, as every item is without a key window) | Pass (state: P5) |
| Pressing with the Light group off turns it on | Script | S5: values written with the group on, one undo gives back the off state | Pass |
| Stop writes nothing (R10) | Test, Person | `cancellation`, `cancellationBetweenRenders` (the measurement); the script cannot press Stop, since a scripted batch command waits for the batch | Test only; P2 |

## Findings

**Q1 (Should, small): Auto writes Exposure as `n × 0.05`, which is not the decimal the slider shows.**
Steps: scratch library with the engine photo; `adjust auto tone; print adjustments` gives `"ev":2.3000000000000003`
(the 0.15 step gives 0.15000000000000002; 60 of the 161 steps from -4 to +4 differ from the decimal). In a fresh
library `adjust exposure 2.3; adjust highlights -73; adjust shadows 42; adjust whites -73; print adjustments` gives
hash 88c7b32e3c78 and Auto's identical-looking values give 5d7608c8e8e7.
Expected: AC5 and R7, "the same stack and render hash as the same values by hand", and what the old Auto wrote
(`(ev * 20).rounded() / 20`, which gives 2.3).
Actual: a stack no hand entry can produce. No pixel differs (one ulp), but the preview cache key and a saved
preset or copied adjustment carry the long number.
Cause: `AutoTone.rounded` and `roundedDown` (`AutoTone.swift:480, 482`) multiply by `exposureStep` (0.05).
Why the test misses it: `plainSliderValues` builds the hand stack from `tone.exposure` itself.
Fix: round by dividing by 20 (or format to two decimals), and have the test compare against decimal literals, for
example Exposure 2.3 entered by hand. Any code change goes back to code-reviewer (second pass) and to me.

**Q2 (Nit, test strength): `keepsTheKey` (AC3) passes with today's full key correction.** With `keyFraction` set to 1.0
only `oneStopUnderGetsHalf`, `setsTheToneSliders`, `blueIsProtected`, `snowGetsNoBlacks` and `blacksOnlyForAFlatPicture`
fail (M2); `keepsTheKey` stays green, because the dark scene's bright patch caps Exposure anyway and the bright
scene is brighter than the average one under any key rule. R4 is pinned by `oneStopUnderGetsHalf`, so the behavior is
tested, but AC3's own test cannot fail without it. Suggested: a dark scene with no bright patch (median 0.03), whose
median after Auto must stay below an average scene's and below what full correction would give.

**Q3 (Note for the owner, not a defect). Resolved: the owner found the Shadows too strong at sign-off (O1), ruling 18 halved it, and the owner re-checked it on their real photos (truck +51, engine bay +38) and says it looks fine (status.md, Round 7 follow-up). Original text: R11's "other sliders stay small" is tested only on a one-stop-spread scene.**
`averageSceneStaysClose` uses a scene with a spread of one stop. A ramp from sRGB 20 to 216 (about 6.6 stops, median
at mid grey) gets Exposure -0.05 and Shadows +68, because Shadows lifts the 10th percentile to two stops under grey (the
design, R5); a flat grey card gets Blacks -93 (R13's flat picture). Both follow the rules as written. Whether +68
Shadows on an ordinary, wide-range photo is "small" is a judgment on a real photo: P3 asks the owner to look.
(Rerun: the ramp now gets Shadows +34, the engine scene +21.)

Not findings, recorded so nobody chases them:

- A saturated blue the model protects at 0.965 in the linear working space shows as 253 to 255 of 255 once encoded:
  the working-space line is linear (`protectLine` 0.965, clip line 0.98), and linear 0.965 encodes to about 0.99. A
  ColorSync conversion shows it: Rec. 2020 linear blue 0.9 encodes to 255 in sRGB and 245 in Display P3; 0.965 to 255
  and 253. So an sRGB snapshot of a saturated blue reads 255 although the check passed. R1 and A2 define the line in
  the working space, as the old Auto's check did.
- `print undo` after a press that changed nothing shows an empty name: it is the script's own empty undo group for
  the `adjust` command (`CLAUDE.md`'s note on `changing`); one `undo` pops it. The real undo menu is shown by the
  `undo` that follows in S7.
- `print adjustments` generates fresh operation ids on every call, so ids differ between prints of the same stack.

Design questions: none. Requirements issues: none (Q3 may become one if the owner finds the Shadows too strong).

## Scripts

Every launch is the scratch copy of the bundle, with `--library-root` on the scratch library, and every script ends
with `quit`. Setup:

```
Scripts/build-app.sh
APP=$SCRATCH/Gus.app
cp -R build/Gus.app $APP
plutil -replace CFBundleIdentifier -string me.sesser.gus.debugtest $APP/Contents/Info.plist
codesign --force --deep --sign - $APP
$APP/Contents/MacOS/Gus --library-root $LIB --debug-script "<script>"
```

The scratch library is ten 1200 x 800 JPEG scenes made for this run (sRGB, quality 0.98, plus a `photobench generate --jpeg 3 --dng 1
--heic 0 --jpeg-size 1200x800` JPEG and DNG), imported with `addfolder` into a new empty `$LIB` for each series (S0). Scenes, as
sRGB values, 8-bit, with 0 to 3 of noise added where "+n":

| Name | Picture |
| --- | --- |
| engine | background 6 to 20 (a ramp) +n; a figure 225,220,210 at x 500 to 540, y 300 to 420; a box 215,180,30 at x 560 to 620, y 380 to 430 |
| spread | grey ramp 20 to 216 across the width +n (median about mid grey, about 6.6 stops) |
| average | grey ramp 112 to 124 +n (a flat card) |
| snow | grey ramp 215 to 240 +n |
| black, blown | all 0, all 255 |
| saturated | background 30 to 50 +n; blue 0,0,215 at x 300 to 500, y 300 to 420; red 225,20,10 at x 700 to 860, y 300 to 420 |
| bluelit | background (v/3, v/2, v) with v 10 to 22; a patch 30,60,235 at x 500 to 700, y 300 to 500 |
| bench1, bench | `photobench` JPEG and DNG |

**S0, import (new `$LIB` each time)**
`wait 2; addfolder $SCRATCH/import; waitimport; wait 1; print items; quit`
Showed `Imported: 10`, items `bench1 bench average black blown engine saturated snow bluelit spread`.

**S1, the button and the menus** (`focus engine; loupe; tab adjust`)
`wait 2; focus engine; loupe; wait 3; tab adjust; wait 1; buttons; menuitems Auto; quit`
Showed `button 'Auto Tone' at 679,936 width 16 Button` beside `Reset Light` at 721 and the heading `As Shot` pop-up above it;
`menu Adjust/Auto Tone disabled` (no key window). `contextmenu cell 0` in the grid lists `Copy Adjustments…`, `Auto Tone`,
`Reset All Adjustments`, `Rotate Left` in that order. `toolbar add auto` inserted nothing in the scripted window, so the
toolbar item is P6.

**S2, the engine scene before and after, with snapshots**
`wait 2; focus engine; loupe; wait 3; tab adjust; snapshot $SHOTS/engine-before.png; adjust auto tone; wait 2; print adjustments; snapshot $SHOTS/engine-after.png; print undo; quit`
Showed `exposure ev=2.3`, `tone highlights=-73 shadows=42 whites=-73` and `undo 'Auto Tone'`. Both snapshots looked at:
the background goes from near-black to dark grey (9 to 44 of 255), the picture still reads as a dark scene, the figure
(223,221,207 to 241,237,225) and the box (215,180,30 to 252,216,58) are brighter with their shape and no channel at
255. The glass panes are blank in the snapshots, as `CLAUDE.md` says.

**S3, every scene once, then again** (a new `$LIB` for each scene)
`wait 2; focus <name>; loupe; wait 3; tab adjust; print adjustments; adjust auto tone; wait 1; print adjustments; print undo; adjust auto tone; wait 1; print adjustments; print undo; quit`

| Photo | Values after the first press | Hash, both presses | Undo after the second press |
| --- | --- | --- | --- |
| engine | Exposure 2.3, Highlights -73, Shadows 42, Whites -73 | 5d7608c8e8e7 both | no new step |
| spread | Exposure -0.05, Shadows 68 | 1babab935a76 both | no new step |
| average (flat) | Exposure -0.05, Blacks -93 | b10ba97c71d7 both | no new step |
| snow | Exposure -1.05 | b659db2ed3d0 both | no new step |
| saturated | Exposure 0.85, Highlights -97, Shadows 48, Whites -97 | a702b15d2d87 both | no new step |
| bluelit | Exposure 0.45, Highlights -21, Whites -21 | dd33e302609d both | no new step |
| bench1 (JPEG) | Exposure -0.25 | 10a46ebd82aa both | no new step |
| bench (DNG) | Exposure -0.55 | 770f4612feeb both | no new step |

After the first press `print undo` said `'Auto Tone'` on every photo. Snapshots of saturated and bluelit before and after
were measured: the saturated photo's background goes 32 to 58, its blue patch 217 to 255 and red 223 to 241 in the sRGB
snapshot; the blue reads 255 for the encoding reason in the Not findings list, and the working-space check is the
engineer's tests'. A person checks the look (P3).

**S4, Saturation and Vibrance** (R15)
`wait 2; focus saturated; loupe; wait 3; tab adjust; adjust saturation 100; adjust vibrance 100; wait 1; print adjustments; adjust auto tone; wait 1; print adjustments; print undo; adjust auto tone; wait 1; print adjustments; quit`
Showed Saturation 100 and Vibrance 100 kept, Exposure 0.85, Highlights -99, Shadows 34, Whites -99, `undo 'Auto Tone'`,
and the same hash (8f2036e460d4) after the second press. An independent count, outside the app: `photocli render --color-space
displayP3 --set …` of the scene with the stack before and after, pixels with any channel at or above 0.98 in the 16-bit
output: before Auto 42 008 (4.38 %, the saturation itself), after 43 192, newly 1 184 (0.12 %); with the model's own
values (-97, 48, -97) 1 191. The engine scene with Auto's values newly clips 3 318 pixels (0.35 %) at that
encoded line, which is stricter than the linear working-space line; the old Auto's +2.6 EV alone gives 7 800 (0.81 %).
All under the 0.5 % allowance.

**S5, undo restores exactly, hand-set values, the Light group off**
`wait 2; focus engine; loupe; wait 3; tab adjust; adjust exposure 2; adjust contrast 15; adjust highlights 30; wait 1; print adjustments; adjust auto tone; wait 1; print adjustments; undo; wait 1; print adjustments; print undo; redo; wait 1; print adjustments; print undo; quit`
Showed 0b064bda7473 (2 / Contrast 15 / Highlights 30), after Auto 38a661f27e8b (Exposure 2.3, Contrast 15, Highlights -74,
Shadows 42, Whites -74), after undo 0b064bda7473 with `undo 'Debug highlights' redo 'Auto Tone'`, after redo 38a661f27e8b.
Without Contrast: `adjust exposure 2; adjust highlights 30; adjust shadows -20; adjust auto tone` gives 5d7608c8e8e7, the
clean photo's hash. With `adjust exposure 1; adjust highlights 20; adjust off light` first, Auto gives 5d7608c8e8e7 with the
group on, and one `undo` gives back `exposure(off) 1, tone(off) highlights 20`.

**S6, the grid** (a new `$LIB`, all ten photos)
`wait 2; grid; selectall; print selection; contextmenu cell 0 Auto Tone; wait 2; print undo; <for each photo: focus <name>; loupe; wait 2; print adjustments; grid>; undo; wait 2; print undo; <the same loop>; quit`
Showed `selection 10`, `undo 'Auto Tone'`, then per photo the same hashes as S3 (engine 5d7608c8e8e7, snow b659db2ed3d0, bench
770f4612feeb, bench1 10a46ebd82aa, saturated a702b15d2d87, average b10ba97c71d7) and black and blown unchanged
(`no operations`, hash 6c76a50e5dc3); after one `undo` every photo is `no operations` again and `redo 'Auto Tone'` is offered.
Single photo: `wait 2; grid; focus black; contextmenu cell 3 Auto Tone; wait 2; print undo; focus blown; contextmenu cell 4 Auto Tone; wait 2; print undo; quit`
Showed `undo ''` both times (no step) and no operations on the photo. Stop cannot be run from a script.

**S7, nothing to measure, loupe**
`wait 2; focus black; loupe; wait 3; tab adjust; adjust exposure -2; adjust highlights 30; wait 1; adjust auto tone; wait 1; undo; print undo; print adjustments; quit`
Showed `undo 'Debug highlights'` (the empty group was popped, no Auto Tone step) and hash 05c9841b5bcd with Exposure -2 and
Highlights 30 untouched; the same with `blown`; the same again after a relaunch with the values saved.

**S8, build, tests**
`swift test --filter "AutoTone|Auto Tone"`: 52 tests in 4 suites passed (every test above listed once). `swift test`:
1 923 tests in 250 suites passed in 116 s. `Scripts/build-app.sh`: built, 53 topics in the library book.

**S9, AC5 in the bundle**
`wait 2; focus engine; loupe; wait 3; tab adjust; adjust exposure 2.3; adjust highlights -73; adjust shadows 42; adjust whites -73; wait 1; print adjustments; quit`
Showed hash 88c7b32e3c78; S2's Auto gives 5d7608c8e8e7 for the same displayed values (Q1).

**Mutations** (a scratch `git clone` of the branch outside the checkout, deleted after; the checkout was never touched)

| # | Change | Result |
| --- | --- | --- |
| M1 | `guard verifying else { return proposed }` replaced by `return proposed` (no real-render check) | `smallLights`, `smallLightsWithVibrance`, `saturationAndVibrance`, `maskedBrightening`, `idempotentAfterPullingBack`, `nothingPassesThroughTheSeam`, `cancellationBetweenRenders` fail (29 issues); the raw-decode suite stays green, as that scene's model is right on its own decode |
| M2 | `keyFraction` 0.5 to 1.0 | `oneStopUnderGetsHalf`, `setsTheToneSliders`, `blueIsProtected`, `snowGetsNoBlacks`, `blacksOnlyForAFlatPicture` fail; `keepsTheKey` does not (Q2) |
| M3 | `blacksMinimumChange` 0.05 to 0 | `blacksNeedAChange`, `snowGetsNoBlacks` fail |
| M4 | `protectLine` 0.965 to 1.2 | ten tests fail (AC1, AC12, the C1 and C2 scenes, the renderer ones) |

Not run: a build of `develop` to show the old Auto on these photos (this is a feature: the failing-without-it evidence
is the mutations and the tests the engineer and code reviewer ran against ce4e4cc); a camera raw (none here); a timing
of a press on a full-size raw (the engineer's table stands); Stop; any `open`, activated launch or key-window check.

Safety: no instance of my copy is running; the owner's `~/Library/Application Support/Gus` and `~/Library/Caches/me.sesser.gus`
have no file newer than the start of this run. An installed `/Applications/Gus.app` (process 88152, started 14:17, before this run) was
already open and was not touched. The copy's identifier `me.sesser.gus.debugtest` is the one earlier QA runs used.

## For a person

Setup (zsh; the scratch library and the copy never touch your library or preferences):

```
cd /Users/randy/Projects/Gus
Scripts/build-app.sh
rm -rf ~/auto-tone-qa && mkdir -p ~/auto-tone-qa/lib ~/auto-tone-qa/photos
cp -R build/Gus.app ~/auto-tone-qa/Gus.app
plutil -replace CFBundleIdentifier -string me.sesser.gus.debugtest ~/auto-tone-qa/Gus.app/Contents/Info.plist
codesign --force --deep --sign - ~/auto-tone-qa/Gus.app
swift run -c release photobench generate --output ~/auto-tone-qa/photos --jpeg 12 --dng 2 --heic 0
open -n ~/auto-tone-qa/Gus.app --args --library-root ~/auto-tone-qa/lib
```

Then File ▸ Add Folder Without Copying… on `~/auto-tone-qa/photos`, and on a folder holding a copy of your engine-bay CR2
(and a few of your own photos if you want: the library lives under `~/auto-tone-qa/lib`, referenced masters are never
changed). Wait for the thumbnails; photobench photos are synthetic, your own look more like real use.

**P1 (AC10). Checked by the owner** (status.md, "Round 7 follow-up": the engine-bay CR2 and the truck photo, Shadows fine
at +38 and +51). Kept for the record; the steps were: open the engine-bay CR2 in the loupe, press the wand (or Adjust ▸ Auto Tone). Look for: the figure and
the yellow box keep their detail (no flat white patches), the engine bay is brighter but still reads as a dark scene,
the shadows are somewhat opened, and the picture is better than before. Press Edit ▸ Undo: it returns to the unedited
photo. If the figure looks flat, the first knob is `AutoTone.keyFraction` or the shared Highlights and Whites
(status.md, Judgments).

**P2 (grid; design M3's grid half and M6). Checked by the owner, 2026-12-04.** Select eight or more photos, among them one nearly black (an unlit
frame) and, if you have it, one with Saturation or Vibrance at 100; run Adjust ▸ Auto Tone (also from the toolbar item
and the context menu). Look for: Activity shows "Measuring tone n of m"; Stop while it measures writes nothing; run it
again and let it finish: the nearly black photo is unchanged, the others have new values; Edit offers "Undo Auto Tone"
once, one Undo restores every photo, Redo brings them back. With only the black photo selected, Edit offers no new
Undo.

**P3 (a strongly saturated photo, and Q3).** *Checked by the owner, 2026-12-04, both halves: the Shadows half (truck +51, engine bay +38, "looks fine"; status.md) and the
saturated-colour half.* On a photo with strongly saturated colors (a blue sign, a red flower, a
blue light) press Auto Tone: look for highlight detail in the saturated areas (the check works on a 256 px copy and
the line is 0.965 of the linear working space, so detail near white is held but a tiny specular spot may clip). Also
press it on an ordinary wide-range photo (sky and shadows): decide whether Shadows around +40 to +70 looks like a
sensible starting point or too much. If too much, that is a Requirements issue (R11 and R5), not a defect.

**P4 (design M1, M2, M7: the Light heading's wand). Checked by the owner, 2026-12-04.** At the inspector's narrowest width (280 pt) with the Light group on,
off and with nothing modified: the wand sits where "Auto" was, left of the check box, level with the heading's text, the
check box has not moved, and the right-hand 20 pt column is empty; compare with the reset arrows above and below.
Hover: the tooltip reads "Auto Tone". With the group off, the wand still works and turns the group on. On a slow raw the
wand dims during the measurement and comes back, as the White Balance Mode pop-up does. Beside the Masks heading's wand
with its pull-down arrow the two are told apart at a glance; with Increase Contrast on, the wand is legible.

**P5 (design M3, M5: menus and undo names). Checked by the owner, 2026-12-04.** Edit shows "Undo Auto Tone" after pressing and "Redo Auto Tone" after
undoing, from the loupe and from the grid; the loupe's History panel names the entry "Auto Tone". The Adjust menu has
"Auto Tone" between the HDR item and Black & White, with no shortcut, dimmed where it was dimmed before (no photo, while
cropping); the grid's context menu has it before Reset All Adjustments (the script confirmed the order; look at the
menu).

**P6 (design M4: the toolbar). Checked by the owner, 2026-12-04.** View ▸ Customize Toolbar…: "Auto Tone" with the sparkle wand is in the palette; a toolbar
that already had the item still has it; hovering it shows "Auto Tone"; it is dimmed in the loupe while cropping and in the
grid with no photo selected.

**P7 (design M8: Help). Checked by the owner, 2026-12-04.** Help ▸ the guide, Editing ▸ Auto Tone: the wording matches the button's tooltip and the menu
item, and the topic is in this app's book.

## Follow-up

**Rerun 2026-12-04, `feature/auto-tone` at c4c7a51** (code and tests are those of 2547a05: `git diff --stat 2547a05 HEAD` is
`code-review.md` only; 9ca84b4 and 2547a05 changed `AutoTone.swift` and `AutoToneTests.swift` after d8a37b0). Same Mac and
macOS as above. Model: claude-sonnet-5-5.

- **Q1: Fixed.** `swift test --filter "AutoTone|Auto Tone"`: 53 tests in 4 suites pass (one new, `exposureStepsAreDecimals`);
  `swift test`: 1 924 tests in 250 suites pass (119 s). Mutation: in a scratch clone (deleted after) with the old
  `(ev / exposureStep).rounded() * exposureStep` in `rounded` and `roundedDown`, `plainSliderValues` and
  `exposureStepsAreDecimals` fail (hash and `tone.exposure == typed(...)` expectations), so the tests now see what they
  missed. Bundle (`Scripts/build-app.sh`, copy with `me.sesser.gus.debugtest`, scratch library, `--library-root`, `adjust auto
  tone`, no `click`, no `open`): S2's script gives `"ev":2.3`, Highlights -73, Shadows 42, Whites -73, hash 88c7b32e3c78,
  `undo 'Auto Tone'`. S9's hand entry (`adjust exposure 2.3; adjust highlights -73; adjust shadows 42; adjust whites -73`)
  gives 88c7b32e3c78, the same (before the fix: 5d7608c8e8e7 and 88c7b32e3c78). The saturated photo: Auto gives Exposure
  0.85, Highlights -97, Shadows 48, Whites -97, hash 6071a9c31884, and the same four values by hand give 6071a9c31884
  (before: Auto a702b15d2d87). Bluelit (0.45) and snow (-1.05) keep their hashes (dd33e302609d, b659db2ed3d0), since those steps
  were already exact. A second press on the engine photo gives 88c7b32e3c78 again with no new undo step. AC5's evidence
  now holds in the bundle.
- **Q2: Fixed.** The extended `keepsTheKey` (a dark scene with no bright patch, median 0.03) now fails with
  `keyFraction` set to 1.0 (scratch clone: "AC3: a dark scene stays darker than an average one, a bright one brighter"
  fails with 3 issues, next to the tests that failed before); with 0.5 it passes.
- Slider-drag rounding (#347): a value dragged on the slider may still differ from Auto's decimal; it is filed and not this
  feature's defect. P1 to P7 are unchanged and still open for the owner.
- Safety: no copy of mine is running (the one `Gus` process, 88152, is the installed `/Applications/Gus.app` from 14:17,
  before this run, untouched); the owner's `~/Library/Application Support/Gus` has no file newer than the start of this run.

For Ship (product-manager), from the PRD and the reviews, not new findings: `docs/SCOPE.md` line 55 still says "Auto
Exposure"; its known limits are the 256 px copy (tiny specular detail may clip at full resolution) and "before Auto"
being the photo with the five Light values at 0, so a sky the person pulled under white by hand with a negative
Exposure counts as already clipped; #345 (`click` crashes on a photo-changing button) and #346 (any negative Light value
turns on the extended decode) stay as filed.

**Rerun 2026-12-04, round 8, `feature/auto-tone` at a312475.** Same Mac and macOS (27.2.1, SDK 27.2). Model: claude-sonnet-5-5.
`git diff d7d6c3f HEAD -- Sources Tests` is one test change (bdb5472: `shadowsFloor` tests 0.0999 stops instead of exactly 0.1, code
review C14, since the lift wanted at exactly 0.1 comes back a few ulps either side of 0.05); `Sources/` is that of d7d6c3f, which
holds rulings 18 to 20. What changed since the last rerun: Shadows (ruling 18: half way to its target, no spillover; floor and
the model's Exposure, rulings 19 and 20) and AC15 (a) to (f).

- **Tests.** `swift test`: 1 931 tests in 250 suites pass (116 s), twice (once while the engineer's C14 test change landed, once
  after, both green). The four auto-tone suites alone: 60 tests in 4 suites. I read the six AC15 tests against the PRD's
  wording: (a) checks the lift in stops through the renderer's own `LocalToneCurve` and that the unhalved value is twice it;
  (b) pins Shadows equal on a scene Exposure was held back on and one it was not, with the same shade tone, and shows the old
  rule differs; (c) three well-exposed scenes; (d) the +49 of the old rule is computed in the test; (e) covers 0, 0.05, 0.09,
  0.0999 (0) and 0.11, 0.15 (above 0); (f) proves the check lowered Exposure and that the rule at the lowered Exposure would give
  another value, so the equality is not a coincidence.
- **Mutations** (a scratch `git clone` of HEAD outside the checkout, deleted after; the checkout was never touched).

| # | Change | Result |
| --- | --- | --- |
| M5 | `shadowsLift`: `wanted = log2(shadowLine / low)` (no halving) | (a) all four scenes, (b), (d), (e) 0.05, 0.09 and 0.0999, and `wideRangeShadowsAreModest` fail: 16 issues |
| M6 | `guard wanted > 0` instead of `> exposureStep` (no floor) | (e) fails for 0.05, 0.09 and 0.0999 (3 issues); nothing else does |
| M7 | `backedOff(by:)` scales Shadows with the lowered Exposure | (f) `shadowsAtTheModelsExposure` and the back-off search test fail |

- **Bundle** (`Scripts/build-app.sh`, then a copy with `me.sesser.gus.debugtest`, re-signed ad hoc, a scratch library with the ten
  scenes of S0, every launch with `--library-root`, the executable run directly, `adjust auto tone` and `contextmenu`, never `click`,
  no `open`, no activated launch). The scripts are S1, S3, S4, S5, S6, S7 and S9 above, unchanged; S3 and S6 take a new library for
  each scene or run (`fresh.sh`: `rm -rf $LIB; addfolder; waitimport`).

New values on QA's scenes (S3, S6; first press, second press gives the same hash and no undo step, `print undo` after the first
press says `'Auto Tone'` on every photo that changed, and `''` after the second):

| Photo | Now | Hash | Earlier (S3 and Follow-up above) | Why it changed |
| --- | --- | --- | --- | --- |
| engine | E 2.3, H/W -73, **S 21** | 95952c9fa1b0 | S 42, 88c7b32e3c78 | Shadows half way, and the key's spillover is gone |
| spread (6.6 stops) | E -0.05, **S 34** | bfcf4064376b | S 68, 1babab935a76 | halved; this is Q3's scene: +34 is the lift the owner had asked to be modest |
| saturated | **E 1.1**, H/W **-98**, **S 17** | 944c141cfdbb | E 0.85, H/W -97, S 48, 6071a9c31884 | Shadows 17 lifts the blue patch's luminance less, so the real-render check lets Exposure go further; Highlights and Whites follow |
| average (flat), snow, bluelit, bench1, bench (DNG) | unchanged: E -0.05 and Blacks -93; E -1.05; E 0.45, H/W -21; E -0.25; E -0.55 | b10ba97c71d7, b659db2ed3d0, dd33e302609d, 10a46ebd82aa, 770f4612feeb | the same | their 10th percentile is at or above the line (floor and rule give Shadows 0) |
| black, blown | no operations | 6c76a50e5dc3 | the same | nothing to measure |
| saturated with Saturation 100 and Vibrance 100 (S4) | E 1.0, H/W -100, S 16 | 643563bdac98 | E 0.85, H/W -99, S 34, 8f2036e460d4 | as for saturated |

- **One undo step, exact undo** (S5): hand-set Exposure 2, Contrast 15, Highlights 30 (hash 0b064bda7473) becomes E 2.3, Contrast 15,
  H -74, S 21, W -74 (0d7ec29cbd08; was 38a661f27e8b); one `undo` gives 0b064bda7473 with `undo 'Debug highlights' redo 'Auto Tone'`,
  `redo` gives 0d7ec29cbd08. Without Contrast, hand-set Exposure 2, Highlights 30, Shadows -20 gives the clean photo's 95952c9fa1b0.
  With the Light group off first, Auto gives 95952c9fa1b0 and one `undo` gives back `exposure(off) 1, tone(off) highlights 20`.
- **Idempotent hash**: every row above, and S4 (Saturation and Vibrance at 100): same hash after the second press.
- **Same values by hand (AC5, Q1)**: `adjust exposure 2.3; highlights -73; shadows 21; whites -73` on engine gives 95952c9fa1b0, Auto's;
  `adjust exposure 1.1; highlights -98; shadows 17; whites -98` on saturated gives 944c141cfdbb, Auto's.
- **Nothing to measure** (S7): black and blown with hand-set Exposure -2, Highlights 30: after the press one `undo` gives back
  `'Debug highlights'` (the script's own group), values and hash 05c9841b5bcd unchanged. Grid, one black or one blown photo selected:
  `undo ''`, no step.
- **Grid = loupe** (S6, ten selected): `contextmenu cell 0 Auto Tone` gives `undo 'Auto Tone'` and every photo the loupe's hash above,
  black and blown unchanged; one `undo` gives `no operations` on all ten and offers `redo 'Auto Tone'`.
- **Button and menu** (S1): `button 'Auto Tone' ... width 16` beside `Reset Light`; `menu Adjust/Auto Tone disabled` (no key window).
- **Snapshots looked at**: engine before and after: the background goes from near-black to dark grey, the picture still reads as a
  dark scene, the figure and box are brighter and keep their shape; spread: the ramp is a smooth grey ramp. The glass panes are blank, as `CLAUDE.md` says.
- **Independent clip count** (`photocli render --color-space displayP3` before and after, pixels with a channel at or above 0.98,
  the S4 counter): engine with Auto's values newly clips 3 280 pixels (0.34 %; 3 318 with the old Shadows); Saturation 100 and
  Vibrance 100 on the saturated photo: 1 184 newly clipped (0.12 %), the same number as before ruling 18. The plain saturated photo
  newly clips 23 364 pixels (2.43 %) at that encoded line, the blue patch, and so did the old values (E 0.85, S 48); this is the
  "not a finding" above (the check's line is 0.965 of the linear working space, which the encoding turns into 253 to 255), so it is
  not a regression; with E 0.85 and the new S 17 the count is 0, which shows Shadows is what pushed the blue up. P3 asks a person to
  look at the blue.

- **Q3: Resolved.** Ruling 18 and the owner's re-check on their real photos. On QA's ramp Shadows is now +34, not +68.
- **P1 and the Shadows part of P3: checked by the owner** (status.md "Round 7 follow-up": truck +51, engine bay +38, "looks fine"). Open at that
  rerun: P2, P4, P5, P6, P7 and the saturated-colour half of P3; the owner has since checked them all (see Sign-off).
- Not run: any `open`, activated launch or key-window check; Stop; a camera raw.
- Safety: no copy of mine is running (no `Gus` process at all at the end); the owner's `~/Library/Application Support/Gus` and
  `~/Library/Caches/me.sesser.gus` have no file newer than the start of this run.

**Sign-off (relayed by the main session).** The owner signed off on 2026-12-04 at commit 1e38960 (`Sources/` as d7d6c3f, tests
as bdb5472; `git diff d7d6c3f 1e38960 -- Sources` is empty). The owner reports every person check done: P1 (AC10), P2, P3
(both halves), P4, P5, P6 and P7. Checks left open: none. QA did not see these checks itself.
