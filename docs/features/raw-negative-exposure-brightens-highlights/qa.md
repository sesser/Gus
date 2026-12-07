# RAW: a small negative Exposure brightens highlights: QA

Owner: qa-tester. Date: 2026-12-06. Step 4 of `docs/WORKFLOW.md`.
Tested: `bug/raw-negative-exposure-brightens-highlights` at 406e131, on an Apple M4 Pro, macOS 27.2.1 (26B131), Xcode 26 toolchain (Swift 6.4.2, bundle SDK 27.2, minimum 15.0).

Issue #346, Complexity Hard. Spec: the **Bug** section and the owner's ruling E1 + H1 in `status.md`, the issue, and the designer's DQ-5 with Revision 1 (`docs/features/chromatic-aberration/design.md` §19). The fringe behavior below 0 is the ruled exception (DQ-5): it is not filed as a bug.

## Verdict

Passes. A small negative Exposure no longer brightens anything in the highlights or midtones of any real raw tried (Sony ARW, Panasonic RW2, Fujifilm RAF, Canon CR2), where on `develop` it did by up to 1.68 times; positive Exposure, Highlights, JPEGs and the unedited render are byte-identical to `develop`. One minor observation (Q1: a few near-black pixels rise by up to 12 8-bit levels at Exposure −0.5 to −2) goes to the owner's judgment; the drag smoothness, a LibRaw raw and the DQ-5 fringe check are left for a person (P1 to P4).

## Acceptance criteria

The Bug section is the spec; its parts are numbered here.

