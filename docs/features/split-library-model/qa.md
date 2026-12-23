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

# Part 2: History, presets and the loupe's display state

Owner: qa-tester. Date: 2026-12-16. Step 4 of `docs/WORKFLOW.md`.
Tested: `feature/split-library-model-part2` at `8581076` (8 commits on
`develop` at `7d4f224`), against a bundle built from `7d4f224` in a scratch
tree. Mac16,8, macOS 27.3 (26C62), SDK 27.3, Swift 6.4.4. Both bundles record
minos 15.0, sdk 27.3. The screen here has no extended range (potential 1.0).

## Verdict (part 2)

Passes. Every scripted scenario printed the same lines on the branch as on
`develop`, run twice on each, and all the tests pass. There is one small
finding, Q1, in the debug script's `history` print. It is on `develop` too and
nobody using the app sees it. The History bug the engineer reported is
reproduced: it happens on both builds and is not this branch's to fix (see
**History list after edits with the inspector hidden**).

## Acceptance criterion: nothing the person can see or do changed

| # | Area | How | Evidence | Result |
|---|------|-----|----------|--------|
| 21 | App models, all of them | Test | `swift test --filter PhotoAppTests`: 10 of 10 idle runs, "69 tests in 11 suites passed" (3.8 to 4.0 s). 10 of 10 runs under 28 `yes` processes, passed (11.0 to 11.5 s) | Pass |
| 22 | Whole suite | Test | `perl -e 'alarm 1500; exec @ARGV' swift test`, exit 0: "2155 tests in 272 suites passed after 130.831 seconds with 1 known issue", app tests "69 tests in 11 suites passed". The #376 hang did not happen | Pass |
| 23 | Scripted app suite | Script | `Scripts/test-app.sh --bundle build/Gus.app`: "7 passed, 0 failed (33 s)" | Pass |
| 24 | History: open and close, the list after edits, revert, undo and redo, another photo, the grid | Script | `h_flow`: same as develop | Pass |
| 25 | Presets: save, replace by the same name, a trimmed name, export one and all, delete, import, apply as one undo step, preview, the manager's list and thumbnail views | Script | `p_flow`: same as develop. The exported `.guspreset` files decompress (xz) to the same JSON on both builds once ids are masked (601 and 338 characters) | Pass |
| 26 | Presets: update, rename a collection, delete a collection | Test | `The preset library/savingAndManagingPresets` (these exist only as buttons in the manager sheet, and the debug script has no command for them) | Pass |
| 27 | The manager sheet, the Report page, and the one-sheet rule with Export | Script | `p_sheets` and `p_wait`: same as develop. A pack imported while Export is up waits (`waits true`), and after `export close` the manager opens on the Report page. The unit tests can't reach that last step (`modalDidClose`) | Pass |
| 28 | Loupe zoom: Fit, Actual Size, steps in and out, the zoom on another photo | Script | `l_flow`: same as develop | Pass |
| 29 | Comparison: enter, History hidden while comparing, walk with →, linked zoom, switch the active pane, unlink, stop | Script | `l_flow`: same as develop | Pass |
| 30 | HDR status and the gain-map report's printed state: the HDR setting on and off, the display overrides (4, sdr, flat, 2.5), `hdr fail`, a comparison including the float DNG | Script | `l_hdr`: same as develop | Pass, limited: this screen has no extended range and there is no gain-map photo (photobench can't write one), so only the printed state is compared. The rendering paths are covered only by `The loupe's display state` and the HDR suites |

I did not mutate the eleven part 2 tests (`Tests/PhotoAppTests/LibraryPanelTests.swift`)
myself. The engineer and the code review checked them by mutation (code review
C4 and C5, fixed in `e74919a`).

## History list after edits with the inspector hidden

**Reproduced, on both builds, with the same output each time.** It happens
when the edits are made **while the inspector is hidden**. The engineer's
script (fresh preferences, which leave the inspector hidden, then exposure and
contrast each awaited to `writes`, then `history open`) listed 1 entry instead
of 2 in 3 of 3 runs on each build, and still 1 two seconds later.

