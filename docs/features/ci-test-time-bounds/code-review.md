# CI: two tests fail on time bounds when the runner stalls: code review

Owner: code-reviewer. Date: 2026-12-15. Step 4 of `docs/WORKFLOW.md`.
Reviewed: `bug/ci-test-time-bounds`, e68d1b0..6930eee (one commit, tests and `status.md` only; nothing under `Sources/`, `Scripts/` or `Package.swift`). Build and tests: `swift test --filter DebugScriptCheckTests` (11 passed) and `--filter "FailedSaveTests|FailedVideoSaveTests"` (19 passed in 2 suites), each bounded with `perl -e 'alarm 1200'`, default toolchain, clean build. The full `swift test` was not run (#376).

## Verdict
Ready for qa-tester. Both fixes do what the Bug section says, neither test checks less than before, and the structural arguments in `status.md` hold. No findings.

## Findings
| # | Severity | Where | Finding | Failure | Rule |
|---|----------|-------|---------|---------|------|
| None | | | | | |

## Questions
None.

## Checked and fine
- **The moved test is unchanged.** The 30 indented lines removed from `FailedSaveTests` and the 30 added to `FailedVideoSaveTests` are identical (compared line by line after the diff, including indentation and doc comment). The new suite carries `@MainActor` like the old one, and the file's `CoreMedia` import is still used. The old suite's other 18 tests and its minute are untouched. The test's setup, `#require`s and all five `#expect`s are the same, so it checks what it did.
- **Shortest `.timeLimit` wins.** Confirmed by running, not from the engineer's word: a throwaway package in the scratchpad (outside the repository) with a suite `.timeLimit(.minutes(1))` holding a test `.timeLimit(.minutes(10))` that sleeps 75 s failed with "Time limit was exceeded: 60.000 seconds" after 64 s (Testing library 2503, Xcode 27 toolchain; the engineer saw the same on 26.3 / 1501). So the move to a suite of its own is necessary, and a nested suite would inherit the minute, as the doc comment says.
- **`comesTrueLater` depends on the read count, not the clock.** `DebugScriptCheck.wait` (`Sources/PhotoCore/Launch/DebugScriptCheck.swift:104`) reads the condition before it compares the clock with the deadline and sleeps `min(poll, remaining)`; with a 3600 s deadline, reads 2 to 4 each pass the clock check unless the test as a whole is stalled an hour. The failed run's `reads → 2` after 63 s matches the stated cause (read 2 landed after the 30 s deadline). No shared state or pool order enters the result. This is a written structural argument per **Determinism claims**; no run count is claimed or needed, since the failure was a bound being crossed, not a probabilistic one. It was not run under load here.
- **Nothing is lost by the 3600 s limit.** The test checks "holds on the fourth read", not the timeout path; `neverHolds` still covers the deadline. A broken `wait` that returned early or late would still fail `held` or `reads == 4`. The one change in behavior is a broken `wait` that never returns: before this commit the suite had no limit at all (it would hang); now the new 10-minute suite limit cancels the task, and `wait` then reads once more (`Task.isCancelled`) and returns false, so the test fails with a recorded issue. A broken `wait` that slept the whole remaining time instead of `min(poll, remaining)` would now fail after 10 minutes, not 30 s: slower to fail, still caught.
- **The 10-minute limit on `DebugScriptCheckTests` is safe.** It is added to a suite that had none; the other 10 tests are string parsing and comparison, plus `holdsAtOnce` and `neverHolds`, and none comes near it. It is the limit the video suites use (`HDRVideoTests`, `VideoFormatTests` and others).
- **The trim test has no other time bound.** `waitUntil`, `pollUntil`, `settle`, `restored` and the `OneShot` machinery in `Tests/PhotoAppTests/Support/Waiting.swift` use no clock (grep for `Duration`, `.seconds`, `sleep`, `deadline`, `timeout` in `Support/` and `FailedSaveTests.swift` finds none), so the suite limit was its only bound. If a video never opens, `waitUntil` returns on cancellation with a recorded issue after 10 minutes: a failure, not a hang. The 10-minute figure is 2.7 times the 221 s seen and sits inside the video suites' 255 to 460 s range.
- **Sibling audit.** `holdsAtOnce`: true on the first read, returns before the clock is consulted; correctly left at 30 s. `neverHolds` (100 ms, poll 10 ms): a late sleep only lengthens it; the second read follows the sleep, so `reads >= 2` and the elapsed check hold however long the stall. The residual the engineer names (descheduled between `deadline` and the first clock check, which has no suspension point between them) is a window of a few instructions; agreed, not worth a change. The other tests use no clock.
- **`.videoWork` gate.** It lives in the PhotoCoreTests target, which PhotoAppTests does not depend on; not taking it is a stated and reasonable choice for one 1 s, 64x32 synthetic video. Not a finding.
- **No doc left stale.** `docs/features/persist-failure-rollback/` names the test and `FailedSaveTests` as of its own merge (a record); nothing else points to the old suite for this test. `README`: no change needed.
- **Rules.** Swift Testing, no sleeps added, no tolerance loosened, no golden touched, no strings, branding, persisted names, dependencies or parsers involved.

## Not filed
- The other one-minute suites in `Tests/PhotoAppTests` (Adjustment editor, Culling and undo, Publish model, Detection save, the remaining 18 `FailedSaveTests`) ran 97 to 124 s on CI and pass only because their limit did not fire during the stall. The issue's scope leaves them to the owner; nothing shows them failing, so no issue is proposed. If a stall one minute longer than the last run's hits one, the fix is the one-line `.timeLimit` change (a stall of that size would also hit the new suites' neighbours, so the failure would name itself).
- `DispatchSemaphore.wait(timeout:)` at `RemoteReviewFixTests` and `LibraryLockFailOpenTests` (the engineer's note): same reason, no failure shown.

## Follow-up
None yet: no findings to confirm.

---

# Part 2: every one-minute test limit raised to ten minutes

Owner: code-reviewer. Date: 2026-12-16. Step 4 of `docs/WORKFLOW.md`.
Reviewed: `bug/ci-test-time-limits`, 2c25e92..eb9f334 (one commit: ten `.timeLimit` figures in `Tests/`, one doc comment, and `status.md`; nothing under `Sources/`, `Scripts/`, `.github/` or `Package.swift`). Build and tests: default toolchain, `perl -e 'alarm 1200; exec @ARGV' swift test --filter "AdjustmentEditorTests|CullingUndoTests|DetectionSaveTests|EditorLiveModeLeakTests|FailedSaveTests|FailedVideoSaveTests|PublishModelTests|SidecarSync"`: all passed (44 tests in 7 suites, 3.0 s, plus `SidecarSyncTests`). The full `swift test` was not run (#376). Not run to a limit: see "Checked and fine".

## Verdict (part 2)
Ready for qa-tester. The change is what the issue's scope says and nothing else in `Tests/` moved; the ten-minute limits still end a cancellation-aware wait and `processQueue`'s loop, and the worst case fits the Test step's 30 minutes. One nit in `status.md`'s arithmetic.

## Findings (part 2)
| # | Severity | Where | Finding | Failure | Rule |
|---|----------|-------|---------|---------|------|
| C1 | Nit | `docs/features/ci-test-time-bounds/status.md`, "Why the stall seen no longer reaches these limits", second bullet | "600 s is 5 times the worst" is 5.3 times 114 s but 4.8 times the 124 s it names in the same sentence. | The ratio the margin rests on is slightly overstated; the conclusion is unchanged. Say "about 5 times" or give 4.8. | `docs/WORKFLOW.md` Determinism claims (state the margin as it is) |

## Questions (part 2)
None.

## Checked and fine (part 2)
- **No one-minute limit left, nothing else changed in the tests.** `git grep -n "timeLimit" -- Tests` finds 19 uses; every figure is `.minutes(10)`, and the only other matches are comments. No `.minutes(` with another figure and no `.seconds(` limit exists. The test diff is exactly ten one-token changes (six suite attributes in `Tests/PhotoAppTests`, four test attributes in `SidecarSyncTests`: `offlineMastersWaitAndReadOnlyFoldersFail`, `aFailedWriteIsRetriedOnTheNextRun`, `anUnreadableSidecarIsRetried`, `aFailedImportSidecarIsRetried`) plus the `FailedVideoSaveTests` doc comment. No tolerance, golden or assertion touched.
- **The comment is now true and nothing else states the old figure.** The `FailedVideoSaveTests` comment says why the suite was split (shortest limit wins, confirmed in part 1 by running it), that both carry ten minutes and that it stays separate. `Waiting.swift` says "the suite's `.timeLimit`" with no figure. The remaining "60 s" and "a minute" matches in `Tests/` (`RemoteReviewFixTests:370`, `RemoteSessionTests:18`, `PublishJobTests`, `RAWDecodeGraphTests:346`) are other bounds or a build-time remark, not these limits. `CLAUDE.md`, `.claude/` and `docs/WORKFLOW.md` name no figure.
- **No other wall-clock bound in these suites.** `git grep -Ei "sleep|Duration|\.seconds|timeout|deadline|Clock|bound|interval"` over `Tests/PhotoAppTests` finds only two `createDirectory(... withIntermediateDirectories ...)` lines; over `SidecarSyncTests.swift` only two `Date().addingTimeInterval(5)` that set a file's modification time. So the engineer's claim holds for the test code. The code under test has bounds (`PublishModel.endingBound`, 10 s; `PhotoLibraryPublishJob.interruptedDelays`), but `PublishModelTests` sets neither, never makes a share link and never fails an add as interrupted, so they are not exercised (read, not traced past that).
- **A ten-minute limit still ends the waits.** `waitUntil`, `pollUntil` and `awaitCompletion` (`Waiting.swift`) each handle cancellation (`withTaskCancellationHandler` firing the one-shot, `Task.isCancelled` checks), record an issue and return, so a wait that never comes true fails at 10 minutes. The cancel-before-register race is covered by `OneShot` (`fired` is set first, `set` then resumes at once). Not run to the limit (ten minutes a check; part 1 already ran a throwaway package showing the limit cancels).
- **The limit only ends what honors cancellation, which is unchanged by this commit.** In a throwaway package in the scratchpad (outside the repository, since deleted) a test awaiting a continuation that is never resumed, under `.timeLimit(.minutes(1))`, was still running after 4 minutes on the Xcode 27 toolchain (killed by hand). So `Gate.wait()` (no cancellation handler) would hang a test, not fail it, at 1 minute and at 10 alike; the tests open each gate in a `defer`, as the comment on `Gate` says. Same before and after this commit, so not a finding.
- **A loop in `SidecarSyncTests` is ended.** `SidecarSync.processQueue` (`Sources/PhotoCore/Sidecars/SidecarSync.swift:95-96`) calls `try Task.checkCancellation()` at the top of each pass, so a pass-after-pass retry of a failing master (the defect #391's tests guard) ends by cancellation when the limit fires, and the test fails. A loop with no pass boundary (a spin inside one `sync`) would not be ended by any limit, at 1 minute or 10.
- **Worst case fits the Test step's 30 minutes (`build.yml`).** Tests run concurrently and a hung wait is a suspension, not a blocked thread, so hung tests overlap rather than add: a run with hangs lasts about the later of the normal run (344 to 522 s) and the hung test's start plus 600 s. These tests start in the first minutes, so about 12 minutes, one hang or fifty. With the signal-11 retry (a crash ends the first run at its crash, which comes from the GPU tests within the normal run's span, so at most about 9 minutes), a retry that hangs adds about 12: roughly 21 minutes. The absolute edge (a hung test starting at the very end of both runs) is about 9 + 9 + 10 = 28 minutes, still under 30, and needs coincidences nothing suggests. The video suites already run 255 to 460 s under 10-minute limits in that step. The step's comment ("A hang then fails here") concerns hangs no limit ends and stays true.
- **Structural argument in `status.md`.** It is a margin and says so ("a margin, not a proof"): the worst 114 s (124 s in an earlier run) against 600 s, no test decides anything by elapsed time, and the failure is a runner stall that cannot be reproduced here. That is what Determinism claims asks for, with no run count claimed, and it names the check: CI on `develop` after the merge. Its "Results" section says what the local runs do and do not show.
- **Rules.** Swift Testing, no sleeps added, no strings, branding, persisted names, parsers, subprocesses, network or dependencies involved; `/security-review` not needed.

## Not filed (part 2)
- `Gate.wait()` has no cancellation handler, so a test that awaits a gate nobody opens hangs until the Test step's limit instead of failing at its `.timeLimit` (shown above). Pre-existing, every use opens its gate in a `defer`, and nothing has failed this way: no issue.
- The 600 s limits leave 1.3 times the longest video suite (460 s) of room, as before this commit: not touched here, and those limits date from #399.

## Follow-up (part 2)
None yet: C1 is a nit for the engineer to fix or drop; no confirmation needed.
