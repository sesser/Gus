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
