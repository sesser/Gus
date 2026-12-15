# Leaving a photo with the mask overlay on keeps the editor in live mode: code review

Owner: code-reviewer. Date: 2026-12-15. Step 4 of `docs/WORKFLOW.md`.
Reviewed: `bug/editor-live-mode-leak`, `origin/develop`..`776e080` (commits `8babccb`, `776e080`). Build and tests: `swift build --build-tests` clean; `swift test --filter PhotoAppTests` 5 of 5 passed (42 tests in 6 suites; 2 idle at 2.7 s, 3 with 8 `yes` processes at 2.9 to 3.1 s, stopped by PID). Not run: the full `swift test` (the engineer's passed, 2155 tests).

## Verdict
The fix is correct for both reproduced cases and the tests fail without it. One small regression in cancellation (C1) should be fixed before QA: the render in flight on the photo being left is no longer cancelled when the tool resets ask for a render. Otherwise ready for qa-tester after C1.

## Findings
| # | Severity | Where | Finding | Failure | Rule |
|---|----------|-------|---------|---------|------|
| C1 | Should fix | `Sources/PhotoApp/Model/AdjustmentEditor.swift:698-702` (the moved assignments) with `requestRender` at `:1698-1704` and `refinement?.cancel()` at `:724` | The two `didSet`s now call `requestRender(interactive: false)` before `refinement?.cancel()` runs. `requestRender` does `refinement = RenderCancellation()` without cancelling the token it replaces, so when a non-interactive render of the photo being left is in flight, its token (T1) is orphaned and the later `refinement?.cancel()` cancels only the new one (T2). | Trace: overlay on, mask selected, a frame is rendering (T1 is `refinement` and `next.cancellation`). The person presses the arrow key. `finishSession` sets `selectedMaskID = nil`: `requestRender` stores T2 in `refinement`, T1 is no longer reachable. `renderTask?.cancel()` cancels the Task, but `LiveRenderSession.render` is an actor method that checks only `RenderCancellation` (`cancellation?.check()`, `LiveRenderSession.swift:206-333`), never `Task.isCancelled`, so the old photo's frame renders to the end and is then dropped by `session === self.session`. Before the change `refinement?.cancel()` ran first and stopped it at the next check. Cost: one wasted loupe-size render competing with the next photo's decode; no wrong picture. Only when a render is in flight at the moment of leaving, with the overlay on or a filled fringe slot armed (the same cases the fix covers). Not shown with a test (needs a render in flight); shown by reading. | "Cancellation honored" (Swift 6 concurrency); the existing `change(...)` path cancels `refinement` before it asks for the next one (`:831`). |

Suggested fix (about 3 lines, no new test infrastructure): in `finishSession()`, before the two moved assignments, add `refinement?.cancel()` and `refinement = nil` (the later copies stay). The new request then stores T2, which the later `refinement?.cancel()` cancels, and T1 is cancelled first. Keep the two tests as they are; they pass either way.

## Questions
None.

## Checked and fine
1. **Order sensitivity of the two `didSet`s at the new position.**
   - `selectedMaskID`: `endOverlayFlash()` is idempotent (already called). `isEditingSpots = false` runs only for a non-nil new value, so the spot-nudge commit is not reached from here. `isBrushing = false` has no `didSet` effect on false. `selectedMask` reads `adjustments` (unchanged until the end). `showsMaskOverlay, state == .ready` still true: `showsLive = true` and one `requestRender`, both discarded below. `schedulePrefill()` with a nil selection only cancels `prefillTask` and `prefill` and returns, so it starts nothing.
   - `pickingFringeSlot`: `syncSamplePixels()` with picking nil takes the guard branch and frees the pixels whatever `sourceURL` is (the status.md note is right). The "picking non-nil" branch is skipped. `fringeSlotIsReplaced(oldValue)` reads the old photo's `adjustments` (still set), `showsFringeMap` reads `sharpeningMap`, not yet ended: one more `requestRender`, discarded below.
   - Side effects reaching the photo left: no save, no undo step, no preference write, no cache write. `requestRender` only sets `debugRenderRequests`, `refinement`, `pendingRender`, may start `machineLearningSpinnerTask` (cancelled by the later `stopAwaitingMachineLearning()`, which now runs after it, so the "awaiting the decode after stop" case in the Bug section is closed too) and, with `session` still set, one Task.
   - Spot-nudge: `isEditingSpots = false` (and its `commitSpotNudge()` save) still runs in the same place relative to `adjustments = Adjustments()`, with the same values; the moved lines neither reach nor precede it differently (`selectedMaskID` was already before it, `pickingFringeSlot`'s `didSet` with nil does not touch spots). `endOverlayFlash()` is unchanged and still first.
2. **"The render task started is cancelled before it can run."** True. `AdjustmentEditor` is main-actor; `requestRender` creates `Task { }` from a synchronous body, `finishSession()` has no `await`, and `renderTask?.cancel()`, `pendingRender = nil` follow in the same turn. The body's first test is `while let next = pendingRender, !Task.isCancelled`, false on both counts. When it does run, its tail sets `renderTask = nil` (a newer task cannot exist yet: no session for the next photo until the load awaits) and calls `refreshSharpFrameWait()`, which returns at `sharpFrameWaitApplies` because `state == .loading`. Same pattern as any cancelled render task.
3. **Callers of `finishSession()`.** Two: `follow` (`:559`) and `restoreSaved(.failure)` (`:1258`, #399). In the second, `state == .ready` at the call, so the `didSet`s ran the same requests before the fix too (after the reset, leaving `showsLive` true next to `.unreadable`); now they run first and are discarded. The `state = .unreadable` line after it is unchanged. The `restore.overlay` branch at the end is unchanged and still drops its own request.
4. **Tests.** Reproduced in a scratch copy of `HEAD` (`/private/tmp/claude-501/s/284674967493/scratchpad/nofix`, the three moved lines put back where `origin/develop` had them): both new tests fail, 2 issues each at the arrival checks (`!editor.showsLive` at `EditorLiveModeLeakTests.swift:35` and `:66`, `!editor.debugHasPendingRender` at `:36` and `:67`); with the fix they pass. The assertions on arrival are synchronous on the main actor after `follow`, with no clock; the waits (`waitUntil`, `pollUntil`) only reach the states being checked (histogram on A, `.ready` on B, first frame settled), and a late first frame on B does not set `showsLive` (only the `didSet`s and `change` do), so no timing luck either way. Each checks its own bug input (overlay on and mask selected; filled slot armed, with `samplePixelsByteCount == 0`). The engineer's determinism evidence: 10 of 10 runs plus a structural argument (no clock); mine: 5 of 5 more, 3 of them under load. No suspected flake rate, so the structural argument is what carries it and it holds.
5. **`debugHasPendingRender`.** A read-only computed property, internal in the `PhotoApp` target, used only by the new tests (`grep`), same shape and place as the other `debug…` hooks. It changes no state and has no production caller.
6. **Project rules.** No migration, no edit-stack, render-hash or pipeline change (a frame the user does not see is not "how a stack renders"; `currentPipelineVersion` needs no bump), no UI strings, no dependency, no network or file writes. Tests are Swift Testing.

## Not filed
- `finishSession()` still ends with `isEditingSpots = false`, whose `didSet` calls `commitSpotNudge()` and so `change(...)`, which can ask for one more render after the reset when a spot nudge is pending and the last frame was interactive. Before the change too, so not this bug (the report's two cases); the same pending-render symptom, only when Edit Spots is on with a nudge pending, `showsLive` untouched. If it matters it will come back with #404.
- `renderTask`'s tail `if session === self.session` reads `self.session` on both sides, so it is always true. Pre-existing, harmless here.

## Follow-up
(Confirmations of fixes, not issues. Empty until the engineer's second pass.)

## Report notes
- Risk area (`docs/WORKFLOW.md`, Complexity and models): not squarely. No shared state across actors, no off-main work, no undo or `persist` change; the diff touches main-actor render-task and cancellation state in `finishSession()`. First pass on sonnet suits; the second pass is three lines, sonnet again.
- `/security-review`: not needed (no parser, subprocess, file writing or network).

# Second pass

Date: 2026-12-15. Reviewed: `b38e766..ffa89ad` (one commit, `ffa89ad`). Build and tests: `swift build --build-tests` clean; `swift test --filter PhotoAppTests` 6 of 6 passed (44 tests in 6 suites; 3 idle at 3.06 to 3.09 s, 3 with 8 `yes` processes at 3.09 to 3.18 s, stopped by PID, none left); `DEVELOPER_DIR=…/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3` Build complete, no warnings outside `PhotoCoreTests`. Full `swift test` not run.

## Verdict
C1 is fixed and the two new tests pin it. Ready for qa-tester.

## Follow-up
| # | Status | Commit | Notes |
|---|--------|--------|-------|
| C1 | Fixed | `ffa89ad` | `refinement?.cancel(); refinement = nil` now runs before the two moved assignments, so the token of the render in flight is cancelled before `requestRender` replaces it; the later `refinement?.cancel()` still cancels the replacement. |

- **Do the tests pin C1?** Yes. The orphaning is the defect: a token replaced without being cancelled. Each test takes the token the tool's own request stored (`debugRefinement` right after `showsMaskOverlay = true`, or after `armFringePicker(1)`), which is the token the render of that request checks, then leaves the photo and expects it cancelled. Without the fix `requestRender` in the `didSet` replaces it and nothing cancels it, so the check fails; with the fix it passes. A held render is not needed: `LiveRenderSession.render` checks only the token, so a cancelled token is what stops a render in flight. Both run synchronously on the main actor between the request and `follow`, with no clock; the result is the same whether or not the render has started.
- **Fail without the fix.** In a scratch copy of `HEAD` with only the two lines removed (`/private/tmp/claude-501/s/284674967493/scratchpad/nofix2`), `leavingCancelsTheRenderAskedForByTheMaskOverlay` and `leavingCancelsTheRenderAskedForByAnArmedFringeSlot` both fail at `Expectation failed: inFlight.isCancelled` (`EditorLiveModeLeakTests.swift:95` and `:112`); the two first-pass tests still pass there, as they should.
- **Order.** The two lines sit after `endOverlayFlash()` and before the moved assignments; `refinement` is read only by `requestRender`, `change` and `finishSession`, so cancelling it early changes nothing else. Nothing else in `finishSession()` moved.
- **`debugRefinement`.** A read-only computed property returning the token; no caller outside the new tests (`grep` of `Sources`: only its declaration; `DebugScript.swift` reads `debugRefinementStarts`, a different property). Same shape as `debugHasPendingRender`.
- **New findings.** None.