**The model's count and the table's count agree** (the reviewer's question):
`entries 1 … rows 1`, and the row drawn is "Debug exposure". The second
entry is missing from the model's list (`history.list`), so
`HistoryTable.updateNSView` is not where it goes wrong. While the inspector is
hidden the list loads once, after the first edit, and later edits don't reload
it.

Variants, two runs on each build (entries/rows at each `history` print):

| Variant | develop | branch |
|---|---|---|
| Inspector shown and History open first, then 2 edits | 2/2 | 2/2 |
| Inspector shown, History collapsed, 2 edits, then open | 2/2 | 2/2 |
| Inspector hidden, 1 edit, then open | 1/1 | 1/1 |
| Inspector hidden, 2 edits, then open | 1/1 | 1/1 |
| Inspector hidden, 3 edits, then open | 1/1 | 1/1 |
| Hidden, 2 edits, then `inspector on`, then open | 1/1 | 1/1 |
| Hidden, 2 edits, to another photo and back, then open | 1/1 | 1/1 |
| Hidden, 2 edits with 1.5 s between, then open | 1/1 | 1/1 |
| Hidden, 2 edits, open, then a 3rd edit | 3 entries | 3 entries |

Applying two presets with the inspector hidden (`preset apply A`, then `B`, on
a second photo, after editing the first) goes further wrong, 3 of 3 runs on
each build. The panel stays `loading` and still holds the **first photo's**
entry, before and after `history open` and 5 s later. Moving to another photo
and back with the panel open loads it correctly: "Apply Preset B", "Apply
Preset A". In short, only an edit or a move to another photo made while the
panel is open brings the list up to date. Showing the panel does not.

Not checked: whether the same thing happens with the app active and someone
using the menus (scripted launches are never the active app). That is P4.

## Findings (part 2)

- **Q1. The debug script's `history` print can crash the app.**
  `DebugHistoryCommands.printState` (line 46) asks the table for
  `view(atColumn: 0, row: index, makeIfNecessary: true)` for every **model**
  entry. When the model holds more entries than the table has rows yet, AppKit
  raises an `NSTableViewException` (`-[NSTableRowData rowViewAtRow:createIfNeeded:]`,
  in the unified log). The exception unwinds through Swift, and the app dies
  later with SIGSEGV (crash reports show it in `LoupeController.headroomReading`,
  which only happens to be on the stack) or SIGTRAP.
  - Steps: the "hidden, 2 edits, open, 3rd edit" variant above, ending in
    `history wait; history`.
  - Expected: the print shows `rows 1` and only the rows the table has.
  - Actual: exit 139 in 5 of 6 runs on each build. "Inspector shown, History
    open first, 2 edits, `history wait; history`" crashed 2 of 6 times on
    develop and 4 of 6 on the branch. All three crash reports from the first
    runs are from the branch, so I reran both builds six times each.
  - Ruling: the same on develop, and the table does catch up (a later print
    showed 3/3). The fix is to print `drawn` only for `index <
    table.numberOfRows`. It is about one line in a file this branch touches, and
    it makes a History check that prints right after an edit fail one run in
    three or more. Under **Follow-ups**, rule 1, that makes it a finding for
    the engineer. Nobody using the app can see it, so it does not block the
    acceptance criterion.

No Design questions or Requirements issues.

## Scripts (part 2)

Every launch ran the copy's executable directly (never activated):
`<copy>/Gus.app/Contents/MacOS/Gus --library-root <scratch library>
--debug-script "<script>"`. The copy had the bundle id
`me.sesser.gus.debugtest` and an ad hoc signature, and the launch was killed
after 180 s if it was still running. Each launch got a fresh library imported
by `photobench import --imageio` from a fresh copy of the masters: IMG_00001
to 4 (JPEG), RAW_00005 and 6 (DNG, 1600x1067), and HDR_00007 (a float DNG,
`photobench merge --format dng` from a raw bracket). Preferences were deleted
before and after each launch. The scenarios ran twice on each build,
alternating. A diff masked timings, histogram hashes, UUIDs, dates and times,
build names in paths, and 12-digit render hashes. Every scenario diffed to 0
lines between builds and between runs. `OUT/` is a fresh folder per run.
`PF/Broken.lnpc` is a file containing "just text".

`h_flow`:

```
await grid; focus 0; loupe; await loupe; await render; await keyboard; inspector on;
tab adjust; history open; history wait; history; adjust exposure 0.5; await render;
await writes; adjust contrast 20; await render; await writes; history wait; history;
print menustate; history revert 1; await writes; await render; history wait; history;
print adjustments; print undo; undo; await writes; await render; history wait; history;
print adjustments; print undo; redo; await writes; await render; history wait; history;
print adjustments; print undo; history close; history; print menustate; history open;
history wait; history; focus 1; await loupe; await render; history wait; history; focus 0;
await loupe; await render; history wait; history; grid; await grid; history; print menustate;
quit
```

Shown on both: 2 entries after the edits, then "Revert to “Debug exposure”",
"Undo Revert …" and "Redo Revert …" each listed, with Undo and Redo named to
match. Closing keeps the list. Reopening takes the keyboard. Another photo
lists empty, and coming back lists 5.

`p_flow`:

```
await grid; focus 0; loupe; await loupe; await render; await keyboard; inspector on;
tab adjust; adjust exposure 0.5; await render; await writes; preset save Bright; preset;
adjust contrast 20; await render; await writes; preset save Bright; preset;
preset save Trim Me ; preset; preset export OUT/all.guspreset;
preset export OUT/bright.guspreset Bright; preset delete Bright; preset;
preset import OUT/bright.guspreset; preset; preset import OUT/all.guspreset; preset; focus 1;
await loupe; await render; preset apply Bright; await writes; await render; print adjustments;
print undo; undo; await writes; await render; print adjustments; preset preview Bright;
print adjustments; preset previewend; print adjustments; preset view list;
preset view thumbnails; preset view list; preset sheets; quit
```

Shown on both: "Bright [Tone]" kept as one preset when saved again, and
"Trim Me [Tone]" saved without the trailing space. Imports gave
"Presets imported: 1", then 2. Undo was named "Apply Preset Bright", and
preview went live and back.

`p_sheets`:

```
await grid; focus 0; loupe; await loupe; await render; await keyboard; preset window;
preset sheets; preset close manager; preset sheets; preset reportpage; preset sheets;
preset report; preset close manager; preset sheets; export window; preset sheets;
preset import PF/Broken.lnpc; preset sheets; preset report; export close; wait 1.5;
preset sheets; preset report; preset close manager; preset sheets; adjust exposure 0.5;
await render; await writes; preset save Bright; preset export OUT/b.guspreset Bright;
preset delete Bright; preset summary OUT/b.guspreset; preset sheets; print messages;
preset close summary; preset sheets; preset; preset delete Bright; export window;
preset summary OUT/b.guspreset; preset sheets; export close; wait 1.5; preset sheets;
preset close summary; preset sheets; quit
```

`p_wait`:

```
await grid; focus 0; loupe; await loupe; await render; await keyboard; export window;
preset sheets; preset summary PF/Broken.lnpc; preset sheets; preset report; export close;
wait 1.5; preset sheets; preset report; preset close manager; preset sheets;
preset summary PF/Broken.lnpc; preset sheets; preset report; preset close manager;
preset sheets; quit
```

Shown on both:
- Over Export, the pack's report waits (`page report waits true attached 1`).
  After `export close` the manager is up on the Report page ("Nothing was
  imported. … Broken.lnpc: Not a preset pack.").
- Without Export it opens at once.
- A plain import (`preset import`) of the same file while Export is up has no
  summary path, so the report is kept (`preset report` prints it) and no sheet
  opens.
- A preset summary shown over Export stays attached after Export closes.

`l_flow`:

```
await grid; focus 0; loupe; await loupe; await render; await keyboard; inspector on;
print viewport; zoom; await render; print viewport; print menustate; zoom; await render;
print viewport; zoomstep in; wait 0.6; print viewport; zoomstep in; wait 0.6; print viewport;
zoomstep out; wait 0.6; print viewport; zoom; wait 0.6; print viewport; focus 1; await loupe;
await render; print viewport; grid; await grid; focus 0; key shift+right; compare animate off;
compare on; wait 1; print compare; history; print menustate; key right; wait 1; print compare;
compare link on; zoom; wait 0.8; print compare; compare active switch; wait 0.5; print compare;
compare link off; zoom; wait 0.8; print compare; compare off; wait 1; print compare;
print viewport; print menustate; quit
```

Shown on both:
- Magnification 0.745 at Fit, 1.000 at Actual Size.
- The comparison opened on IMG_00002 and IMG_00003, and → walked the right
  pane to IMG_00004.
- Linked zoom took both panes to 1.000. Switching made the left pane active.
- Unlinked zoom changed only the active pane.
- History was `absent` while comparing.
- `compare off` returned to the loupe with the selection kept.

`l_hdr`:

```
await grid; hdr display 4; focus 6; loupe; await loupe; await render; print hdr; hdr off;
wait 0.5; print hdr; hdr on; wait 0.5; print hdr; hdr display sdr; wait 0.5; print hdr;
hdr display flat; wait 0.5; print hdr; hdr display 2.5; hdr fail on; focus 5; await loupe;
await render; print hdr; focus 6; await loupe; await render; print hdr; grid; await grid;
focus 5; key shift+right; compare animate off; compare on; wait 1.5; print compare; key right;
wait 1; print compare; compare off; wait 1; print compare; focus 6; loupe; await loupe;
await render; print hdr; quit
```

Shown on both:
- The setting went on and off.
- "allowed now" read 4.00, then none (sdr and flat), then 2.50.
- "loupe headroom none" throughout, because the screen has no extended range.
- The comparison showed HDR_00007 and RAW_00006. → at the last photo stayed
  put.

The History variants used the prefix `await grid; focus 0; loupe; await loupe;
await render; await keyboard;`. An edit was `adjust exposure 0.5` (then
`adjust contrast 20`, then `adjust saturation 10`), each followed by `await
render; await writes; history;`. Opening was `history open; history wait;
history;`. The preset variant:

```
await grid; focus 0; loupe; await loupe; await render; await keyboard; adjust exposure 0.5;
await render; await writes; preset save A; adjust exposure 0; adjust contrast 20;
await render; await writes; preset save B; history; focus 1; await loupe; await render;
history; preset apply A; await writes; await render; history; preset apply B; await writes;
await render; history open; wait 5; history; focus 2; await loupe; await render; wait 2;
history; focus 1; await loupe; await render; wait 2; history; quit
```

## For a person (part 2)

One check. There is nothing on HDR displays, VoiceOver or older macOS.

Build a scratch copy and launch it on a scratch library (run in zsh from the
worktree; the copy's own preferences start with the inspector hidden):

```zsh
cd /Users/randy/Projects/Gus/.claude/worktrees/agent-a1ece0c661183030f && Scripts/build-app.sh && rm -rf ~/gus-404p2-qa && mkdir -p ~/gus-404p2-qa && cp -R build/Gus.app ~/gus-404p2-qa/Gus.app && plutil -replace CFBundleIdentifier -string me.sesser.gus.qa404p2 ~/gus-404p2-qa/Gus.app/Contents/Info.plist && codesign --force --deep --sign - ~/gus-404p2-qa/Gus.app && swift run -c release photobench generate --output ~/gus-404p2-qa/photos --jpeg 6 --dng 4 --heic 0 && swift run -c release photobench import --library-root ~/gus-404p2-qa/library --source ~/gus-404p2-qa/photos && open -n ~/gus-404p2-qa/Gus.app --args --library-root ~/gus-404p2-qa/library
```

Again later: `open -n ~/gus-404p2-qa/Gus.app --args --library-root ~/gus-404p2-qa/library`.
Remove it afterwards with `rm -rf ~/gus-404p2-qa` and `defaults delete me.sesser.gus.qa404p2`.

- **P4. History after edits made with the inspector hidden.** This is the bug
  above, on screen. It is not a check of this branch: the scripts show the
  branch behaves the same as develop.
  1. Open a photo in the loupe.
  2. If the inspector shows, choose View ▸ Hide Inspector.
  3. Choose Adjust ▸ Auto Tone, then Adjust ▸ Reset All Adjustments.
  4. Choose View ▸ Show History.

  Look for: does the list show both steps (Reset All Adjustments, Auto Tone),
  or only Auto Tone, or a list that never finishes loading? Then press → and
  ← and see whether it shows both. This tells whether the proposed issue
  happens in normal use or only in scripted launches.

## Not filed (part 2)

- Right after `history wait`, the History table can show fewer rows than the
  model has entries, for a moment. The table takes the entries on its next
  update, and it caught up at the next print. That is timing in scripted
  checks and is the cause of Q1's crash, not something a person sees.
- The crash reports from Q1 name `LoupeController.headroomReading`. That is
  where the unwound exception surfaced, not a fault in the loupe.
- `print undo` and the empty undo step after `key`, noted in part 1, are
  unchanged.

# Part 2, recheck: Q1

Date: 2026-12-16, 14:52 to 15:23, one sitting, on the same Mac (no
other builds or test runs were going during the launches). Three bundles were
built, each with exit 0, minos 15.0, sdk 27.3:

| Name | Built from |
|---|---|
| **head** | the worktree at `59b4fc0c` (the fix is `a08890f1`, and the third code-review pass came after it) |
| **pre** | `8581076` (the part 2 head before the fix), in a scratch tree |
| **dev** | `develop` at `7d4f224`, in a scratch tree |

The pre-fix source has no `index < $0.numberOfRows` guard, and HEAD has it.
Each bundle was copied with the identifier `me.sesser.gus.debugtest`, signed
ad hoc, and run only by its executable with `--library-root` on a fresh
scratch library. Launches were never activated, and preferences were deleted
before and after each one. The masters are the same set as part 2,
regenerated: 4 JPEGs and 2 DNGs at 1600x1067, plus a float DNG merged from a
raw bracket.

## Q1: Fixed

The two variants that crashed, 10 runs each per build, alternating pre and
head:
- **v3**: hidden inspector, 2 edits, `history open; history wait; history`, a
  3rd edit (`adjust saturation 10; await render; await writes; history`), then
  `history wait; history`.
- **v0**: inspector shown and History opened first, then 2 edits, each
  followed by `history`, then `history wait; history`.

| Variant | Build | Clean exits | Runs where the table was short at a print | Runs that printed `drawn -` for a row the table lacks |
|---|---|---|---|---|
| v3 | pre | 1 of 10 (9 × exit 139) | 9 | 0 (it crashed instead) |
| v3 | head | **10 of 10** | 10 | **10** |
| v0 | pre | 8 of 10 (2 × exit 139) | 2 | 0 (it crashed instead) |
| v0 | head | **10 of 10** | 3 | **3** |

Every pre-fix run whose table was short at a print crashed (11 of 11). Every
fixed run with a short table exited 0 (13 of 13). In each of those, the
`state` line read `entries 3 … rows 1` (or `entries 2 … rows 1`), the rows
the table lacked printed `drawn -`, and the next print showed the table caught
up (`3/3`, `2/2`). For example, head v3 run 1:

```
history state entries(3) … entries 3 table true rows 1 enabled true keyboard true
history row 0 Debug saturation | … drawn ✓ Debug exposure | 3:03 PM
history row 1 Debug contrast | … drawn -
history row 2 Debug exposure | … drawn -
history state entries(3) … entries 3 table true rows 3 enabled true keyboard true
```

Row 0's `drawn` is the table's row 0 at that moment, which is still the older
entry. The state line's counts show the mismatch. This is the engineer's
stated behavior.

**Correction to part 2.** The short table, and the crash, come at the
`history` print **right after an edit's `await writes`**, not after `history
wait`. In v3 it is the 4th print, right after the 3rd edit. In v0 it is the
3rd print, right after the 2nd edit. The print after `history wait` always
showed the table caught up. The part 2 text ("Right after `history wait`" in
**Not filed**, and Q1's steps "ending in `history wait; history`") should be
read that way. Whether the engineer's 21 unfixed runs printed right after the
edit is for them to say. Here the pre-fix bundle crashed 9 times in 10 on v3.

One launcher problem of my own, corrected before the counted runs: the first
attempt's timeout helper kept the output pipe open for 3 minutes per launch.
Only 3 of its launches finished (pre 139, head 0, pre 139), and they are not
counted above. The helper was stopped by PID, and the launcher was fixed and
checked to leave nothing behind.

## Normal case unchanged

The six part 2 scenarios ran twice on dev and on head, alternating, with the
same masking as part 2. The scripts are verbatim in **Scripts (part 2)**.

- `h_flow`, `p_flow`, `p_sheets`, `l_hdr`, `p_wait`: 0 lines differ between
  builds and 0 between runs.
- No `drawn -` appears in `h_flow` on either build, because the table had
  every row at each print.
- The exported `.guspreset` files decompress to the same JSON on both builds
  once ids are masked (601 and 338 bytes).
- `l_flow` differs by timing only, on both builds alike. I ran it 6 times on
  each build.
  - The second and third viewport prints (`zoom; await render; print
    viewport`, which catch the zoom animation mid-way) read magnification
    0.788, 0.795, 0.795, 0.805, 0.807 and 0.844 on dev, and 0.790, 0.791,
    0.791, 0.797, 0.799 and 0.807 on head.
  - The 2.000 print's visible origin was 0.1251 or 0.1246, and `nearest` was
    true or false, on both builds.
  - With magnification, visible origin and `nearest` masked, every line is
    equal.
  - In part 2's runs, those prints happened to come before the animation
    began (0.745 throughout).

## Tests

- `swift build --build-tests` at `59b4fc0c`: exit 0, no warnings or errors
  shown.
- `perl -e 'alarm 600; exec @ARGV' swift test --skip-build --filter
  PhotoAppTests`: 5 of 5 runs passed, "69 tests in 11 suites passed" (3.692
  to 3.794 s).
- `Scripts/test-app.sh --bundle build/Gus.app` (head): "7 passed, 0 failed
  (32 s)".
- The full `swift test` was not rerun. The fix is in a debug-script file only.

## After the recheck

- No Gus process was running.
- The owner's library had 0 files newer than the start (14:52:25).
- The `me.sesser.gus.debugtest` preferences are deleted.
- No helper processes were left.
- The scratch folder (three bundles, two source trees, libraries, logs) is
  deleted.
- `build/Gus.app` in the worktree is the usual gitignored build output.

Q1: Fixed. No findings open. P4 and its launch command are unchanged.

**Sign-off, part 2, 2026-12-16 (relayed by the main session).** The main
session prepared a scratch copy at `~/gus-qa404p2` (the bundle built from
source head `a08890f1`, a scratch library of 6 JPEGs and 4 DNGs) and gave the
launch command for P4. The owner answered "Sign off, file bug". They did not
say whether they ran P4 or what it showed, so P4 stays open (not recorded as
observed or passed). The History bug is filed as #415 (Bug). Nothing else was
run at sign-off.

Checks left open: P4 (now part of #415).

# Part 3: keyword suggestions, folder import and sidecar sync

Owner: qa-tester. Date: 2026-12-16, 20:10 to 21:15. Step 4 of `docs/WORKFLOW.md`.
Tested: `feature/split-library-model-part3` at `05345552` (8 commits on
`develop` at `a5b567ef`), against a bundle built from `a5b567ef` in a scratch
tree. Mac16,8, macOS 27.3 (26C62), SDK 27.3, Swift 6.4.4. Both bundles built
with exit 0 and record minos 15.0, sdk 27.3. Only the branch binary has
`FolderImportModel` symbols (153 against 0), so the two are built from
different sources.

## Verdict (part 3)

Passes. Every scripted scenario (104 counted launches, all exit 0) printed the
same lines and wrote byte-identical sidecars on the branch as on develop. The
only differences were progress counts and timing, which also vary between two
runs of the same build. No master file changed in any launch. All the tests
pass.

There is one finding, Q2, in `Scripts/test-app.sh`, which this branch
touches:
- One `culling` launch out of 15 suite runs opened no window.
- The suite killed it, and after that **every** launch of the suite's
  identifier opened no window, on either bundle, until one launch quit
  cleanly.
- That would fail the pre-push hook on every push.
- I repaired the identifier, and 10 later suite runs passed.
- It is not caused by this branch's code as far as I can tell (see Q2).

## How it was run

- Every launch ran a scratch copy (`me.sesser.gus.debugtest`, ad hoc signed)
  by its executable, with `--library-root` on a fresh library from
  `photobench import --imageio`, and was never activated.
- Preferences were deleted before and after each launch.
- No builds or tests ran during the counted launches.
- Each scenario ran twice per build, alternating dev and branch.
- **Masters:** each launch got its own copy of the same generated files:
  - `Shoot-001` (in the library): IMG_00001 to 4 (JPEG), RAW_00005 and 6
    (DNG, 1600x1067), and two RAW+JPEG pairs, PAIR_00007 and 8.
  - Folders to add: `add/Alpha`, `Beta` and `Gamma` (3 JPEGs each, 640x480),
    `add/Big` (160), and `add/note.txt` (not a folder).
  - `Huge` (3000 JPEGs, 320x240) is one shared folder, imported in place by
    the long-import scenarios. Its 3000 files hashed the same before and
    after the session, with no sidecars written into it.
- **Masters untouched:** before and after every launch, every file under that
  launch's masters except `.xmp` sidecars was hashed (SHA-256). Every launch
  printed "masters unchanged (180 files)" (182 for `k_pair2`). The mount
  scenario compared the disk image's photos with their sources byte for byte:
  the same.
- **Comparison:** the diff masked times, UUIDs, PIDs and build names in
  paths. Sidecars were compared whole.

## Results

| # | Area | How | Scenario (runs × builds) | Result |
|---|------|-----|--------------------------|--------|
| 31 | Add a folder: one message, the new project selected and listed, the photos analyzed afterwards | Script | `f_one` (2×2) | Same as develop: "[Add Folder “Alpha”] Imported: 3. Already in the library: 0.", title "Alpha \| 3 photos", `unanalyzed 0` afterwards |
| 32 | Several folders as one batch, a non-folder ignored, a folder added while it runs joins it, the first new project selected | Script | `f_batch` (2×2) | Same: "[Add 3 Folders] 3 folders. Imported: 3,006. Already in the library: 0. Ignored 1 item that is not a folder.", Huge selected, Activity "Folder 1 of 2" then "Folder 1 of 3". Only the progress counts and a mid-import sidebar count differ, and they vary within a build too |
| 33 | Cancel mid-way (File ▸ Stop) | Script | `f_cancel` (2×2) | Same: "Import cancelled.", the partial import kept, the window stays on All Photos. The count at the stop varies by run (1,280 or 1,344 of 3,000), identically for the two builds in each run |
| 34 | Drop target highlight and a drop of a non-folder | Script | `f_drop` (2×2) | Snapshots byte-identical between builds. I looked at one: the blue border and "Drop folders to import each one as a project" are drawn. The drop gives the warning "Only folders can be imported. Drag in a folder of photos." |
| 35 | A folder with an unreadable file; a folder deleted while queued | Script | `f_fail` (2×2) | Same: "warning Imported: 2. Already in the library: 0. Could not import: 1." The deleted folder counts as a folder that imported nothing ("2 folders. Imported: 3,000.") with no error |
| 36 | Live refresh during a long import; Activity progress afterwards | Script | `f_live` (2×2) | Same: after 1.2 s the sidebar showed "Huge=64" and the grid 136 photos; at the end "Imported: 3,000". Activity then showed "Suggesting keywords N of 3,000" |
| 37 | Folder import with sidecars on | Script | `f_sidecars` (2×2) | Same: rating and keyword on an added photo wrote `add/Alpha/IMG_00001.xmp`, identical on both builds; the added folder's photos unchanged |
| 38 | Sidecars written for a rating, keywords and a pair | Script | `s_write` (2×2) | Three sidecars (IMG_00001, IMG_00002, PAIR_00007, the pair's shared one), byte-identical between builds |
| 39 | Writing off, then on | Script | `s_off`, `s_off2` (2×2 each) | Same on both; see **Not filed** for a change made within 1.5 s of turning writing off |
| 40 | A sidecar changed outside: counted, not overwritten, then settled each way | Script | `s_keep`, `s_file` (3 launches, 2×2 each) | Same: "changed on disk 1". A later rating did not overwrite the outside edit. Keeping the library's values wrote rating 5. Using the file's took rating 2 into the library. Count 0 and All Photos afterwards. Sidecars identical |
| 41 | A removal while changes are queued | Script | `s_removal` (2×2) | Same: the remaining photo's sidecar is written, and the removed photo's sidecar (rating 3) is left on disk, as the alert says |
| 42 | A sidecar that can't be written | Script | `s_fail` (2×2) | Same: "[Save Changes] warning Could not write 1 sidecar file." |
| 43 | A volume mounted while the app runs | Script | `mount.zsh` (2×2) | Same: a rating made while the FAT32 image was detached was written to it within 10 s of attaching. Disk check count 0. The photos on the image are byte-identical to their sources |
| 44 | Suggest, accept, undo, redo | Script | `k_flow` (2×2) | Same: "art", "decoration", "polka dots" @0.33 on IMG_00003. Accept gave "art=1" and Undo "Add Suggested Keyword"; undo and redo each put it back |
| 45 | Dismiss | Script, Test | `k_dismiss` (2×2), `dismissingIsOneUndoStep` | Same: clicking the chip's ✕ removes "art". Its undo step can't be seen by script: the click has no undo group in a scripted launch, and Undo stays "-" on both builds. The undo step is covered by the test |
| 46 | A RAW+JPEG pair shares an accepted keyword | Script | `k_pair2` (2×2) | Same: with pairs shown separately, the "art" keyword lists both files of PAIR_00009, and the pair's one sidecar holds it; undo removes it |
| 47 | Suggestions after a folder import | Script | `k_import` (2×2) | Same: the added photos analyzed (`unanalyzed 0`, nothing suggested for them) |
| 48 | The failed-save restore (`finishRestore`) | Script | `r_restore` (2 launches, 2×2) | Same: after a failed save, the outside-change count (1), the suggestions, the keywords and the sidebar print as before it; one warning; the rating goes back; Undo and Redo empty |
| 49 | App models | Test | `swift test --filter PhotoAppTests`, 5 runs | Each "84 tests in 14 suites passed" (8.464 to 8.521 s) |
| 50 | Whole suite | Test | `perl -e 'alarm 1500; exec @ARGV' swift test --skip-build` | Exit 0: "2155 tests in 272 suites passed after 128.610 seconds with 1 known issue", app tests "84 tests in 14 suites passed". No #376 hang |
| 51 | `Scripts/test-app.sh` | Script | 15 runs on the branch bundle, 5 on develop's | 14 of 15 branch runs passed ("8 passed, 0 failed", 37 to 38 s), develop's 5 of 5 ("7 passed", 32 to 33 s). `addfolder` took 4.7 to 5.1 s in each passing run, and is neither slow nor flaky. The failure was run 5's `culling`: Q2 |

`k_pair` (2×2), the first pair attempt, is also identical between builds. The
synthetic pairs get no suggestions, so `k_pair2` uses PAIR_00009: IMG_00003's
JPEG and RAW_00006's DNG, each with one byte appended, which gives new content
hashes and the same pixels.

**Vision.** Scripted launches have no stub suggester, so the real one ran.
I controlled for its variation this way:
- Both builds read byte-identical masters, copied from one generated set.
- They ran on the same Mac in the same sitting, alternating, twice each.
- Every suggestion print matched across builds and across runs. The
  confidences print to two decimals.

The unit tests use a stub suggester for the parts that need set answers.

## The engineer's "Not covered" list

| Item | Reached by script? |
|---|---|
| Folder import with sidecars on | Yes (#37) |
| Live refresh during a long import | Yes (#36) |
| Late progress from an earlier folder | No. Nothing prints a dropped report. The batch's progress prints only ever went up |
| Failure messages | Partly. "Could not import: 1" (#35) is reached. The per-folder failure ("Import failed: …", "Could not import “X”: …") is not: an unreadable folder and one deleted while queued both count as importing nothing, with no error |
| Warming progress | No. Activity listed only the keyword analysis after the 3,000-photo import |
| Sidecar failure message | Yes (#42) |
| The run and check a mounted volume starts | Yes (#43): the run. The check ran (count 0), but no outside change was staged on the image |
| `pause()` cancelling a run still in its delay | No (code review C6 calls it optional) |

## Findings (part 3)

- **Q2. `Scripts/test-app.sh`: a hung launch the suite kills leaves window
  state that makes later launches of its copy open no window.**
  - Steps: `Scripts/test-app.sh --bundle build/Gus.app` repeatedly. The
    `checks` scenario's launches end with exit 1, 2 and 64, so later launches
    restore windows (`hasPersistentStateToRestore=1` in the unified log for
    `checks-await`, `checks-unknown` and `culling` in every run).
  - What happened:
    - In 1 of 15 runs (branch run 5, 20:48), the `culling` launch logged
      "Restoring windows" and then opened no window. The script never
      started, and the process sat idle.
    - The suite killed it at 120 s.
    - From then on every launch with the identifier `me.sesser.gus.apptest`
      did the same, on the branch bundle and on develop's: `launch`,
      `editor`, `refusal`, `export`, `failedsave`, and two later suite runs.
  - It cleared only when one such launch was asked to quit by its process ID
    (`NSRunningApplication(processIdentifier:).terminate()`, which launches
    nothing) and quit cleanly. A launch with `-ApplePersistenceIgnoreState
    YES` (plus `-NSQuitAlwaysKeepsWindows NO`) that quit cleanly did not clear
    it.
  - After that repair, 10 alternating runs (5 develop, 5 branch) all passed.
  - Expected: a failed or killed launch does not decide whether the next one
    opens its window.
  - Why it matters: the pre-push hook runs the suite with this same
    identifier. Once stuck, every push would fail with 120-s time-outs until
    someone found this.
  - Ruling: as far as I can tell it is not caused by this branch's code. The
    hang came before any script ran, in a scenario the branch does not
    change, and develop's bundle hung the same way while the identifier was
    stuck. One first hang in 15 runs is not enough to say whether develop
    hits it too.
  - The likely fix is small and in a file this diff touches: give every
    launch in `test-app.sh` the value-taking option
    `-ApplePersistenceIgnoreState YES`, so no launch restores or depends on
    window state. The engineer should confirm it on the stuck state.
  - Under **Follow-ups**, rule 1, that makes it a finding. If the main session
    rules it outside this branch, it clears rule 2's bar ("blocks
    development").

No Design questions or Requirements issues.

## Scripts (part 3)

The launcher, per launch:
1. Copy the masters.
2. `photobench import --library-root <lib> --source <masters>/Shoot-001 --imageio`.
3. Hash the masters.
4. `<copy>/Gus.app/Contents/MacOS/Gus --library-root <lib> --debug-script "<script>"`,
   killed after 240 s if still running.
5. Hash the masters again, and copy any sidecars out.

`M/` is that launch's masters, `H/` the shared `Huge` parent, and `S/` its
output folder. `G` is `await grid;` and `K` is `await keyboard;`.

```
f_one:      G print projects; addfolder M/add/Alpha; await import; await grid; print projects; print items;
            print title; print messages; print sidebar; print keywords; wait 6; selectall; print suggestions;
            wait 1; print activity; quit
f_batch:    G dropfolders H/Huge, M/add/Alpha, M/add/note.txt; wait 0.5; print activity; addfolder M/add/Gamma;
            wait 0.2; print activity; await import; await grid; waitimport; print projects; print title;
            print items; print messages; print sidebar; quit
f_cancel:   G addfolder H/Huge; wait 1; print activity; stop; await import; await grid; print title;
            print messages; print activity; quit
f_drop:     G drophighlight on; wait 0.5; snapshot S/drop-on.png; drophighlight off; wait 0.5;
            snapshot S/drop-off.png; dropfolders M/add/note.txt; wait 0.5; print messages; quit
f_fail:     (Gamma/IMG_00008.JPG made unreadable before, readable after; a copy of Beta as Doomed,
            deleted 2.5 s into the run)
            G addfolder M/add/Gamma; await import; await grid; print projects; print messages;
            dropfolders H/Huge, <doomed>/Doomed; await import; await grid; print projects; print messages; quit
f_live:     G addfolder H/Huge; wait 1.2; print projects; print sidebar; wait 1.5; print projects; print sidebar;
            await import; await grid; print projects; print messages; wait 0.3; print activity; wait 8;
            print activity; quit
f_sidecars: G sidecars on; addfolder M/add/Alpha; await import; await grid; K focus 0; key 5;
            addkeywords added; await writes; wait 4; print items; print keywords; quit
s_write:    G sidecars on; K focus 0; key 4; addkeywords beach, sunset; await writes; focus 6; key 3;
            addkeywords pairkw; await writes; focus 1; key 1; key 2; await writes; wait 4; print disk;
            print keywords; quit
s_off:      G sidecars off; K focus 0; key 4; addkeywords beach; await writes; wait 4;
            print file M/Shoot-001/IMG_00001.xmp; print disk; sidecars on; wait 4;
            print file M/Shoot-001/IMG_00001.xmp; focus 1; key 2; await writes; wait 4; quit
s_off2:     G sidecars off; wait 3; K focus 0; key 4; await writes; wait 4;
            print file M/Shoot-001/IMG_00001.xmp; print disk; quit
s_keep / s_file:
  1:        G sidecars on; K focus 0; key 4; addkeywords beach; await writes; wait 4; quit
  (between: IMG_00001.xmp's xmp:Rating and gus:Rating changed from 4 to 2)
  2:        G checkdisk; print disk; print sidebar; K focus 0; key 5; await writes; wait 4; checkdisk;
            print disk; quit
  3:        G sidebar changed; await grid; print items; selectall; resolvedisk keep (s_file: resolvedisk file);
            await writes; wait 4; print disk; print sidebar; print items; quit
s_removal:  G sidecars on; K focus 0; key 4; focus 1; key 3; removephotos; alert press Remove; await writes;
            wait 4; print items; print disk; quit
s_fail:     (Shoot-001 made read-only before, writable after)
            G sidecars on; K focus 0; key 4; await writes; wait 4; print messages; print disk; quit
k_flow:     G selectall; suggest; print suggestions; wait 1; focus 2; print suggestions; wait 1; accept art;
            await writes; print keywords; print undo; print suggestions; wait 1; undo; await writes;
            print keywords; print undo; print suggestions; wait 1; redo; await writes; print keywords;
            print undo; print suggestions; wait 1; inspector on; tab info; wait 1; click 1084 456;
            await writes; wait 0.5; print suggestions; wait 1; print undo; quit
k_dismiss:  G focus 2; suggest; inspector on; tab info; wait 1; click 1084 456; await writes; wait 0.5;
            print suggestions; wait 0.5; print undo; focus 3; wait 0.3; focus 2; wait 0.5; print suggestions;
            wait 0.5; quit
k_pair:     G focus 6; K addkeywords pairtag; await writes; print keywords; pairs separate; await grid;
            print items; focus 7; print suggestions; wait 1; selectall; suggest; print suggestions; wait 1; quit
k_pair2:    (masters with PAIR_00009) G focus 5; K suggest; print suggestions; wait 1; accept art; await writes;
            wait 1; print keywords; print undo; wait 2; pairs separate; await grid; print items; keyword 0;
            await grid; print items; sidebar builtin; await grid; undo; await writes; wait 1; print keywords;
            keyword 0; await grid; print items; wait 2; quit
k_import:   G addfolder M/add/Alpha; await import; await grid; wait 8; selectall; print suggestions; wait 1;
            print keywords; quit
r_restore:
  1:        G sidecars on; K focus 0; key 4; addkeywords beach; await writes; wait 4; quit
  (between: the same outside edit)
  2:        G checkdisk; selectall; suggest; print disk; print suggestions; wait 1; print keywords; print sidebar;
            failwrites 1; K focus 1; key 2; await writes; wait 1; print disk; selectall; print suggestions;
            wait 1; print keywords; print sidebar; print messages; print items; print undo; quit
mount:      (IMG_00001 to 3 on a 40 MB FAT32 image, imported, image detached; attached 6 s into the run)
            await grid; print items; sidecars on; await keyboard; focus 0; key 4; await writes; wait 3;
            print disk; print file <image>/Shoot/IMG_00001.xmp; wait 10; print file <image>/Shoot/IMG_00001.xmp;
            print items; print disk; print messages; quit
```

In `k_flow`, the ✕ click at 1084,456 hit a chip only in develop's run 1:
after the accept, the chips sit elsewhere. `k_dismiss` checks dismissal on
the photo's first chip instead.

## For a person (part 3)

Nothing new. Everything in the acceptance criterion could be reached by
script or test, except what is listed under **The engineer's "Not covered"
list**, and none of those is a visual check. P4 (part 2, the History bug on
screen) is unchanged.

## Not filed (part 3)

- With writing turned off, a change made within about 1.5 s after a run was
  scheduled is still written. A run that is already waiting is not cancelled
  by the switch, and it writes the whole queue when it fires.
  - `s_off` (writing turned off just after launch) wrote IMG_00001.xmp on
    both builds.
  - `s_off2` (the same with 3 s between) wrote nothing, on both builds.
  - It is the same on develop, the window is narrow, and the file holds the
    library's own values.
- After a folder import, the window stays on All Photos when the import is
  cancelled, while a finished one selects its project. That is the same on
  develop and follows the code (a cancelled batch selects nothing).
- `print keywords` right after `accept … ; await writes` can still show the
  old list (`await writes` doesn't cover the keyword list's refresh). That is
  a scripting detail, and both builds behave the same.

# Part 3, recheck: Q2

Date: 2026-12-16, 21:55 to 22:21, one sitting, nothing else running. Tested
`Scripts/test-app.sh` at HEAD `7c7c6c39` (the fix is `e2cbd36d`, with its
comment reworded in `7c7c6c39`), against the script from `54c4e7bd` for
comparison.

The bundle was rebuilt from HEAD (`Scripts/build-app.sh`, exit 0, minos 15.0,
sdk 27.3). No file under `Sources`, `Tests` or `Package.swift` changed since
`05345552`.

## Could the stuck state be brought back? No

I could not recreate it, so I could not run the old and new scripts from it in
this sitting. Three attempts, all with a scratch copy under the suite's
identifier `me.sesser.gus.apptest`, launched without the new option:
1. **As it arose.** 40 rounds of the `checks` scenario's three failing
   launches (exit 1, 2 and 64, each as expected), then a launch like
   `culling`'s that restores what they leave, killed if it opened no window
   within 20 s. 160 launches; all 40 restoring launches opened their window
   and exited 0 in 2.3 to 2.5 s.
2. **Kills during restoration.** 20 launches killed 0.12 to 0.50 s in, each
   after a failing launch. The next launch opened its window every time.
3. **Whether launches still restore at all.** After an exit-1 launch, the next
   plain launch logged `hasPersistentStateToRestore=0`. In part 3 the
   launches after `checks` logged `=1` in every suite run. I don't know what
   changed. Possibly the state that I cleared at about 21:06, or something in that
   evening's earlier runs, was what made launches restore.

So the recheck rests on:
- **What I saw while the state was stuck (part 3, from 20:48 until I cleared it at about 21:06, the same
  binary).**
  - Plain launches of the identifier hung (exit 137 when killed, three times).
  - The pre-fix suite, running `launch culling`, failed both scenarios
    ("0 passed, 2 failed").
  - A launch with `-ApplePersistenceIgnoreState YES` from that same stuck
    state opened its window, printed the grid and quit with exit 0, twice.
    That is exactly what the fix now passes to every launch.
- **What AppKit says under the option.** The killed launch below logged
  "ApplePersistenceIgnoreState: Existing state will not be touched. New state
  will be written to …/T/me.sesser.gus.apptest.savedState". That is the
  temporary-folder copy that the fixed script's `forget_window_state` removes
  at start and end.
- **The runs below.**

## The fixed suite, 15 runs in a row

After each run, my script checked three things:
- whether any launch of the copy was still running;
- whether `$TMPDIR/me.sesser.gus.apptest.savedState` or `~/Library/Saved
  Application State/me.sesser.gus.apptest.savedState` was left;
- whether a **plain** launch of the identifier (no option) opened its window.

| Runs | Result | After each |
|---|---|---|
| 1 to 15 | Exit 0, "8 passed, 0 failed (37 s)" each | No launch left, no saved state, a plain launch opened its window and exited 0 |

## A launch killed mid-scenario

During one fixed-suite run, I killed the `culling` launch (PID 13455) 1.5 s
after it started.
- `culling` failed as it should ("exit 137 (want 0)").
- The next five scenarios passed ("7 passed, 1 failed (34 s)").
- After it: no launch left, no saved state in either place, and a plain launch
  of the identifier opened its window (exit 0).
- One more full run after that (run 16): "8 passed, 0 failed (37 s)", with the
  same checks clean.

## Q2: Fixed, with what this rests on

Fixed, as far as can be shown without the stuck state:
- the option that let a launch open its window from the stuck state is now on
  every launch;
- the state written under it is removed;
- 16 full runs and the kill case passed;
- the identifier opens its window afterwards.

Not shown in this sitting: the old script hanging from a stuck state, and the
fixed one running clean from it, because the state could not be made again.

## After the recheck

- No Gus process or helper was running.
- The owner's library had 0 files newer than the start (21:55:17).
- `me.sesser.gus.apptest`: preferences deleted, no saved state in the
  temporary folder, and a plain launch opens its window (last checked after
  run 16).
- My scratch folder (bundle copy, library, scripts, logs) is deleted.
- `test-app.Gd8RphpCVn` in the temporary folder dates from 18:37, before any
  of my sessions, and I left it.

**Sign-off, part 3, 2026-12-17 (relayed by the main session).** The main
session told the owner that Q2's fix was never compared against a recreated
stuck state, and named what no test or script reaches (late progress from an
earlier folder, the per-folder import failure message, preview-warming
progress). The owner answered "Sign off". Part 3 had no check for a person;
nothing was run at sign-off.

Checks left open: none new. P4 (part 2) stays open under #415.
