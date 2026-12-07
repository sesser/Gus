# Sharpening Masking at reduced scale (#72): QA

Owner: qa-tester. Date: 2026-12-06. Step 4 of `docs/WORKFLOW.md` (bug fix, Complexity Hard).
Tested: `bug/sharpen-masking-scale`, source at `47131ad` (`92c9dd5`, the next commit, changes only `docs/features/sharpen-mask-preview/design.md`), on an Apple M4 Pro, macOS 27.2.1 (26B131), macOS 27.2 SDK (the bundle records `sdk 27.2`, `minos 15.0`).
Checked against: the **Bug** section and the owner's ruling (DQ1, option 2a; the photo below 100% is #357, not filed here) in `status.md`, issue #72 and its comments, `docs/features/sharpen-mask-preview/design.md` §5 and §16, `code-review.md` and `review.md`.

## Verdict

Passes. On three real noisy raws the map shown during a Masking drag is pixel-identical to the map after release (mean absolute difference 0.000), where on `develop` it differs by 6.6 to 10.9 levels (of 255) and visibly changes on release; the new tests fail on `develop` and pass on the branch, the full suite and the large 24 MP test pass, nothing renders differently (pipeline version still 14, no golden touched). What a script cannot show (feel on a large master or a slow or busy Mac, and the Help topic in the app) is left to a person (P1 to P6).

## Acceptance criteria

The criteria are the Bug section's Expected text, the owner's ruling, and the findings fixed in review (C1, C2, F1, F2, C3). B-numbers are mine.