| AC | How | Evidence | Result |
| --- | --- | --- | --- |
| B1. Exposure −0.05 (and −0.5) never makes any part of a raw brighter than at 0 | Test | `RAWDecodeTests.negativeLightDoesNotBrighten` (exposure cases, plain). Run on the branch: pass. Run on `develop`'s code (scratch copy, see Scripts S1): fails, ratio 1.2064055 at −0.05. It reads the right thing: every channel of every pixel above 5 % of a ramp DNG, within two half-float roundings | Pass |
| B1 on real raws | Script | S2: `photocli` renders of 8 real files with `develop` and the branch. At −0.05, the share of pixels brighter by more than one 8-bit step goes from 8.3 / 16.8 / 22.5 / 9.1 % (ARW, RW2, RW2, RAF) on `develop` to 0.00 % on the branch, and the largest per-channel ratio from 1.07 / 1.04 / 1.68 / 1.03 to 1.00 to 1.05. Luminance of pixels above 5 % linear: largest ratio 1.003 over every file and Exposure value tried | Pass (see Q1 for near-black pixels) |
| B2. Each lower Exposure step darkens (0 to −2 EV) | Test | `RAWDecodeTests.exposureBelowZeroIsMonotone`: 40 steps of 0.05. Branch: pass. Added to the scratch copy of `develop`: fails ("0.05 EV is not darker than the step before" and a step brighter than the one before) | Pass |
| B2 on real raws | Script | S3: 40 steps of 0.05 on an RW2, a RAF and an ARW: no pixel above 25 % luma rose by more than one 8-bit step, the mean falls at every step | Pass |
| B3. Highlight detail comes back as Exposure goes down (ruling E1) | Script | S4: in the pixels that were at the top at Exposure 0 (luma at least 0.95), the standard deviation of luma at −2 EV is 0.017 / 0.038 / 0.015 / 0.012 on the branch against 0.008 / 0.023 / 0.007 / 0.006 on `develop` (ARW, RW2, RAF, RW2), and the count of distinct levels is higher (ARW 18 against 9, RW2 52 against 31). Nothing is clipped from −1 EV on | Pass |
| B4. The decoder applies Exposure below 0 once; the renderer adds only the rest | Test | `RAWDecodeTests.exposureBelowZeroIsTheDecoders` (render equals the decode with exposure −1, bit for bit; decode without it is brighter); `AdjustmentsModelTests.rendererAppliesTheRestOfExposure`; `AdjustmentsModelTests.negativeExposureIsTheDecoders` (settings: below 0 sets exposure and no extended range; 0 and above, group off, and LibRaw's settings do not) | Pass |
| B5. Positive Exposure, Highlights, files the system decoder does not read, JPEG and HEIC unchanged | Script | S2: PNG files from `develop` and the branch are byte-identical for the unedited render, Exposure +0.5, Highlights −1 and −50 on all 7 raws, and for the unedited render and Exposure −0.05, −0.5, −1, −2 on the JPEG. Settings-level test for LibRaw (`negativeExposureIsTheDecoders`, `whiteBalanceOnly.exposure == nil`). A real LibRaw raw was not available here (P3) | Pass for what ran; LibRaw end to end Open (P3) |
| B6. Ruling H1: Highlights below 0 keeps extended range; its jump is #354 | Test | `negativeLightDoesNotBrighten` Highlights −1 inside `withKnownIssue` naming #354 (`failsUntilFixed`: fails the run if it stops failing; ratio 1.236); Highlights −50 plain, passes; `RAWDecodeTests.extendedRangeKeepsAboveWhite` (Highlights −1 keeps values above 1.0). S2 shows the same Highlights −1 jump on real raws on both builds (up to 1.75 on the RW2) | Pass (known open issue #354) |
| B7. Pipeline version 14 and goldens | Test | Full `swift test` (S0): `RAW goldens share one fingerprint` and `RAW decode settings match their goldens` (7 cases) passed, so the RAW goldens were compared here, not skipped; `raw-exposureMinus1`, `raw-extendedRange-highlightsMinus50` | Pass |
| B8. Live drag below 0 decodes again per value, cancellably, not twice | Test | `LiveSessionTests.negativeExposureDecodes` (each negative value decodes again, positive ones share one decode, a frame cancelled before it starts makes no decode) | Pass |
| B9. Auto Tone and measurements do not see the decoder's exposure (DQ-5 point 4) | Test | `AutoToneRawDecodeTests.brightRawMeasuresWithoutDecoderExposure`, `sharedDecodesAreTheLoupesDecodes`, `AdjustmentsModelTests.measurementsDecodeWithoutTheDecodersExposure`, `AutoAdjustTests.autoWhiteBalanceIgnoresTheDecodersExposure`; the engineer's mutation runs (each fails with its line removed) are recorded in `status.md` and not repeated here | Pass |
| B10. DQ-5 (ruled exception): the swatch shows the color the slot matches and does not follow Exposure below 0 | Test, Script | `AdjustmentsModelTests.swatchIgnoresTheDecodersExposure`; S5: swatch 0.3408,0.4038,0.2566 at Exposure 0, −2 and back at 0 (picked at 0); picked at −1: 0.1145,0.1689,0.1381 unchanged when Exposure goes to 0, and 0.2290,0.3379,0.2761 (twice as bright) at +1, where Exposure is a gain after the decode | Pass |
| B11. DQ-5 behavior of the fringe step below 0 (does a pick come back) | Script, Person | S5 gives the observation (see "For a person" P4); not a pass or fail by design | Open (P4) |
| B12. Drag below 0 follows the hand (re-decode per frame), also at 100 % | Script, Person | S6 gives frame times (about 100 ms per frame at fit on a 20 MP RW2, the same as a White Balance drag; about 570 ms at 100 %, again the same as White Balance). Feel is a person's call | Open (P1) |
| B13. Build and full test run | Test | `Scripts/build-app.sh` builds (exit 0); full `swift test`: 1941 tests in 250 suites passed, 1 known issue (Highlights −1, #354), 3 minutes of tests | Pass |

## Findings

**Q1 (Low, for the owner's judgment; no fix asked).** On real raws, a small share of near-black pixels is brighter at Exposure −0.5 to −2 than at 0, which the Bug text ("never makes any part of the photo brighter") does not strictly allow. Steps: render a raw at 0 and at −1 or −2 with `photocli render … --set exposure.ev=-2` (S2 and S7). Measured on the 768-pixel renders of 4 files: 0.01 to 0.12 % of all pixels are brighter in luma by more than one 8-bit step (RAF DSCF7461: 0.08 % at −1 EV; ProPhoto output 0.12 %), all with a luma of the Exposure-0 render below 0.05 (sRGB encoded) except a handful at 0.05 to 0.10 (at most 2 pixels, a rise of 0.009); the largest rise is 0.046 (12 levels of 255), and the share of pixels below luma 0.02 that rise is 4 % (−0.5 EV) to 15 % (−2 EV) on the RAF. Dark saturated colors also shift hue (a channel clipped to 0 at Exposure 0 gets a value), so the per-channel ratio reaches 1.43 at −1 EV on the RW2, in pixels of about 0.1 luma. It is not output gamut clipping (the same with Display P3 and ProPhoto). Nothing at highlight or midtone levels rose: the largest linear-luma ratio over pixels above 5 % is 1.003, and the 40-step sweeps (S3) show no pixel above 25 % luma rising by one step. `develop` has none of these (its dark pixels fall with the gain). The ramp tests ignore pixels under 5 % by design, and `LiveSessionTests.negativeExposureDecodes` already allows one 8-bit step next to black, so the tests do not see it. Expected: the owner's call whether a near-black lift of a few pixels, seen at the decoder's own tone curve, is acceptable; it comes from the decoder, not from this code. Actual: as above.

No other findings. No Design questions. No Requirements issues. The Complexity (Hard) stands.

## Scripts

All runs used the scratch copy of the bundle under `$S` (below), a scratch library from `photobench` and `--library-root`. The copy's identifier is `me.sesser.gus.debugtest`; a copy without `--library-root` refuses to start. No `open` was used.

```
S=/private/tmp/claude-501/s/938787594346/scratchpad
```

**S0. Full run.** `swift test` (exit 0): "Test run with 1941 tests in 250 suites passed after 121.216 seconds with 1 known issue", the known issue being `negativeLightDoesNotBrighten` Highlights −1 (#354, ratio 1.236153). `Scripts/build-app.sh`: exit 0, bundle `build/Gus.app` (sdk 27.2, minos 15.0).

**S1. The tests fail without the fix.** Scratch copy of `develop`'s code outside the checkout (`git archive 170748c`, which is `develop` at 54e3721 plus the reproducing test), with `if failsUntilFixed {` changed to `if false {` and the engineer's `exposureBelowZeroIsMonotone` pasted in:

```
cd $S/develop-copy && swift test --filter RAWDecodeTests
```

Result: `exposure -0.05: largest ratio to the photo at 0 is 1.2064055`; `highlights -1.0: … 1.236153`; `exposureBelowZeroIsMonotone` fails (a step brighter than the step before; "0.05 EV is not darker than the step before"). 4 issues, exit 1. On the branch the same tests pass (Highlights −1 as the known issue).

**S2. Real raws, `develop` against the branch.** Eight files copied read-only from the owner's photo folders into `$S/photos` (found through a copy of the catalog; the real library was never opened): Sony A7 III ARW (DSC00064, DSC00328), Panasonic ZS100 RW2 (P1040029, P1000348), Fujifilm X-E3 RAF (DSCF7427, DSCF7461), Canon 5D II CR2 (IMG_6948), JPEG (P1040055). All raws report `"decoder": "systemRAW"`. `photocli` built in release for each tree and run by `$S/tools/render-all.sh`:

```
photocli render <file> --out <png> --long-edge 768 --set exposure.ev=-0.05   (also -0.5, -1, -2, +0.5, tone.highlights=-1, -50)
python3 -I $S/tools/pngcmp.py <base.png> <others…>      (stdlib PNG reader: brighter share, largest ratio)
cmp develop/<x>.png branch/<x>.png
```

Result at Exposure −0.05, share of pixels brighter than the render at 0 by over one 8-bit step, develop → branch: DSC00064 8.30 % → 0.00 %, P1040029 16.75 % → 0.00 %, P1000348 22.52 % → 0.00 %, DSCF7427 9.09 % → 0.00 %, DSCF7461 0.46 % → 0.00 %, IMG_6948 0.10 % → 0.00 %. Largest per-channel ratio, develop → branch: 1.070 → 0.997, 1.035 → 1.016, 1.684 → 1.050, 1.030 → 1.008, 1.126 → 1.032, 1.091 → 1.030. Exposure +0.5, Highlights −1 and −50, the unedited render: all byte-identical between the two builds for the 7 raws and the JPEG; the JPEG is identical at every Exposure value tried. Highlights −1 on the RW2 P1000348: 38.7 % of pixels brighter, up to 1.75 times, on both builds (#354). Full output: `$S/out/compare.txt`.

**S3. Monotone sweep on real raws.** 41 renders per file (0 to −2 EV by 0.05) with the branch's `photocli`, then `python3 -I $S/tools/steps.py <name>`: P1000348, DSCF7461, DSC00064: 0 pixels (luma above 0.25) brighter than the step before by more than 1/255, largest rise 0.0009 / 0 / 0, mean falling at every step.

**S4. Highlight detail.** `python3 -I $S/tools/top.py <base.png> <-0.05.png> <-1.png> <-2.png>` on each build's own renders; numbers under B3.

**S5. DQ-5 fringe check, both legs (debug script).** `$S/scriptG.txt`, run as `$S/app/Gus.app/Contents/MacOS/Gus --library-root $S/lib --debug-script "$(cat $S/scriptG.txt)"`:

```
wait 3; windowsize 1400 900; project 0; wait 1; focus P1000348; loupe; inspector on; tab adjust; wait 5; adjust fringe pick 1 0.82 0.18; wait 2; print fringe; fringemap on; wait 5; print fringe; snapshot g-leg1-0.png; adjust exposure -2; wait 6; print fringe; snapshot g-leg1-m2.png; adjust exposure 0; wait 6; print fringe; snapshot g-leg1-back0.png; fringemap off; adjust reset all; wait 3; adjust exposure -1; wait 4; adjust fringe pick 1 0.82 0.18; wait 2; fringemap on; wait 5; print fringe; snapshot g-leg2-m1.png; adjust exposure 0; wait 6; print fringe; snapshot g-leg2-0.png; adjust exposure 1; wait 6; print fringe; snapshot g-leg2-p1.png; quit
```

(`$S/lib` is `photobench generate --jpeg 2 --dng 2` and `photobench import` of it and of `$S/photos`; project 0 is the real-file folder.) Result, leg 1 (pick at Exposure 0, Yellow, color 0.7183,-0.0384,0.0433): the stored color and the swatch (0.3408,0.4038,0.2566) are the same at −2 and back at 0, as DQ-5 rules. The Fringe Map at 0 and at −2 differ: at −2 the white (removed) areas fall away on the left railing lattice and on the dark deck edges, and stay on the high-contrast cable and sky edges and the lamp; going back to 0 gives a map byte-identical to the first (same snapshot hash). Leg 2 (pick at −1, Green, color 0.5288,-0.0456,0.0086, swatch 0.1145,0.1689,0.1381): the swatch stays the same at 0 and doubles at +1 (a gain after the decode); the Fringe Map at 0 differs from the one at −1 (deck plank edges on the right and bottom gain or lose white), without going blank. The pick at the same spot gave Yellow at 0 and Green at −1: the decoder's exposure changes the color there. This is the designer's data for the revisit after M1; it is not a fail. Snapshots viewed: `$S/shots/g-leg1-0.png`, `g-leg1-m2.png`, `g-leg2-m1.png`, `g-leg2-0.png`.

**S6. Drag cost (debug script).** `$S/scriptB.txt`, `scriptD.txt`, with `print frames`, scrubbing 40 steps, 40 ms apart, on the 20 MP RW2 (and `scriptA.txt` on the 24 MP ARW):

```
adjust scrub exposure 0 2 40 40; print frames          positive: gain only
adjust scrub exposure 0 -2 40 40; print frames         below 0: decodes per frame
adjust scrub temperature 4000 9000 40 40; print frames white balance, the existing re-decode
```

Result at fit: positive Exposure 41 frames of 23 ms; Exposure 0 to −2 18 frames of about 100 ms (RW2), 12 frames of about 170 ms (ARW); White Balance 19 frames of about 100 ms. At 100 % (`zoomstep in` six times, `print viewport` magnification 1.000): positive Exposure 41 sharp frames of about 8.5 ms each; Exposure 0 to −2 and White Balance each 6 to 7 soft frames of about 580 ms ("decode settling"), with `region frame none` and `sharp 0` afterward, the same for both. So a negative-Exposure drag costs what a White Balance drag costs, and in this headless run neither shows a sharp 100 % frame afterward (the app is not the key window here); whether a real drag follows the hand is P1. Snapshots of the fit view, viewed: `$S/shots/arw-0.png` (as shot), `arw-m2.png` (−2 EV: dark, blue still blue, no blown areas), `rw2-100-m2.png` (RW2 at −2 EV, sky blue with detail).

**S7. Near-black observation (Q1).** `python3 -I $S/tools/worst.py <base> <other>` and `python3 -I $S/tools/dark.py <base> <other>` on the renders of S2, plus renders with `--color-space displayP3` and `proPhoto`.

**Safety.** After the runs: no `Gus` process running (`pgrep -x Gus` exit 1); no file under `~/Library/Application Support/Gus/Library` newer than the start of the session (`find -newer`); `git status` of the checkout clean before writing this file.

## For a person

Use a copy of the bundle with a scratch library, as the owner's sign-off command does; the 8 files under `$S/photos` (an ARW, a RW2, a RAF, a CR2, a JPEG) can be imported into it with `photobench import`, or use the owner's own copies.

- **P1 (B12; `status.md` manual check 1 and 2).** On a Sony, Panasonic or Fujifilm raw with bright areas (sky, white clothes, a lamp), open it in the loupe and drag Exposure by hand from 0 down to −2. Look for: it darkens from the very first step, with nothing jumping brighter at the start; highlight detail (cloud, fabric folds) comes back as it darkens; the picture follows the hand without long freezes (about 10 frames a second is expected at fit on a 20 to 24 MP raw, as with White Balance). Repeat at 100 % (zoom in with ⌘=): frames take about half a second while dragging, as White Balance does; check that the view sharpens after you let go. Midtones darken about 1.4 stops per −1 EV, so the slider is stronger below 0 than above; check that this reads as natural. Also drag Exposure above 0: it should feel as before, and highlights clip rather than roll off.
- **P2 (B5; `status.md` manual check 3 and 4).** Positive Exposure, Highlights, a JPEG and a Canon CR2 look as before (S2 shows them byte-identical to `develop`, so a quick look is enough). Highlights −1 on a bright raw still jumps brighter, as ruled (#354): do not report it.
- **P3 (B5, LibRaw).** If you have a raw the system decoder cannot read (a lossless-compressed Fujifilm X-E3 file, issue #161), drag Exposure below 0 on it and check it behaves as before (a plain 1-stop-per-EV gain, no jump). None of the files in the library used here goes to LibRaw, so only the settings-level tests cover it.
- **P4 (B11, DQ-5; there is no `review.md` for this bug fix, so it covers DQ-5's own manual check in `chromatic-aberration/design.md` §19, "Revisit after M1", and `status.md`'s last manual check).** On a system raw with colored edges (the bridge photo is good): pick a fringe (Color Fringes, eyedropper) at Exposure 0, then lower Exposure to −2. Leg 1: note whether the fringe comes back and on which kind of edge; show the Fringe Map (Adjust ▸ Show Fringe Map) and compare it with the map at 0; read the slot's swatch (it should stay as picked and not darken). S5 shows that high-contrast bright edges keep their white and medium-contrast dark edges (railing, deck) lose it at −2. Leg 2 (Revision 1): reset, set Exposure −1, pick a fringe, raise Exposure to 0, note whether it comes back and show the Fringe Map again. Report whether ordinary edits lose picks; if they do, DQ-5's option (d) becomes a follow-up.

## Follow-up

Reruns after fixes, and the owner's sign-off, will be recorded here. None yet.

### Owner's sign-off

Signed off by the owner on 2026-12-06 at commit c581ebc (the branch tip, `bug/raw-negative-exposure-brightens-highlights`), using the bundle copy `~/raw-exposure-qa/Gus.app` on a scratch `photobench` library, with no checks left open. The owner gave no separate ruling on Q1 (the near-black rise): it is signed off without one, and no follow-up is filed. Recorded by qa-tester at the main session's relay; the main session commits it.
