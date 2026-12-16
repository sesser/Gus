Issue: #409 · Complexity: Routine

# Leaving a photo with the mask overlay on keeps the editor in live mode: status

Owner: swift-macos-engineer. Branch `bug/editor-live-mode-leak`, from
`origin/develop` at `e68d1b0`. Found by the analysis on `feature/split-library-model`
(`docs/features/split-library-model/status.md`, F1, E-T5, E-T6); only F1 is fixed here.

**Status: Done.** Next: code-reviewer, then qa-tester (no design review: the
fix changes no UI).

States: Not started · In progress · Done · Blocked · Deferred.

## Bug

**Steps to reproduce.** Open a photo in the loupe, add or select a mask with
the mask overlay on (or arm the eyedropper of a filled Color Fringes slot),
then move to the next photo. As a script (on a scratch library):

```
await grid; focus 0; loupe; await loupe; await render; adjust mask add radial; adjust mask overlay on; await render; print adjustments; key right; print adjustments; await loupe; print adjustments; await render; print adjustments; quit
```

**Expected.** Leaving a photo leaves the editor out of live mode, with no
render queued for the photo that was left.

**Actual.** The next photo opens with `showsLive == true`, no frame and a
render of the old photo's values queued, and stays so until its first frame
lands. In the script, the four `print adjustments` lines on `origin/develop`
read `live true`, `live true`, `live true`, `live false`; with the fix
`live true` (the photo with the overlay on), then `false` on arrival and
after.

