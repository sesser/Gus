# Leaving a photo with the mask overlay on keeps the editor in live mode: QA

Owner: qa-tester. Date: 2026-12-15. Step 4 of `docs/WORKFLOW.md`.
Tested: `bug/editor-live-mode-leak` at 9487894, on a Mac with an Apple M4 Pro, macOS 27.3 (26C62), bundle linked against the macOS 27.3 SDK (`vtool`: sdk 27.3, minos 15.0). Issue #409 (Type Bug, Complexity Routine).

## Verdict
Passes. Every line of the Bug section is shown by a test that fails without the fix and by a scripted run of the bundle (the issue's script gives `live true, false, false, false` with the fix and `true, true, true, false` on `origin/develop`); a browsing pass with edits, masks, crop, undo and redo differs from `origin/develop` only in the `live` flag after leaving a photo with the overlay on. No findings. One check is left for a person (P1): the loupe's swap on arrival cannot be seen from a script.

## Acceptance criteria
The Bug section of `status.md` and the issue are the criteria. A bug has no PRD or design.

| AC (Bug section) | How | Evidence | Result |
|---|---|---|---|
| B1. Steps: with a mask selected and the mask overlay on, move to the next photo; the next photo opens with `showsLive == true`, no frame and a render queued (actual) | Test | `EditorLiveModeLeakTests.aSelectedMaskUnderTheOverlayDoesNotLeaveLiveModeOnTheNextPhoto`; mutation tables below | Pass |
| B1 as a script | Script | S1 (the issue's script): fix `live true, false, false, false`; `origin/develop` `true, true, true, false` | Pass |
| B2. Steps: a filled Color Fringes slot's eyedropper armed, then the next photo | Test | `EditorLiveModeLeakTests.anArmedFilledFringeSlotDoesNotLeaveLiveModeOnTheNextPhoto` | Pass |
| B2 as a script | Script | S2: `fringe picking 1` before; fix `live true, false, false, false` and `picking none`; `origin/develop` `true, true, true, false` and `picking none` | Pass |
| B3. Expected: leaving a photo leaves the editor out of live mode (on arrival, once ready, once the first frame is in) | Test + Script | both tests assert `!showsLive` at all three points; S1 and S2 print it at the same points | Pass |
| B4. Expected: no render queued for the photo that was left | Test | both tests assert `!debugHasPendingRender` on arrival (synchronously, no clock); S1: the `renders` counter after the first frame on the next photo is 5 with the fix and 6 on `origin/develop` (S1b) | Pass |
| B5. Root cause, ordering: `selectedMaskID`/`pickingFringeSlot` reset before the render state | Test | each assignment is pinned on its own: mutation A (selected mask put back after the reset) fails the mask test only, mutation B (fringe slot put back) fails the fringe test only | Pass |
| B6. Root cause, "the fringe case could also start awaiting the machine-learning decode after `stopAwaitingMachineLearning()`" | Review (not run) | `code-review.md` check 1: the request now precedes `stopAwaitingMachineLearning()`, which cancels the spinner task. No test or script reaches it: no machine-learning decode on a JPEG | Pass by reading (not filed N1) |
| B7. C1 (code review): the render in flight is cancelled before the tools ask for another | Test | `leavingCancelsTheRenderAskedForByTheMaskOverlay`, `leavingCancelsTheRenderAskedForByAnArmedFringeSlot`; mutation C (the two lines removed) fails both | Pass |
| B8. Leaving a photo is otherwise unchanged | Script | S3 on the fix and on `origin/develop`, with the random mask ids and render hashes of masks masked: identical except `live true` on arrival with the overlay on (see Scripts) | Pass |
| B9. The loupe does not swap to a live frame and back on arrival | Person | P1 | Open |

Counts (10 rows): 10 Pass, 0 Fail, 1 Open (B9, P1). By test: B1, B2, B3, B4, B5, B7 (B1 to B4 also by script); by script alone: B8; by reading: B6; for a person: B9.

## Findings
None.

## Scripts
Setup, every launch: bundle copy with its own identifier (`me.sesser.gus.apptest.qa409fix` for the branch built by `Scripts/build-app.sh all` at 9487894; `...qa409dev` for `git archive origin/develop` (e68d1b0) built in a scratch folder by `Scripts/build-app.sh`), `plutil -replace CFBundleIdentifier`, `codesign --force --deep --sign -`; a scratch library made by `photobench generate --jpeg 6 --jpeg-size 1200x800` then `photobench import --imageio`, a fresh one per run (so no run sees another's edits). Each launch ran the copy's executable directly with `--library-root <scratch library> --debug-script "…"` inside `perl -e 'alarm 180; exec @ARGV'`; `open` was never used. All six launches (S1, S2, S3 on each bundle) and S1b exited 0.

**S1, the issue's script** (mask overlay):
```
await grid; focus 0; loupe; await loupe; await render; adjust mask add radial; adjust mask overlay on; await render; print adjustments; key right; print adjustments; print viewport; await loupe; print adjustments; await render; print adjustments; print viewport; quit
```
`live` in the four `print adjustments` lines: fix `true, false, false, false`; `origin/develop` `true, true, true, false`. The `print viewport` after the key: `live no` with the fix, `live yes` on `origin/develop`. After the first frame on the next photo `renders` is 5 with the fix and 6 on `origin/develop`.

**S1b** (what frames land): S1 with `print frames` before the key and after `await render` on the next photo.
```
await grid; focus 0; loupe; await loupe; await render; adjust mask add radial; adjust mask overlay on; await render; print frames; key right; await loupe; await render; print frames; print viewport; quit
```
The frames that land are the same on both bundles (photo A: 4 frames, 2 sharp; photo B: 2 frames, 1 sharp, all `still`, `current`): the stale request on `origin/develop` costs a request, not a different frame. The visible effect is therefore not in these traces (P1).

**S2, fringe eyedropper armed** (`fringearm` arms the slot as its button does):
```
await grid; focus 0; loupe; await loupe; await render; tab adjust; adjust fringe fill 1 purple; await writes; await render; fringearm 1; print fringe; print adjustments; key right; print adjustments; print fringe; print viewport; await loupe; print adjustments; await render; print adjustments; print fringe; quit
```
Before the key: `fringe picking 1`, `live true`. After: `fringe picking none` on both bundles; `live` `true, false, false, false` with the fix, `true, true, true, false` on `origin/develop`.

**S3, a normal pass** (edits, masks, crop, undo, redo, browsing both ways):
```
await grid; await keyboard; focus 0; loupe; await loupe; await render; adjust exposure 0.5; await render; await writes; adjust mask add linear; await render; await writes; adjust mask overlay off; adjust crop begin; adjust crop rect 0.1 0.1 0.8 0.8; adjust crop done; await writes; await render; print adjustments; print undo; key right; await loupe; await render; print adjustments; adjust contrast 20; await render; await writes; adjust mask add radial; adjust mask overlay on; await render; await writes; print adjustments; key right; print adjustments; await loupe; await render; print adjustments; key left; await loupe; await render; print adjustments; key left; await loupe; await render; print adjustments; undo; await writes; await render; print adjustments; redo; await writes; await render; print adjustments; print undo; key right; await loupe; await render; print adjustments; undo; await writes; await render; print adjustments; key left; await loupe; await render; print adjustments; print undo; quit
```
Output lines compared after replacing UUIDs and the `hash` field (the render hash of a stack with a mask changes from run to run because the mask has a random id; the fix bundle differs from itself the same way). The one difference: after `key right` from the photo with the overlay on, `live true` on `origin/develop`, `live false` with the fix. The stacks on each photo, the undo and redo names, and every other `live` value (including `live true` while the overlay is on and a mask is being edited) are the same. Undo and redo of the crop, tone and mask changes work on both. (Oddity seen on both: `print undo` shows an empty Undo name after returning to a photo; not this bug, see N2.)

**Runs**
| Run | Result |
|---|---|
| `swift build --build-tests` | Build complete, no new warnings |
| `swift test --filter EditorLiveModeLeakTests` | 4 of 4 passed, 0.8 s |
| `swift test --filter PhotoAppTests` x3 idle | 3 of 3 passed, 44 tests in 6 suites, 2.7 to 2.8 s |
| the same x4 with 14 `yes` processes (one per CPU thread, stopped by PID afterwards; none left) | 4 of 4 passed, 4.2 to 4.4 s |
| `Scripts/build-app.sh all` | both bundles built |
| `Scripts/test-app.sh --bundle build/Gus.app` | 7 passed, 0 failed (38 s) |
| full `swift test` (`perl -e 'alarm 1200'`), twice (the first run's output was cut by a `tail`) | 2155 tests in 272 suites passed in 128 s, 1 known issue (the `failsUntilFixed` expectation of #346 in `RAWDecodeTests`), then PhotoAppTests: 44 tests in 6 suites passed. No hang (#376 not seen). |

**Mutations** (a scratch copy of HEAD in `/private/tmp/claude-501/s/284674967493/scratchpad/mut`, never the worktree; `EditorLiveModeLeakTests` after each):
| Mutation | Result |
|---|---|
| A: `selectedMaskID = nil` put back after the render-state reset (where `origin/develop` had it) | mask test fails (3 issues: `!showsLive` on arrival, `!debugHasPendingRender`, `!showsLive` once ready); fringe test and both C1 tests pass |
| B: `pickingFringeSlot = nil` put back after `stopAwaitingMachineLearning()` | fringe test fails (the same 3 issues); mask test and both C1 tests pass |
| C: the two C1 lines (`refinement?.cancel(); refinement = nil`) removed | both C1 tests fail on `inFlight.isCancelled`; the two first tests pass |
| A+B together (the original `finishSession()`) | both first tests fail (3 issues each); C1 tests pass (the later `refinement?.cancel()` cancels a replaced token) |

Each of the three changes is pinned by a test that fails only for it. The tests read state on the main actor with no clock; 11 runs of `PhotoAppTests` (7 idle or loaded here, plus the engineer's and reviewer's) show no flake.

**Safety checks.** After the runs: no `Gus` or `Gus Importer` process, no `yes` process, nothing in `~/Library/Application Support/Gus` newer than the start of the session, nothing in `~/Library/Caches/Gus` newer; the two preference domains the copies used were deleted. The worktree is unchanged (`git status` clean; `build/` is ignored). No snapshot was taken, so none was looked at.

## For a person
**P1, the loupe does not swap on arrival** (the status.md "To check on screen" item; there was no design review, so no M-number). The effect cannot be shown by script: `showLiveFrame` (`LoupeView.swift`) swaps the loupe to a live frame while `showsLive` is true, and S1b shows the same frames land with and without the fix. Expect on the fix: with the mask overlay on and a mask selected, pressing the right arrow shows the next photo's cached picture at once and nothing changes when its first frame lands. On `origin/develop` the same step may show a brief change (a slightly different rendition of the same picture) when the first frame lands; it may be too small to see, in which case the fix is still shown by S1 and the tests, and P1 can be closed as "nothing seen".

Each command is one line for zsh. Build the bundle and `photobench` from the branch:
```
cd /Users/randy/Projects/Gus/.claude/worktrees/agent-a35854a29f73a656d && git log -1 --format=%h && Scripts/build-app.sh && swift build --product photobench
```
Make the scratch copy with its own identifier (the folder is `~/gus-qa409`; this deletes it first):
```
rm -rf ~/gus-qa409 && mkdir -p ~/gus-qa409 && cp -R /Users/randy/Projects/Gus/.claude/worktrees/agent-a35854a29f73a656d/build/Gus.app ~/gus-qa409/Gus.app && plutil -replace CFBundleIdentifier -string me.sesser.gus.apptest.qa409 ~/gus-qa409/Gus.app/Contents/Info.plist && codesign --force --deep --sign - ~/gus-qa409/Gus.app
```
Make the scratch library (six synthetic JPEGs):
```
cd /Users/randy/Projects/Gus/.claude/worktrees/agent-a35854a29f73a656d && PB=$(swift build --show-bin-path)/photobench && $PB generate --output ~/gus-qa409/photos --jpeg 6 --dng 0 --heic 0 --jpeg-size 1200x800 && $PB import --library-root ~/gus-qa409/library --source ~/gus-qa409/photos --imageio
```
Launch it at the state to check (the first photo in the loupe, a radial mask selected, the mask overlay on; the script has no `quit`, so the app stays open; the real library is not opened because of `--library-root`):
```
open -n --stdout ~/gus-qa409/app.log ~/gus-qa409/Gus.app --args --library-root ~/gus-qa409/library --debug-script "await grid; focus 0; loupe; await loupe; await render; adjust mask add radial; adjust mask overlay on; await render"
```
Then press the right arrow once and watch the second photo arrive (and Left to go back). Quit with Cmd-Q. I did not launch it with `open` (the instructions for this run forbid it), so that the arrow key reaches the loupe in an activated launch is not tried by me; the scripted `key right` does reach it.

To see the same step without the fix (optional), build `origin/develop` and run the same launch on a copy of it:
```
mkdir -p ~/gus-qa409/develop-src && git -C /Users/randy/Projects/Gus/.claude/worktrees/agent-a35854a29f73a656d archive origin/develop | tar -x -C ~/gus-qa409/develop-src && cd ~/gus-qa409/develop-src && Scripts/build-app.sh && cp -R build/Gus.app ~/gus-qa409/GusDevelop.app && plutil -replace CFBundleIdentifier -string me.sesser.gus.apptest.qa409dev ~/gus-qa409/GusDevelop.app/Contents/Info.plist && codesign --force --deep --sign - ~/gus-qa409/GusDevelop.app
```
```
open -n --stdout ~/gus-qa409/app-develop.log ~/gus-qa409/GusDevelop.app --args --library-root ~/gus-qa409/library --debug-script "await grid; focus 0; loupe; await loupe; await render; adjust mask add radial; adjust mask overlay on; await render"
```
(Quit the first app before the second: both use the same library.) Clean up afterwards:
```
rm -rf ~/gus-qa409 && defaults delete me.sesser.gus.apptest.qa409; defaults delete me.sesser.gus.apptest.qa409dev; rm -f ~/Library/Preferences/me.sesser.gus.apptest.qa409.plist ~/Library/Preferences/me.sesser.gus.apptest.qa409dev.plist
```
Not asked for: VoiceOver, macOS 15 or 26, an HDR display.

## Not filed
- N1: The "awaiting the machine-learning decode after `stopAwaitingMachineLearning()`" part of the root cause (B6) has no test or script: it needs a photo with machine-learning noise reduction. The reordering that closes it is the same two lines the tests pin, and the reviewer traced it; not worth a test of its own.
- N2: After moving away from a photo and back, `print undo` shows an empty Undo name on `origin/develop` and on the fix alike (S3, the last `print undo` lines). The script's undo group per command may explain it; unchanged here, so not this bug and not filed.
- N3: The reviewer's note that `finishSession()` still ends with `isEditingSpots = false`, whose `didSet` may ask for one render with a spot nudge pending, is left for #404 as the reviewer said. Not shown by any run here.

## Follow-up
(Confirmations of fixes, not issues. No finding to confirm: there were none.)

**Owner's sign-off, 2026-12-16.** The owner signed off on #409 ("Sign off"). Commit signed off: the scratch bundle they checked was built from `ffa89ad`. They launched the P1 check themself on the scratch copy (`~/gus-qa409`) with the launch command in **For a person**, then removed the scratch copy. They did not describe what the check showed, so P1 is recorded as run by the owner with no observation reported: it is not marked observed-pass, and B9 stays Open in the table above. Checks left open: none beyond that. Nothing else was run at sign-off.
