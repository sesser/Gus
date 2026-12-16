# Split state out of LibraryModel and AdjustmentEditor (part 1, the editor): QA

Owner: qa-tester. Date: 2026-12-16. Step 4 of `docs/WORKFLOW.md`.
Tested: `feature/split-library-model` at `f224776` (code-review pass 3; the
last source change is `1e7f672`), against `origin/develop` at `2c25e92` built
from a scratch export of that commit. On a Mac16,8 (14 cores), macOS 27.3
(26C62), the selected Xcode (Swift 6.4.4), macOS SDK 27.3. Both bundles record
minos 15.0, sdk 27.3 (`vtool -show-build`).

## Verdict

Passes. Part 1 is a refactor with no acceptance criteria of its own; the bar
is "the editor behaves as on develop" apart from what `status.md` names. Every
test and scripted check passed. In 20 scripted scenarios and 4 ad hoc scripts,
run on both bundles with the same scripts, everything the debug script can read matched develop
except one debug counter, which `status.md` names (develop asks for one more
render when a photo is left with a mask selected under the overlay, or with a
filled fringe slot's eyedropper armed). Nothing per-photo reached the next
photo, and everything on E-T13's list that a script can read survived. Three
checks are left for a person (P1 to P3).

## Acceptance criteria

There are no PRD criteria for part 1. The rows below are the bar from
`status.md` (behavior unchanged, plus the named exceptions) and the moves the
brief asked for. "Script" means the same script ran on the develop and branch
bundles, at least twice each, and the logs were diffed after timings,
histogram hashes, UUIDs and stack hashes were masked (see Scripts).

| # | What | How | Evidence | Result |
|---|------|-----|----------|--------|
| 1 | The app-layer tests, idle and under load | Test | `swift test --filter PhotoAppTests`: 10 of 10 runs "Test run with 58 tests in 8 suites passed" (3.685 to 3.858 s); 10 of 10 with 28 CPU-bound processes on 14 cores (10.283 to 10.572 s) | Pass |
| 2 | The full suite | Test | Run 1 hung in video export (#376; see Q-notes below), killed; run 2: "Test run with 2155 tests in 272 suites passed after 129.286 seconds with 1 known issue." and "Test run with 58 tests in 8 suites passed after 3.433 seconds." | Pass |
| 3 | Both bundles build | Test | `Scripts/build-app.sh all`: exit 0 (2 min 15 s) | Pass |
| 4 | The scripted suite | Test | `Scripts/test-app.sh --bundle build/Gus.app`: "test-app: 7 passed, 0 failed (34 s)" | Pass |
| 5 | (a) Leaving with a mask selected and its overlay on | Script | `a_mask`: on B, `live false`, no mask selected, overlay preference still on; back on A, the mask is there, not selected, live off. Snapshots of B and of A byte-identical to develop's. Only difference: the `renders` counter (row 16) | Pass |
| 6 | (a') Leaving with a filled fringe slot's eyedropper armed | Script | `a_fringe`: on B, `fringe picking none`, live off; same as develop apart from the counter (row 16) | Pass |
| 7 | (b) Leaving with the Sharpening Map shown | Script | `b_map`: on B the map is off (`asked false onScreen false`), live off; same as develop. Snapshots of B identical in 7 of 7 runs of each bundle; of A, 13 of 14 identical (row 18) | Pass |
| 8 | (b') The map over the mask overlay (R3) | Script | `b_mapoverlay`: overlay back on (`overlay true`) on B, map off; same as develop | Pass |
| 9 | (c) Leaving with Show Original on | Script | `c_original`: `original false` on B and on return to A; A keeps exposure 1; snapshot identical to develop | Pass |
| 10 | (d) Leaving during a crop | Script | `d_crop`: the crop is saved to A on leaving (A comes back with `rect x 0.1 y 0.1 w 0.6 h 0.6`), B has no crop session; same as develop | Pass |
| 11 | (e) Edit Spots with a waiting nudge (R1) | Script | `e_spots`: on leaving, Undo becomes "Move Spot" at once; A comes back with the spot at 0.5050,0.5000 (two nudges); B has Edit Spots off and no spots; same as develop. The R1 order change has nothing a script can read | Pass |
| 12 | (f) An edit, then leaving at once | Script | `f2_leave`: Undo "Debug exposure" on B; A comes back at 0.5 with a preview of its edit. `f2_undoOnB`: undoing from B gives A back 0, redo 0.5. `f2_drag` (leaving mid-drag): nothing saved, A at 0. `r4`: after leaving, only the unedited and last renditions are on disk (R4). All same as develop | Pass |
| 13 | (g) Leaving and coming back | Script | `g_return`, plus the "back to A" step of every scenario: values and masks as saved, no mask selected, no tool on. `g_same` (a rating changes the open photo's item): the visit is kept (mask still selected, live still on). Same as develop | Pass |
| 14 | (h) A failed save, then leaving | Script | `h2_fail` and `h_fail`: one warning "The change couldn't be saved. Photos are back to their saved values, and Undo and Redo were cleared.", Undo and Redo empty, A back at 0 on return, the next edit saves. `h_failstay` (restored while on A, then leaving) and `h_failmask` (a failed mask change) same as develop | Pass |
| 15 | Leaving during a detection; a flash (R2) | Script | `i_detect` (`detector hang`): pending detection gone on B, nothing added to A, no undo step. `j_flash`: the flash ends on leaving and the overlay is off on B. Same as develop | Pass |
| 16 | Named difference: fewer render requests on leaving | Script | `renders` (`debugRenderRequests`, printed by `print viewport` only) is 1 lower on the branch from the leave on, in `a_mask`, `a_fringe` and `h_failmask`, in every run: develop's `selectedMaskID = nil` / `pickingFringeSlot = nil` didSets ask for a render that #409 then drops. `showsLive` and everything else read the same. `status.md` names it ("fewer increments now") | Pass (expected) |
| 17 | Nothing per-photo leaks to the next photo | Script | On arrival at B, in every scenario: `live false`, `original false`, no mask selected, no pending detection, no flash, Edit Spots off, eyedropper off, map off, no crop. `k_raw` (DNG to JPEG and back): `decoder not raw wb state relative` on the JPEG, `decoder system wb state kelvin asShot 6502 K` back on the raw | Pass |
| 18 | What should outlive a photo survives (E-T13's list) | Script + Test | `keep`: the camera-matte override (still "forced"), the spot template (2%), the detector (a disc lands on B), the loupe's zoom; `a_mask`: the mask overlay preference. The rest of the 32 (counters, `frameRevision`, `brushTemplate`, `lastInputDate`, …) have no debug print: E-T9 and E-T13 | Pass |
| 19 | F2, F3 (tasks cancelled on leaving), E-T7 timing, C2 (memory released) | Test | E-T15 `endingAVisitCancelsEveryTaskAndToken`, E-T7, E-T16 `aQueuedSaveClearsItsOwnVisitAndDoesNotKeepIt`. No debug command can leave in the middle of these (see Not scripted) | Pass |
| 20 | How the arrival looks to a person | Person | P1 to P3 | Open |

**Not scripted, and why.** The debug script has no way to leave a photo in the
middle of: Auto Tone's measurement (`adjust auto` waits for it), Choose Source
Automatically (`spot source` waits), a hovered preset's alignment measurement
(F2), or a save held on the write chain (`failwrites` fails a write, it
doesn't hold one; E-T11). Nothing reads `frameRevision`, `brushTemplate` or
whether the left visit's memory was freed, and no command produces
`restoreSaved(.failure)` (a reload that finds an unreadable stack; E-T12).
These rest on E-T7, E-T9, E-T11, E-T12, E-T15 and E-T16. Transient frames
during the switch can't be captured: `snapshot` is taken after the wait, so
the in-between frames are P1.

## Findings

None for the engineer.

Run 1 of the full suite hung in the known video-export hang (#376): my
`swiftpm-testing-helper` (PID 13312, this worktree's `.build`) sat at 0% CPU
in `-[AVAssetReaderOutput copyNextSampleBuffer]` from `Transcode.pump`
(`VideoExporter.swift:330`) about 5 minutes after the last test line. I killed
it by PID; in that run PhotoAppTests passed ("58 tests in 8 suites passed
after 3.304 seconds"). Run 2 passed in full. Not caused by this branch (it
changes no PhotoCore code).

## Scripts

Every launch ran a copy of the bundle with the identifier
`me.sesser.gus.debugtest` (preferences deleted before and after each launch)
on a fresh scratch library: six photos from
`photobench generate --jpeg 4 --dng 2 --heic 0 --jpeg-size 1600x1067
--dng-size 1600x1067` (IMG_00001 to IMG_00004, RAW_00005, RAW_00006), copied
and imported per launch with `photobench import --imageio`. Always with
`--library-root`, never through `open`.

The launcher (`run.zsh <dev|branch> <name> <script>`):

```zsh
Q=<scratch>/qa
PB=<worktree>/.build/release/photobench
exe=$Q/$build/Gus.app/Contents/MacOS/Gus
lib=$Q/libs/$build-$name; masters=$Q/masters/$build-$name
rm -rf $lib $masters; cp -R $Q/photos $masters
$PB import --library-root $lib --source $masters --imageio > /dev/null
defaults delete me.sesser.gus.debugtest; rm -f ~/Library/Preferences/me.sesser.gus.debugtest.plist
$exe --library-root $lib --debug-script "$script" > $Q/logs/$build-$name.out 2> $Q/logs/$build-$name.err &
(killed after 180 s if still running; preferences deleted again after)
```

The scenarios (`scenarios.py`; `SHOT-` is replaced by a snapshot path, and
each `print mark_<tag>` is only a marker in the log):

```python
P = "await grid; focus 0; loupe; await loupe; await render; await keyboard; expect focus IMG_00001; tab adjust; "
D = ("print adjustments; print viewport; print sharpenmap; print masks; spots print; print fringe; print ml; "
     "print undo; print menustate; print frames; ")
def M(tag): return f"print mark_{tag}; "
def arrive(tag, who): return f"await loupe; await render; expect focus {who}; " + M(tag)

S = {
    "a_mask": P + "adjust mask add radial; adjust mask overlay on; await render; await writes; " + M("a1-A") + D
    + "key right; " + M("a2-now") + "print viewport; print masks; print adjustments; "
    + arrive("a3-B", "IMG_00002") + D + "snapshot SHOT-B.png; key left; " + arrive("a4-backA", "IMG_00001") + D
    + "snapshot SHOT-A.png; quit",
    "a_fringe": P + "adjust fringe fill 1 purple; await render; await writes; fringearm 1; " + M("af1-A")
    + "print fringe; print viewport; key right; " + M("af2-now") + "print fringe; print viewport; "
    + arrive("af3-B", "IMG_00002") + D + "key left; " + arrive("af4-backA", "IMG_00001") + "print fringe; quit",
    "b_map": P + "adjust amount 60; await render; await writes; sharpenmap on; await render; " + M("b1-A")
    + "print sharpenmap; key right; " + M("b2-now") + "print sharpenmap; print viewport; "
    + arrive("b3-B", "IMG_00002") + D + "snapshot SHOT-B.png; key left; " + arrive("b4-backA", "IMG_00001") + D
    + "snapshot SHOT-A.png; quit",
    "b_mapoverlay": P + "adjust mask add radial; adjust mask overlay on; adjust mask select none; adjust amount 60; "
    + "await render; await writes; sharpenmap on; await render; " + M("bo1-A") + "print sharpenmap; print masks; "
    + "key right; " + M("bo2-now") + "print sharpenmap; print masks; print viewport; "
    + arrive("bo3-B", "IMG_00002") + D + "key left; " + arrive("bo4-backA", "IMG_00001") + D + "quit",
    "c_original": P + "adjust exposure 1; await render; await writes; original on; await render; " + M("c1-A")
    + "print adjustments; print viewport; key right; " + M("c2-now") + "print adjustments; print viewport; "
    + arrive("c3-B", "IMG_00002") + D + "key left; " + arrive("c4-backA", "IMG_00001") + D
    + "expect adjust exposure 1; snapshot SHOT-A.png; quit",
    "d_crop": P + "adjust crop begin; adjust crop rect 0.1 0.1 0.6 0.6; adjust crop show; " + M("d1-A")
    + "print menustate; key right; " + M("d2-now") + "adjust crop show; print undo; "
    + arrive("d3-B", "IMG_00002") + "await writes; " + D + "key left; " + arrive("d4-backA", "IMG_00001")
    + "adjust crop show; " + D + "undo; await writes; await render; " + M("d5-undone") + "adjust crop show; print undo; quit",
    "e_spots": P + "spots on; spot add 0.5 0.5; await writes; spot select 1; spot nudge right hold; spot nudge right hold; "
    + M("e1-A") + "spots print; print undo; key right; " + M("e2-now") + "spots print; print undo; "
    + arrive("e3-B", "IMG_00002") + "await writes; spots print; " + D + "key left; " + arrive("e4-backA", "IMG_00001")
    + "spots print; print undo; undo; await writes; await render; " + M("e5-undone") + "spots print; print undo; quit",
    "g_return": P + "adjust exposure 0.3; await render; await writes; adjust mask add linear; await render; await writes; "
    + M("g1-A") + "print masks; print viewport; key right; " + arrive("g2-B", "IMG_00002") + "key left; "
    + arrive("g3-backA", "IMG_00001") + D + "print previews; quit",
    "g_same": P + "adjust mask add radial; adjust mask overlay on; await render; await writes; " + M("gs1-A")
    + "print masks; print viewport; print adjustments; key 3; await writes; " + M("gs2-rated")
    + "expect rating IMG_00001 3; print masks; print viewport; print adjustments; print frames; quit",
    "h_fail": P + "failwrites all; adjust exposure 0.7; key right; " + arrive("h1-B", "IMG_00002")
    + "await writes; failwrites off; print messages; print undo; " + D + "key left; " + arrive("h2-backA", "IMG_00001")
    + "expect adjust exposure 0; print previews; " + D + "quit",
    "h_failstay": P + "failwrites all; adjust exposure 0.7; await writes; await render; failwrites off; " + M("hs1-A")
    + "print messages; print adjustments; print undo; key right; " + arrive("hs2-B", "IMG_00002") + D
    + "key left; " + arrive("hs3-backA", "IMG_00001") + "expect adjust exposure 0; " + D + "quit",
    "h_failmask": P + "adjust mask add radial; adjust mask overlay on; await render; await writes; failwrites all; "
    + "adjust mask set exposure 1; key right; " + arrive("hm1-B", "IMG_00002") + "await writes; failwrites off; "
    + "print messages; print masks; print undo; print viewport; key left; " + arrive("hm2-backA", "IMG_00001")
    + "print masks; print adjustments; quit",
    "i_detect": P + "adjust mask detector hang; adjust mask detect subject; " + M("i1-A") + "print masks; key right; "
    + M("i2-now") + "print masks; " + arrive("i3-B", "IMG_00002") + "await writes; print masks; print undo; key left; "
    + arrive("i4-backA", "IMG_00001") + "print masks; print adjustments; adjust mask detector disc; "
    + "adjust mask detect subject; await writes; " + M("i5-landed") + "print masks; print undo; quit",
    "j_flash": P + "adjust mask detector disc; adjust mask detect subject; " + M("j1-A") + "print masks; key right; "
    + M("j2-now") + "print masks; print viewport; " + arrive("j3-B", "IMG_00002") + "await writes; print masks; "
    + "print undo; key left; " + arrive("j4-backA", "IMG_00001") + "print masks; quit",
    "k_raw": "await grid; focus 4; loupe; await loupe; await render; await keyboard; expect focus RAW_00005; tab adjust; "
    + M("k1-raw") + "print ml; print adjustments; key left; " + M("k2-now") + "print ml; "
    + arrive("k3-jpeg", "IMG_00004") + "print ml; " + D + "key right; " + arrive("k4-raw", "RAW_00005")
    + "print ml; quit",
    "f2_leave": P + "adjust exposure 0.5; focus 1; " + M("f1-now") + "print adjustments; print undo; "
    + arrive("f2-B", "IMG_00002") + "await writes; expect undo Debug exposure; " + D + "print previews; focus 0; "
    + arrive("f3-backA", "IMG_00001") + "expect adjust exposure 0.5; expect undo Debug exposure; expect preview yes; "
    + "print previews; " + D + "quit",
    "f2_undoOnB": P + "adjust exposure 0.5; focus 1; " + arrive("fu1-B", "IMG_00002") + "await writes; "
    + "expect undo Debug exposure; undo; await writes; await render; " + M("fu2-undone")
    + "expect undo -; expect redo Debug exposure; print adjustments; print viewport; print previews; focus 0; "
    + arrive("fu3-backA", "IMG_00001") + "expect adjust exposure 0; expect preview yes; print previews; " + D
    + "redo; await writes; await render; expect adjust exposure 0.5; expect preview yes; print undo; quit",
    "f2_drag": P + "adjust scrub exposure 0 1 6 16 hold; " + M("fd1-A") + "print adjustments; focus 1; " + M("fd2-now")
    + "print adjustments; print viewport; " + arrive("fd3-B", "IMG_00002") + "await writes; print undo; " + D
    + "focus 0; " + arrive("fd4-backA", "IMG_00001") + "expect adjust exposure 0; print undo; " + D + "quit",
    "f2_intermediate": P + "adjust exposure 0.3; await render; await writes; adjust exposure 0.6; await render; await writes; "
    + "focus 1; " + arrive("fi1-B", "IMG_00002") + "await writes; focus 0; " + arrive("fi2-backA", "IMG_00001")
    + "expect adjust exposure 0.6; expect preview yes; print previews; undo; await writes; await render; "
    + M("fi3-undone") + "expect adjust exposure 0.3; print previews; print viewport; quit",
    "h2_fail": P + "failwrites all; adjust exposure 0.7; focus 1; " + arrive("h1-B", "IMG_00002")
    + "await writes; failwrites off; print messages; expect undo -; expect redo -; " + D + "focus 0; "
    + arrive("h2-backA", "IMG_00001") + "expect adjust exposure 0; print previews; " + D
    + "adjust exposure 0.4; await render; await writes; expect undo Debug exposure; quit",
}
```

The `f2_*` scenarios move with `focus` instead of `key`: the script wraps
`key` (and `adjust`) in an undo group, and an arrow that changes nothing
leaves an empty, unnamed Undo step, on develop as on the branch (`undoprobe`
below). Scripts that leave with a save owed (crop, nudge) keep `key`, since
that save needs the group. First versions of `f_leave`, `f_undoOnB` and
`f_drag` with `key` failed on that empty step on both bundles alike (for
example `debug-script: FAILED expect undo: expected 'Debug exposure', actual
''`), and were replaced by the `f2_*` ones.

Ad hoc scripts (same prefix `P` unless shown):

- `undoprobe`: `await grid; focus 0; loupe; await loupe; await render; await
  keyboard; print undo; tab adjust; print undo; adjust exposure 0.5; print
  undo; await render; await writes; print undo; key right; print undo; await
  loupe; await render; await writes; print undo; quit`. Both bundles: `-`,
  `-`, `Debug exposure`, `Debug exposure`, `''`, `''`.
- `tmap`, `tmapov` (4 runs each per bundle): `b_map`'s and `b_mapoverlay`'s
  set-up, then `key right; print mark_t80; T; wait 0.1; print mark_t180; T;
  wait 0.3; print mark_t480; T; await render; print mark_settled; T; quit`
  with `T` = `print adjustments; print sharpenmap; print viewport;`.
- `r4` (2 runs per bundle): `await grid; focus 0; loupe; await loupe; await
  render; await keyboard; adjust exposure 0.3; await render; await writes;
  await loupe; adjust exposure 0.6; await render; await writes; await loupe;
  print previews; focus 1; await loupe; await render; await writes; wait 2;
  quit`, then the files under `Previews/v15` listed.
- `keep` (2 runs per bundle): `await grid; focus 0; loupe; await loupe; await
  render; await keyboard; tab adjust; adjust mask camerastate all found; spots
  overlay off; spots on; spot add 0.3 0.3; await writes; spot set size 2;
  spots off; await writes; adjust mask detector disc; zoom; await render;
  print mark_L1-A; print masks; spots print; print viewport; key right; await
  loupe; await render; expect focus IMG_00002; print mark_L2-B; print masks;
  spots print; print viewport; adjust mask detect subject; await writes; await
  render; print mark_L3-detected; print masks; spots on; spot add 0.6 0.6;
  await writes; spots print; quit`.

**What they showed.** Each scenario ran 2 times per bundle (`b_map` 5),
alternating develop and branch. Every launch exited 0 apart from the replaced
`f_*` ones. After masking, the develop-to-branch diffs held only:

- the `renders` counter (row 16), the same in every run;
- lines that also differ between two runs of the same bundle: `ml preview
  cached`/`disk preview` (whether a rendition was on disk yet), `frame N …
  decode running|settling`, `soft current`/`soft behind`, `menustate key
  true|false` (whether macOS made the window key), and the loupe's fit
  animation caught at different steps;
- in `b_map` and `b_mapoverlay`, 80 ms after the key: the Sharpening Map
  toggle still listed (off, disabled) and the loupe not yet fitted on the
  branch where develop's had moved on, in both of the first two runs.
  `tmap`/`tmapov` showed it is timing: the lingering toggle at 80 ms appeared
  in a develop run and a branch run, the half-fitted loupe on either, and by
  480 ms all 16 runs read the same.

Snapshots (content area only; the glass panes are blank by design): 19 of 20
develop/branch pairs byte-identical. `branch-b_map-1-A.png` differed from
develop's in 1,581,243 of 18,163,200 channels (largest difference 45 of 255),
looking the same to the eye: most likely the draft frame of the sharpened
photo before the full-quality one. 5 more runs of each bundle gave 10
identical snapshots, so it was 1 of 7 branch runs and 0 of 7 develop runs.
I take it as timing; with these counts I can't rule out a small rate on the
branch only.

## For a person

No design review exists for part 1, so these cover no M-number. Nothing here
needs VoiceOver, another macOS or an HDR display.

Launch (zsh; rebuilds and re-copies, so a later run picks up new commits):

```zsh
cd /Users/randy/Projects/Gus/.claude/worktrees/agent-a1ece0c661183030f && Scripts/build-app.sh && rm -rf ~/gus-404-qa && mkdir -p ~/gus-404-qa && cp -R build/Gus.app ~/gus-404-qa/Gus.app && plutil -replace CFBundleIdentifier -string me.sesser.gus.qa404 ~/gus-404-qa/Gus.app/Contents/Info.plist && codesign --force --deep --sign - ~/gus-404-qa/Gus.app && swift run -c release photobench generate --output ~/gus-404-qa/photos --jpeg 6 --dng 4 --heic 0 --jpeg-size 4000x3000 --dng-size 4000x3000 && swift run -c release photobench import --library-root ~/gus-404-qa/library --source ~/gus-404-qa/photos && open -n ~/gus-404-qa/Gus.app --args --library-root ~/gus-404-qa/library
```

To launch it again later on the same library:
`open -n ~/gus-404-qa/Gus.app --args --library-root ~/gus-404-qa/library`.
Remove it afterwards with `rm -rf ~/gus-404-qa`.

- **P1. Arriving with masking on.** Open a photo in the loupe, Adjust tab.
  Add a radial mask and turn the mask overlay on, keep the mask selected, then
  press → several times, slowly and then quickly. Then fill Color Fringes slot
  1 with Purple, arm its eyedropper and press → again. Look for: each photo
  arrives without a flash of the previous photo's overlay or a switch to a
  draft frame and back; the overlay setting stays on; no mask is selected on
  the new photo; ← brings back the first photo with its mask, not selected.
  It should look as it does in your current build.
- **P2. Quick moves through mixed photos with the inspector open.** With the
  Adjust tab showing, hold → over the four DNGs and six JPEGs (big enough to
  load visibly). Then drag Exposure, release it and press → at once. Look for: each photo's own values in
  every row (Temperature in K on the DNGs, the relative scale on the JPEGs,
  the machine learning check box only on DNGs), no row showing the previous
  photo's value even briefly, and no stutter compared with before. The edit
  made just before leaving is on that photo when you come back, and Edit ▸
  Undo names it.
- **P3. Leaving with a view mode on.** Turn on Sharpening Map (with Amount
  above 0), press →, ←. Then turn on Show Original, press →, ←. Then Edit
  Spots, option-arrow a spot twice, press → at once. Look for: the map and Show
  Original are off on the next photo and when you come back, with the mask
  overlay back if it was on before the map; the nudged spot stays where you
  left it and Edit ▸ Undo says "Undo Move Spot".

## Not filed

- The debug script's undo group around `key` and `adjust` leaves an empty,
  unnamed Undo step when the command changes nothing (an arrow in the loupe, a
  held scrub). The same on develop, and only in scripted launches; noted
  because a check of Undo after `key right` needs `focus` instead.
- One loupe snapshot of 14 of the same frame differed (a draft frame,
  probably); see Scripts. Timing, as far as 14 runs can show.
- The full run's video-export hang (#376) happened again (run 1); already
  tracked.

## Follow-up

No findings to confirm.

**Sign-off, 2026-12-16 (relayed by the main session).** The main session
prepared a scratch copy at `~/gus-qa404`: a bundle built from this branch at
09:15 (source head `1e7f672`, tests head `709df48`) and a scratch library of
6 JPEGs and 4 DNGs. The owner launched it themself on that scratch library,
removed it about two minutes later, and answered "Sign off". They did not say
what P1 to P3 showed, so P1, P2 and P3 stay open (not recorded as observed or
passed). Nothing else was run at sign-off.

Checks left open: P1, P2, P3.