| AC | How | Evidence | Result |
|---|---|---|---|
| B1. At fit, with the map shown and only Sharpening changing, a drag frame is the full-size map (so release doesn't jump) | Test, Script | `SharpeningMapDragTests` "At fit, a Masking drag's map frames are the full-size map reduced (issue #72)" (Masking 30 and 45): pass on the branch; fails on `develop` (S0: worst 255, allowed 4, mean 22.85; worst 255, allowed 3, mean 81.72). S1 on real raws: drag frame against the settled map after release, mean absolute difference **0.000** on the branch against **10.855** (RW2) and **6.620** (ARW) on `develop`; the settled maps are identical between the two builds (mean 60.48 and 27.95), so what an export sharpens is unchanged. The large test: mean at fit, Masking 30, kept-input frame 0.927 = refined 0.927 (live estimate 0.504) | Pass |
| B2. Zoomed in, the frame is the whole full-size map, the refinement's own | Test, Script | `zoomedIsWhole` (worst difference 0). S2: after `zoomstep in` x3 (magnification 0.5 and 0.25) and S3 at magnification 1.000 on a 40 MP raf: Masking scrub gives kept frames 17 to 26 and 1 to 13, frame "full resolution", `refining false` | Pass |
| B3. No refinement and no spinner after a full-size frame; the map is unchanged on release | Script | S1 and S2: after the commit `refining false`, the snapshot after release equals the one during the drag. The spinner's look is the preview feature's (shows only while a refinement runs) | Pass |
| B4. The estimate shows before the first refinement, after another control changes, and after a purge; the refinement then replaces it | Test, Script | `fallsBackToTheEstimate` (no input, after another control, map off, after purge; nothing decoded or replaced). S2 on 4 files: Exposure scrub gives frame "estimate" (kept frames not counted), and after the pause "full resolution", at fit and zoomed | Pass |
| B5. A drag frame never decodes and never waits for a refinement filling its input (C1) | Test | `framesDoNotWaitForAFill`: holds a refinement inside its fill, asks for a drag frame and a kept frame, asserts they returned before the 30 s gate. Pass alone (0.30 s) and in the full run (the suite took 28 to 72 s under load, the gate never timed out). Read: `renderFromKeptInput` is `nonisolated` over a `Mutex` snapshot. Its "fails without the fix" (30.2 s, twice) is the engineer's run at `6be121a`; I did not repeat it | Pass |
| B6. Over budget: three kept frames in a row over 0.1 s bring the estimate back, until the zoom, the photo or the map's showing changes (F1) | Test, Script | `overBudgetRun`, `budget` (fixed `seconds`; the rule is a value type). S2 and S3: `overBudget false` in every print on a 24 MP, 20 MP, 40 MP raw and a 24 MP DNG, at fit, zoomed and 100%. That the fallback really trips on a slow Mac is P4 | Pass (rule); Open (P4, slow Mac) |
| B7. A kept frame that lands after a zoom change counts as an estimate and does not cancel the new zoom's refinement (C2) | Test | `zoomChangedWhileRendering` (fit to zoomed and zoomed to fit). A zoom inside one 0.04 s frame cannot be timed from a script | Pass |
| B8. A cancelled request makes no kept-input frame | Test | `cancelled` ("A cancelled request makes no frame from the kept input") | Pass |
| B9. Nothing renders differently: pipeline version unchanged, no golden changed, export untouched | Test, Script | `git diff 0a3d493 HEAD` touches no file under `Tests/PhotoCoreTests/Goldens` and not `PreviewCacheKey`; `currentPipelineVersion` is 14. Full `swift test`: 1949 tests in 251 suites passed, 1 known issue (the existing one, #346's `failsUntilFixed`). The settled map is identical on `develop` and the branch (B1) | Pass |
| B10. A drag frame from the kept input stays within the live frames' 0.1 s budget on a 24 MP raw | Test | `LargeSharpeningMapTests` (measured, prints, asserts no time): at fit 0.032 to 0.033 s, whole 0.040 to 0.045 s on this M4 Pro | Pass (this Mac); larger masters and slower Macs are P4 |
| B11. The user guide's Sharpening Map topic says what happens (F2, C3) | Script (read) | The built Help Book page `sharpening-map.html` carries: "while you change only Sharpening's controls, the map stays the full-size one, so it doesn't change when you let go. Changing any other control shows a quicker estimate again until you pause; the estimate shows smooth, noisy areas as less sharpened than an export sharpens them. On a very large photo, or while your Mac is busy, the estimate may show while you change Sharpening's controls too." No "(or Grain's)" and no "below 100%". `Scripts/build-app.sh` builds | Pass; reading it in the app is P6 |
| Ruling. 2a only; no pipeline bump; the photo below 100% is #357 | Read | `status.md` Ruling; the issue's comment; the diff changes no photo-frame path (`AdjustmentEditor` branches on `content == .sharpeningMap`) | Pass |

## Findings

None to fix. Notes for the engineer and owner, none blocking:

- **Q1 (note).** On `develop` the release jump is not only "more white": in S1 the settled map is whiter than the drag frame in 4.0 % (RW2) and 3.4 % (ARW) of pixels by more than 32 levels and darker in 6.7 % and 2.1 % (edges and fine texture shift too). The fix removes both. No action.
- **Q2 (note).** `photobench generate`'s DNG is a smooth scene with little noise: on `develop` its drag and release frames differ by only 0.585 levels, so it shows the functional behavior (S2) but not the bug. S1 uses copies of real raws; the unit tests use `PhotoFixtures`' noisy DNG.
- **Q3 (note).** `LargeSharpeningMapTests` prints the frame times and asserts none, as for the existing large tests. Whether a frame fits the budget on a given Mac is checked only by `overBudget` in `print sharpenmap` and by P4.
- **Q4 (scripting limit, known).** In a launch from a shell the `zoom` command (the `z` key) did not reach the loupe the first time; the scripts use `zoomstep in`/`out` instead, which is the menu path.

No Design questions and no Requirements issues. The wording change to design.md §5 (three slow frames in a row, `92c9dd5`) matches the code (`KeptFrames`, `overBudgetRun = 3`).

## Scripts

Setup (scratch space `$S=/private/tmp/claude-501/s/938787594346/scratchpad`, `$Q=$S/qa72`). The bundle is `build/Gus.app` copied to `$Q/Gus.app`, its identifier set to `me.sesser.gus.debugtest` (`plutil -replace`, then `codesign --force --deep --sign -`). The baseline is `git archive 0a3d493` (that is `develop`) in `$Q/develop`, built with `Scripts/build-app.sh` and copied the same way to `$Q/Gus-develop.app`. Libraries were made with `photobench import` (referenced masters, no copy): `$Q/lib-raw` and fresh `lib-raw2`, `lib-raw3` from copies of three real raws of the owner's (a Panasonic ZS100 RW2 `P1000348`, a Sony A7 III ARW `DSC00064`, a Fujifilm X-E3 RAF `DSCF7461`, all in `$Q/src-raw`, found earlier through a copy of the catalog; the real library was never opened), and `lib-dng` and `lib-dng2` from `photobench generate --jpeg 0 --heic 0 --dng 1 --dng-size 6000x4000`. **Every launch carried `--library-root`.** No `open` and no activated launch was used. Launch form: `timeout 250 $Q/Gus.app/Contents/MacOS/Gus --library-root $Q/<lib> --debug-script "$(cat <script>)"`.

**S0. Tests.**

- `swift test`: 1949 tests in 251 suites passed after 123.6 s, 1 known issue.
- `swift test --filter SharpeningMapDragTests` (alone): the 8 tests pass in 0.88 s.
- `LARGE_RENDER_TESTS=1 swift test --filter LargeSharpeningMapTests`: passed. Masking 30: kept-input drag frame at fit 0.032 s, whole 0.040 s, mean at fit 0.927; live estimate 0.504, refined at fit 0.927, whole 0.930. Masking 60: 0.080 at fit, estimate 0.007. Masking 10: 1.000 everywhere.
- On `develop` (scratch copy `$Q/develop` of `0a3d493`, outside the checkout): the engineer's `SharpeningMapDragTests.swift` with only `dragMatchesFullSize`, and a stub `SharpeningMapLiveFrame.render` that returns the session's frame (today's editor path). `swift test --filter SharpeningMapDragTests` fails: "masking 30: worst 255, allowed 4, mean 22.85" and "masking 45: worst 255, allowed 3, mean 81.72" (both expectations, both cases). The same large test on `develop`: Masking 30 live 0.504, refined 0.927; Masking 60 live 0.007, refined 0.080: the jump of the bug.
- `Scripts/build-app.sh`: built, both the bundle and the Help Book (53 topics).

**S1. The bug on `develop`, gone on the branch.** `$Q/scriptR.txt` with `@@` replaced by `raw-<build>-<file>` and `@F@` by the file name (RW2 `P1000348`, ARW `DSC00064`), run once per build on `lib-raw` (develop with `Gus-develop.app`, the branch with `Gus.app`):

```
wait 3; windowsize 1400 900; focus @F@; loupe; inspector on; tab adjust; wait 5; adjust amount 60; adjust radius 1; adjust masking 10; wait 1; sharpenmap on; wait 3; print sharpenmap; snapshot $Q/shots/@@-0-settled.png; adjust scrub masking 10 30 8 60 hold; print sharpenmap; snapshot $Q/shots/@@-1-drag.png; adjust masking 30; print sharpenmap; snapshot $Q/shots/@@-1b-afterrelease.png; wait 2; print sharpenmap; snapshot $Q/shots/@@-2-settled30.png; quit
```

The snapshot leaves the panes blank but draws the loupe; a small PNG reader compared the middle of the window (x 30 to 65 %, y 25 to 80 %, red channel, 8-bit):

| File | Build | Drag frame against settled map at 30: mean absolute difference | Settled map mean |
|---|---|---|---|
| P1000348 (RW2) | develop | 10.855 | 60.48 |
| P1000348 (RW2) | branch | 0.000 | 60.48 |
| DSC00064 (ARW) | develop | 6.620 | 27.95 |
| DSC00064 (ARW) | branch | 0.000 | 27.95 |

I looked at both RW2 drag snapshots (`$Q/shots/raw-develop-P1000348-1-drag.png`, `raw-branch-P1000348-1-drag.png`): the branch's shows the deck's noise texture and the rope edges as the settled map does; `develop`'s has cleaner, thinner lines and less texture, which is the estimate. The branch's `print sharpenmap` reads `keptFrames 8 overBudget false`, frame "full resolution", `refining false`, both before and after the commit. On `develop` the command prints no source, so the snapshots are the evidence.

**S2. Behavior at fit and zoomed.** `$Q/scriptS2.txt` (`@F@` the file name; fresh libraries `lib-raw2` for DSC00064, DSCF7461 and P1000348, `lib-dng2` for `RAW_00001`):

```
wait 3; windowsize 1400 900; focus @F@; loupe; inspector on; tab adjust; wait 5; adjust amount 60; adjust radius 1; adjust masking 10; wait 1; sharpenmap on; wait 3; print sharpenmap; adjust scrub masking 10 30 8 40 hold; print sharpenmap; adjust masking 30; wait 1; print sharpenmap; adjust scrub exposure 0 0.4 6 40 hold; print sharpenmap; adjust exposure 0.4; wait 3; print sharpenmap; adjust scrub masking 30 10 8 40 hold; print sharpenmap; adjust masking 10; wait 1; zoomstep in; wait 1.5; zoomstep in; wait 1.5; zoomstep in; wait 3; print loupe; adjust scrub masking 10 40 8 40 hold; print sharpenmap; adjust masking 40; wait 1.5; print sharpenmap; adjust scrub exposure 0.4 0 6 40 hold; print sharpenmap; adjust exposure 0; wait 3; print sharpenmap; zoomstep out; wait 1.5; zoomstep out; wait 1.5; zoomstep out; wait 3; print loupe; adjust scrub masking 40 10 8 40 hold; print sharpenmap; adjust masking 10; wait 1; print sharpenmap; quit
```

Result, the same on all four files (counts differ by one or two between files; the order of the prints): after the map settles, frame "full resolution", `keptFrames 0`, `refining false`; Masking scrub at fit: kept frames 7 or 8 more, frame "full resolution"; after the commit `refining false`; **Exposure scrub: frame "estimate", kept frames unchanged; after the pause "full resolution"**; Masking scrub again: kept frames 16 or 17; zoomed in (magnification 0.5 on the 24 MP files, 0.25 on the 40 MP raf, 0.25 on the RW2): Masking scrub, kept frames 26, frame "full resolution"; Exposure scrub zoomed: "estimate", then after the pause "full resolution"; back at fit: Masking scrub, "full resolution". `overBudget false` in every print. (An earlier run on a library that already held an Exposure edit, `lib-raw`, gave the same.)

**S3. At 100% on the 40 MP raf.** `$Q/scriptS3b.txt`, `lib-raw3`:

```
wait 3; windowsize 1400 900; focus DSCF7461; loupe; inspector on; tab adjust; wait 5; adjust amount 60; adjust radius 1; adjust masking 10; wait 1; sharpenmap on; wait 3; zoomstep in; wait 1; zoomstep in; wait 1; zoomstep in; wait 1; zoomstep in; wait 1; zoomstep in; wait 1; zoomstep in; wait 3; print loupe; print sharpenmap; adjust scrub masking 10 40 12 30 hold; print sharpenmap; adjust masking 40; wait 1.5; print sharpenmap; snapshot $Q/shots/s3-100.png; quit
```

`print loupe`: magnification 1.000. `print sharpenmap`: kept frames 1, then 13 and 14 after the scrub and commit, frame "full resolution", `refining false`, `overBudget false`.

**Checks after the runs.** No `Gus` process was running (`pgrep -x Gus`); no file under `~/Library/Application Support/Gus` is newer than the start of my session (the newest is the catalog's WAL and lock from 09:51 the same morning); `git status` of the checkout is clean (nothing under `Sources/`, `Tests/`, `Scripts/` or `Package.swift` was touched).

## For a person

Only on a copy of the bundle with a scratch library (or a copy of photos); never the real library. Build and run, for example: `Scripts/build-app.sh`, copy `build/Gus.app` to a folder of your own, run `<copy>/Contents/MacOS/Gus --library-root <scratch library from photobench import of copies of your noisy raws>`. `print sharpenmap` in a `--debug-script` shows `keptFrames` and `overBudget` if you want numbers next to the feel.

- **P1. The bug, at fit and zoomed (designer M1, M6; status.md's first two bullets).** On a noisy high-ISO raw with Amount above 0, show the sharpening map (Adjust ▸ Show Sharpening Map), wait until it settles, drag Masking slowly to about 30 and release. Look for: no change of the map on release, no spinner. Repeat with the arrow keys and a typed value. Then at 100% and 400%: drag Masking, pan, release; the whole map stays put and does not change on release.
- **P2. Other controls (M2).** Drag Exposure, release, and start dragging Masking right away. Look for: the first frames may be the estimate (darker in smooth areas), the exact map replaces it after the pause, and a second Masking drag is exact throughout.
- **P3. The switch inside a drag, and no stall (M3, status.md's third bullet).** On a compressed raw of 24 MP or more, turn the map on and drag Masking at once, for about a second. Look for: estimate frames, at most one step toward whiter if the interrupted refinement finishes mid-drag, and no blank frame or change of size, position or tone other than the mask value. Then drag Exposure, release, and grab Masking at once: the drag must not stall while the refinement decodes.
- **P4. Large master, slower or busy Mac (M4, M5; status.md's second bullet).** On the largest raw at hand (45 MP or more) and, if one is available, a base-model or older Mac: drag Masking at fit, 100% and 400% and judge whether it stays as smooth as the photo's own frames (the budget times the mask only, not the layer's commit of a whole-size frame, 96 MB at 24 MP). Start an export or an import and drag Masking at fit: a short stall must not change the map; if it drops to the estimate partway (three slow frames in a row), it stays there at that zoom until the zoom or photo changes or the map is turned off and on. Say whether the Mac was slow enough to expect that.
- **P5. Hover and undo (M7).** With the map shown, hover a preset that changes only Sharpening, then one that changes Exposure, then undo and redo a Masking change. Look for: the map follows each, returns when the hover ends, and no spinner appears after the Sharpening-only ones.
- **P6. The guide (M8).** Read the Sharpening Map topic in the built Help Book and confirm it says what P1 to P4 show, including that the estimate may show while changing Sharpening's controls on a very large photo or a busy Mac. (The text is the one quoted under B11; this check is only that it reads true in the app.)

## Follow-up

Reruns after fixes and the owner's sign-off will be recorded here. None yet.

### Owner's sign-off

Signed off by the owner on 2026-12-06 at commit 491e0f0 (the branch tip, `bug/sharpen-masking-scale`; source as at 47131ad), using the bundle copy `~/sharpen-qa/Gus.app` on a scratch `photobench` library, with no checks left open. Recorded by qa-tester at the main session's relay; the main session commits it.
