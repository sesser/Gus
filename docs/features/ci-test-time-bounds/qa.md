# CI: two tests fail on time bounds when the runner stalls: QA

Owner: qa-tester. Date: 2026-12-15. Step 4 of `docs/WORKFLOW.md`.
Tested: `bug/ci-test-time-bounds` at d8d698a (on `develop` e68d1b0), on an Apple M4 Pro (14 cores), macOS 27.3 (26C62); default toolchain Swift 6.4.4 (`/Applications/Xcode.app`), and Xcode 26.3 (Swift 6.2.4).

## Verdict
Passes as far as this Mac can show: both fixed tests and their suites pass on both toolchains, no test was lost in the move, and the change touches only the two test files. The fix itself is proven only by CI's run on `develop` after the merge, because the failure needs the runner's stall, which this Mac does not have (P1).

## Acceptance criteria
A bug fix has no PRD; the criteria are the **Bug** section of `status.md` and issue #410. The app was not launched (no app behavior changed), so there are no Script rows.

| Item | How | Evidence | Result |
|---|---|---|---|
| Expected: both tests pass whatever the runner's speed (logic, not time) | Test + Person | Both pass locally on both toolchains (below). Under a stalled CI runner: P1 | Open (P1) |
| Failure 1: `comesTrueLater` fails on a 30 s wait limit when a 1 ms sleep returns late | Test, by reading | `DebugScriptCheckTests.comesTrueLater`: limit is now 3600 s (diff `Tests/PhotoCoreTests/DebugScriptCheckTests.swift`). The result is the read count: `wait` reads the condition before it looks at the clock, so `held` and `reads == 4` need only that the clock at reads 2 to 4 is before the deadline. The `#expect`s on `held` and `reads == 4` are unchanged. Passes | Pass (locally); CI Open (P1) |
| Failure 1, suite guard: a wait that never holds ends in failure, not an hour | Test, by reading | Suite `.timeLimit(.minutes(10))` added; `neverHolds` (100 ms limit) and `holdsAtOnce` unchanged and pass | Pass |
| Failure 2: `aFailedTrimShowsTheStoredTrimAgain` exceeds the suite's 60 s limit while the video opens | Test, by reading | Moved, with an identical body (checked: lines of the old and the new test compared with `diff`, no difference), into suite `FailedVideoSaveTests` with `.timeLimit(.minutes(10))`, the limit the video suites use. `FailedSaveTests` keeps its minute and its 18 other tests. Passes | Pass (locally); CI Open (P1) |
| Root cause claim: the shortest of a suite's and a test's limits wins, so the test had to leave its suite | Check (author's, not repeated) | `status.md` reports a throwaway package on Xcode 26.3 that failed at 60 s with a test limit of 10 minutes inside a suite limit of 1 minute. Not repeated here; the move to a suite of its own does not depend on it being otherwise | Accepted |
| Nothing under `Sources/` changed; no test lost | Check | `git diff e68d1b0..HEAD --stat`: only the two test files plus `docs/features/ci-test-time-bounds/`. Counts below | Pass |

### No test lost

| File | `@Test` before (e68d1b0) | after | Run result after |
|---|---|---|---|
| `Tests/PhotoAppTests/FailedSaveTests.swift` | 19 | 19 (18 in `FailedSaveTests` + 1 in `FailedVideoSaveTests`) | 19 tests in 2 suites passed |
| `Tests/PhotoCoreTests/DebugScriptCheckTests.swift` | 11 | 11 | 11 tests in 1 suite passed (the run counts parameterized cases inside those 11) |

`aFailedTrimShowsTheStoredTrimAgain` occurs once in `Tests/`, in the new suite.

## Findings
None.

## Scripts
No debug script: the change is tests only and the app was not launched. Commands run, each filtered and bounded:

```
perl -e 'alarm 1200; exec @ARGV' swift test --filter DebugScriptCheckTests
perl -e 'alarm 1200; exec @ARGV' swift test --filter "FailedSaveTests|FailedVideoSaveTests"
DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer perl -e 'alarm 1200; exec @ARGV' swift test --scratch-path .build-xcode26.3 --filter DebugScriptCheckTests
DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer perl -e 'alarm 1200; exec @ARGV' swift test --scratch-path .build-xcode26.3 --filter "FailedSaveTests|FailedVideoSaveTests"
```

| Run | Result |
|---|---|
| Default toolchain, `DebugScriptCheckTests` | 11 tests in 1 suite passed, 0.102 s; `comesTrueLater` 0.007 s |
| Default toolchain, `FailedSaveTests\|FailedVideoSaveTests` | 19 tests in 2 suites passed, 0.927 s; the trim test 0.924 s |
| Xcode 26.3 (Swift 6.2.4, the CI toolchain), `DebugScriptCheckTests` | 11 passed, 0.103 s |
| Xcode 26.3, `FailedSaveTests\|FailedVideoSaveTests` | 19 in 2 suites passed, 0.998 s |

### Under CPU load (nothing committed)
42 busy-loop processes (`perl -e 'alarm 240; 1 while 1'`, each ends itself after 240 s) on 14 cores, load average 24 to 30, then the two filtered suites on the default toolchain:

- `DebugScriptCheckTests`: 11 passed, `comesTrueLater` 0.005 s.
- `FailedSaveTests|FailedVideoSaveTests`: 19 in 2 suites passed in 4.36 s; the trim test took 4.36 s (0.92 s unloaded).

What this proves: the fixed tests are not flaky under ordinary CPU contention, and the trim test is slowed about 5x by it and still passes. What it does not prove: nothing like CI's stall (no test finishing for 60 to 110 s, a 1 ms sleep returning after more than 30 s) was reproduced; the load made the tests four to five times slower at most, not a thousand times. It is not a reproduction of the CI failure, and the unfixed tests were not run under it, so it does not show that the old code would have failed. No load processes remain (`pgrep` finds none).

## For a person
- **P1: watch CI's "Build and test (macos-26)" run on `develop` after the merge.** Look for `DebugScriptCheckTests.comesTrueLater` and `FailedVideoSaveTests.aFailedTrimShowsTheStoredTrimAgain` passing in the Test step's log. Covers the **Expected** item above; no designer M-number applies (no UI). If either fails again, it is a time bound the stall still reaches: reopen #410. The other one-minute suites in `Tests/PhotoAppTests` (listed under Not filed) carry the same risk and also show there if the stall lengthens.

## Not filed
- Other one-minute suites in `Tests/PhotoAppTests` (Adjustment editor, Culling and undo, Publish model, Detection save, the rest of `FailedSaveTests`) ran 97 to 124 s on CI and pass only because the limit did not fire; the issue's scope leaves them alone unless the owner says so, and `status.md` records the one-line fix.
- `DispatchSemaphore.wait(timeout:)` of 30 or 60 s in `RemoteReviewFixTests` and `LibraryLockFailOpenTests` did not fail in the failed run; nothing shows them failing (already in `status.md`).
- `.videoWork` is not applied to the moved trim test (the gate lives in PhotoCoreTests' target); `status.md` explains it. Not a finding: one 1 s synthetic video, and nothing shows it failing that way.
- The full `swift test` was not run (it has hung on this Mac, #376); the main session runs it before the pull request.

## Follow-up
Owner signed off on 2026-12-16, on commit 12ac720 (the branch head: fix 6930eee, code review d8d698a, QA 12ac720).

Before the sign-off the main session ran the full `swift test` on the branch (2155 tests plus 40 app-layer tests passed, bounded run) and `Scripts/build-app.sh all` (exit 0).

Check left open at sign-off:
- P1: watch CI's "Build and test" run on `develop` after the merge, and confirm `DebugScriptCheckTests.comesTrueLater` and `FailedVideoSaveTests.aFailedTrimShowsTheStoredTrimAgain` pass. Not yet reported done by the owner.