**Root cause.** `AdjustmentEditor.finishSession()` reset the render state
(`showsLive = false`, `pendingRender = nil`, `refinement`, `session = nil`)
and only then set `selectedMaskID = nil` and `pickingFringeSlot = nil`.
Their `didSet`s set `showsLive = true` and call `requestRender` when the mask
overlay is on and a mask was selected, or when a filled Color Fringes slot
was armed (`fringeSlotIsReplaced`, which reads `adjustments`, still the old
photo's at that point). `state` is still `.ready` there, so the guards pass.
The request sets `pendingRender` and `refinement`; with no session it renders
nothing and nothing clears them. The fringe case could also start awaiting
the machine-learning decode after `stopAwaitingMachineLearning()` had run.

**Tests that fail without the fix**
(`Tests/PhotoAppTests/EditorLiveModeLeakTests.swift`; each was run against
`origin/develop`'s `finishSession()` and failed):
- `aSelectedMaskUnderTheOverlayDoesNotLeaveLiveModeOnTheNextPhoto`: failed on
  `!editor.showsLive` and `!editor.debugHasPendingRender` on arrival, and on
  `!editor.showsLive` once B was ready.
- `anArmedFilledFringeSlotDoesNotLeaveLiveModeOnTheNextPhoto`: the same
  three, at the same points.

Both assert, after `follow(B)`: on arrival (state `.loading`) the tool is
reset, `showsLive` is false and no render is pending (the fringe test also
that `samplePixelsByteCount == 0`; the mask test that the overlay preference
stays on); once B is `.ready` and once its first frame is in (`pollUntil
{ editor.isRenderSettled }`, since that property reads mostly
`@ObservationIgnored` state and `waitUntil` would hang), `showsLive` is
false. Everything is checked on the main actor with no clock, so the result
does not depend on timing.

## What changed

- `Sources/PhotoApp/Model/AdjustmentEditor.swift`: `finishSession()` sets
  `selectedMaskID = nil` and `pickingFringeSlot = nil` right after
  `endOverlayFlash()`, before the render state is reset, and no longer sets
  them further down. Their `didSet`s still run (end the flash, stop
  brushing, cancel the prefill, free the sample pixels), now ahead of the
  resets that discard what they ask for. Added `debugHasPendingRender`, a
  read-only test hook beside `debugRenderRequests`; `debugRefinement` (C1).
- `Tests/PhotoAppTests/EditorLiveModeLeakTests.swift`: the two tests.

Order checked. `adjustments` is still reset before `committed`, and both
after everything that reads them (unchanged). The two moved assignments read
`adjustments`, `sharpeningMap`, `state`, `sourceURL` and `showsMaskOverlay`:
`adjustments` and `state` are untouched by `finishSession()` until its end
and its last lines, so those reads are unchanged; `sourceURL` is now still
set when `syncSamplePixels()` runs, which is harmless because picking is nil
and it frees the pixels either way; `sharpeningMap` has not been ended yet,
so `showsFringeMap` can be true and the `didSet` asks for one more render,
which the resets below discard like the rest. The two renders requested here
start at most one render task (session is still set), which the
`renderTask?.cancel()` below cancels before it runs (nothing awaits in
between). The `restore.overlay` branch at the end is unchanged.

## Evidence

Baseline: `swift build` clean on `origin/develop` before the change.

| Check | Result |
|-------|--------|
| New tests on `origin/develop`'s `finishSession()` | both fail (3 issues each, listed above) |
| New tests with the fix | both pass (0.7 s) |
| `swift build --build-tests` | clean, no new warnings |
| `swift test --filter PhotoAppTests` x10 (5 idle, 5 with 14 `yes` processes, one per CPU thread, stopped by PID) | 10 of 10 passed, 42 tests in 6 suites, 2.7 s idle and 3.6 to 3.8 s under load |
| `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3` | Build complete (89 s); its only warnings are in `PhotoCoreTests` (`SmartAlbumTests`, `VirtualCopiesTests`), not in files changed here |
| `Scripts/test-app.sh` | 7 passed, 0 failed (33 s) |
| Scripted launch, bundle copy with identifier `me.sesser.gus.apptest.leak`, scratch library from `photobench`, `--library-root` | `origin/develop`: `live true` on arrival at the next photo and after the loupe shows it, `false` after `await render`. Fixed: `false` on arrival |
| Full `swift test` (`perl -e 'alarm 1200'`, no hang) | 2155 tests in 272 suites passed in 123 s, 1 known issue (the pre-existing `failsUntilFixed` expectation of #346 in `RAWDecodeTests`) |

The scripted check shows the editor's flag, not the screen: it prints
`showsLive`, and the consequence in `LoupeView.showLiveFrame` (the loupe
swapping to a live frame and back on arrival, where it would otherwise keep
its cached rendition) cannot be seen from a script. **To check on screen:**
with the mask overlay on and a mask selected, step to the next photo with the
arrow key; the next photo should show its cached picture at once, with no
change when its first frame lands. Not checked on screen.

## Review findings

**C1 (Should fix, fixed).** Code review: the two moved `didSet`s call
`requestRender(interactive: false)` before `refinement?.cancel()` ran, and
`requestRender` replaces `refinement` with a new `RenderCancellation`
without cancelling the old one. Verified by reading: the render in flight
holds its token as `next.cancellation` and passes it to the session, which
checks only that token, so the old token was orphaned and the render of the
photo left ran to its end (wasted work; its frame was dropped). Fix: in
`finishSession()`, `refinement?.cancel(); refinement = nil` before the two
moved assignments (the later copies stay). Tests
(`leavingCancelsTheRenderAskedForByTheMaskOverlay`,
`leavingCancelsTheRenderAskedForByAnArmedFringeSlot`): take the token the
tool's own request made (`debugRefinement`, a new read-only hook) right after
that request, with no render awaited, leave the photo, and expect the token
cancelled. A render cannot be held in flight without a hook in the session,
so the tests check the token the render checks; they are synchronous on the
main actor with no clock. Without the two new lines both fail (1 issue each,
`inFlight.isCancelled`); with them they pass. C1 evidence below.

C1 evidence: `swift build --build-tests` clean; `swift test --filter
PhotoAppTests` 5 of 5 passed, 44 tests in 6 suites (2 idle, 2.8 s; 3 with 14
`yes` processes stopped by PID, 4.0 to 4.4 s); `Scripts/test-app.sh` 7 passed,
0 failed; full `swift test` (`alarm 1200`): 2155 tests in 272 suites passed
in 122 s, 1 known issue (#346), plus the 44 PhotoApp tests. The Xcode 26.3
build was not re-run for C1.

## README and SCOPE

No change: no requirement, build command or layout changes, and
`docs/SCOPE.md` and `README.md` do not mention live mode. `docs/USER_GUIDE.md`
does not describe it either.

## Not filed

- The other findings from the split analysis (F2 to F6) are not touched, as
  asked; they stay with #404.

## Open questions

None.
