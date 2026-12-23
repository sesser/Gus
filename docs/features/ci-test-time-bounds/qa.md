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

Update, 2026-12-16 (added with part 2): P1 passed on CI. In the run for the #411 merge (https://github.com/sesser/Gus/actions/runs/49829102161, `develop` at 7dabbf3, success) the suite "Debug script checks" passed (after 71 s) and `aFailedTrimShowsTheStoredTrimAgain` passed after 131 s. In the #412 run (https://github.com/sesser/Gus/actions/runs/49838008319) the same suite passed (71 s) and the trim test passed after 114 s, while another test of the old one-minute limits failed: that is part 2. P1 is therefore closed for those two tests; it is a pass, not a proof, since the #411 run was also green with the old limits on the other tests.

---

# Part 2: every one-minute test limit raised to ten minutes

Owner: qa-tester. Date: 2026-12-16. Step 4 of `docs/WORKFLOW.md`, for the reopened #410.
Tested: `bug/ci-test-time-limits` at 5b45fc3 (fix eb9f334, code review 93a388d, then only `status.md` wording; on `develop` 2c25e92), on an Apple M4 Pro, macOS 27.3; default toolchain, and Xcode 26.3 (Swift 6.2.4, the CI toolchain). The app was not launched: no app behavior changed, so there is no Script row, and no scratch library or bundle was made.

## Verdict (part 2)
Passes as far as this Mac can show: all ten one-minute limits are now ten minutes, no `.timeLimit(.minutes(1))` is left under `Tests/`, no test was added, removed or otherwise changed, and the eight affected suites pass on both toolchains. Whether the fix works is proven only by CI's "Build and test" on `develop` after the merge: the stall exists only on the runner and ten minutes is a margin over the 114 s seen (124 s in an earlier run), not a proof (P2).

## Acceptance criteria (part 2)
Criteria are the **Part 2** section of `status.md` and the reopening comment on issue #410 (scope: raise every one-minute test limit to ten minutes, tests only).

| Item | How | Evidence | Result |
|---|---|---|---|
| Expected: the failed-save tests, the other one-minute app suites and the four `SidecarSyncTests` tests no longer fail on the one-minute limit when the runner stalls | Test (compiles and passes locally) + Person | The eight suites below pass on both toolchains. Under the runner's stall: P2 | Open (P2) |
| Actual 1: `FailedSaveTests.theRestoreWaitsForQueuedWritesAndEmptiesUndoAgain` hit "Time limit was exceeded: 60.000 seconds" after 110 s (run 49838008319) | Test | `FailedSaveTests` suite limit is `.timeLimit(.minutes(10))` (`FailedSaveTests.swift:17`); the test is among its 19 and passes (0.1 to 2.5 s locally). Whether it survives the stall: P2 | Pass (locally); CI Open (P2) |
| Root cause: every one-minute limit can fire during the stall (app suites ran 100 to 107 s, the four `SidecarSyncTests` tests 81 to 90 s) | Check | The ten limits: six suites (`AdjustmentEditorTests`, `CullingUndoTests`, `DetectionSaveTests`, `EditorLiveModeLeakTests`, `FailedSaveTests`, `PublishModelTests`) and four `SidecarSyncTests` tests (`offlineMastersWaitAndReadOnlyFoldersFail`, `aFailedWriteIsRetriedOnTheNextRun`, `anUnreadableSidecarIsRetried`, `aFailedImportSidecarIsRetried`). All ten changed, one line each (`git diff 2c25e92..HEAD --numstat -- Tests`: 1/1 per file, 4/4 in `SidecarSyncTests`, 8/7 in `FailedSaveTests` with the comment). Run durations are the engineer's reading of CI's log; I confirmed only the failure line and the green #411 run | Pass |
| No `.timeLimit(.minutes(1))` left | Check | `git grep -n "minutes(1)" -- Tests` finds nothing (exit 1). Every remaining `.timeLimit` in `Tests/` (19 occurrences, including three doc comments) is `.minutes(10)` or prose: `git grep -n timeLimit -- Tests \| grep -v "minutes(10)"` lists only the comments in `FailedSaveTests.swift:604` and `Support/Waiting.swift:9, 94`. `DebugScriptCheckTests` has a 10-minute suite limit from part 1 | Pass |
| Tests only; no test added, removed or otherwise changed | Check | `git diff 2c25e92..HEAD --stat -- Sources Scripts .github Package.swift` is empty. The non-limit lines changed in `Tests/` are the six comment lines of the `FailedVideoSaveTests` doc comment; counts below | Pass |
| The doc comment on `FailedVideoSaveTests` is true | Check, by reading | It says the suite was split off when `FailedSaveTests` had a one-minute limit, that Swift Testing gives a test the shortest of its own and its suite's limits, and that both now carry ten minutes. Matches the code (lines 17 and 610) | Pass |
| A wait that never comes true still ends (the limit is not removed) | Check, by reading | `Support/Waiting.swift:9, 94` say the suite's `.timeLimit` cancels the task and the wait returns; the ten-minute limit does this at 10 minutes. Not run to the limit (a ten-minute run per check; part 1's throwaway package showed that the limit cancels) | Pass (by reading) |

### No test added or removed (counts, `@Test` and `@Suite` in the file, `2c25e92` then HEAD)

| File | `@Test` | `@Suite` | Tests in the filtered run |
|---|---|---|---|
| `Tests/PhotoAppTests/AdjustmentEditorTests.swift` | 7 -> 7 | 1 -> 1 | |
| `Tests/PhotoAppTests/CullingUndoTests.swift` | 8 -> 8 | 1 -> 1 | |
| `Tests/PhotoAppTests/DetectionSaveTests.swift` | 2 -> 2 | 1 -> 1 | |
| `Tests/PhotoAppTests/EditorLiveModeLeakTests.swift` | 4 -> 4 | 1 -> 1 | |
| `Tests/PhotoAppTests/FailedSaveTests.swift` | 19 -> 19 | 2 -> 2 | |
| `Tests/PhotoAppTests/PublishModelTests.swift` | 4 -> 4 | 1 -> 1 | |
| `Tests/PhotoAppTests/*` above | 44 -> 44 | 7 -> 7 | 44 tests in 7 suites (default toolchain) |
| `Tests/PhotoCoreTests/SidecarSyncTests.swift` | 19 -> 19 | 1 -> 1 | 19 tests in 1 suite |

44 + 19 = 63, the count Xcode 26.3's single run reports (63 tests in 8 suites; it merges the two runs). The counts of `@Test` before and after come from `git show 2c25e92:<file> | grep -c '@Test'` against the working copy. They match the per-suite counts in part 1 (`FailedSaveTests` 18 + `FailedVideoSaveTests` 1).

## Findings (part 2)
None. Code review's Nit C1 (the "5 times" wording in `status.md`, 124 s gives 4.8) was corrected in 5b45fc3; it does not touch tests.

## Scripts (part 2)
No debug script; the app was not launched. Commands run, filtered and bounded, in the worktree:

```
perl -e 'alarm 1200; exec @ARGV' swift test --filter "AdjustmentEditorTests|CullingUndoTests|DetectionSaveTests|EditorLiveModeLeakTests|FailedSaveTests|FailedVideoSaveTests|PublishModelTests|SidecarSync"
DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer perl -e 'alarm 1200; exec @ARGV' swift test --scratch-path .build-xcode26.3 --filter "AdjustmentEditorTests|CullingUndoTests|DetectionSaveTests|EditorLiveModeLeakTests|FailedSaveTests|FailedVideoSaveTests|PublishModelTests|SidecarSync"
git grep -n "minutes(1)" -- Tests
git diff 2c25e92..HEAD --stat -- Sources Scripts .github Package.swift
```

| Run | Result |
|---|---|
| Default toolchain (Swift 6.4.4) | Two test runs, both passed: 19 tests in 1 suite (`Sidecar sync`, 0.101 s) and 44 tests in 7 suites (Publish model, Culling and undo, Failed save, Failed video save, Detection save, Adjustment editor, Leaving a photo leaves live mode; 2.67 s). No errors or warnings in the output |
| Xcode 26.3 (Swift 6.2.4) | 63 tests in 8 suites passed in 2.90 s; each of the eight suites passed. No errors or warnings |
| `git grep "minutes(1)" -- Tests` | no output |
| `git diff ... -- Sources Scripts .github Package.swift` | no output |

What the runs show: the edit compiles and the tests still pass. They do not show the stall is survived: the stall (nothing finishing for 60 to 114 s) exists only on the runner and was not reproduced here; the old limits also pass locally. No test in these suites can fail without the change on this Mac, so there is no failing run of the unfixed code to show; the failing run is CI's (49838008319). Not run, as agreed: the full `swift test` (#376; the main session runs it).

Safety checks: the app was never launched; `pgrep -x Gus` finds none; no file in the owner's library folder (`~/Library/Application Support/Gus/Library`) is newer than the start of this run.

## For a person (part 2)
- **P2: watch CI's "Build and test (macos-26)" on `develop` after the merge, and for the next few merges.** In the Test step's log, look for the eight suites above passing (none of them with "Time limit was exceeded") and the Test step ending green. A single green run is weak evidence: the #411 merge run was green with the old limits. If a test fails on a time limit again, read the duration it reports: under 600 s means something other than these ten limits; at 600 s the stall has outgrown the margin and #410 reopens. No designer M-number applies (no UI). Not yet reported done by the owner.

## Not filed (part 2)
- Other tests with a wall-clock bound that a stall of this length could reach (`DispatchSemaphore.wait(timeout:)` of 30 or 60 s in `RemoteReviewFixTests` and `LibraryLockFailOpenTests`, 60 s bounds in `PublishJobTests` and `RemoteSessionTests`): none failed in CI's log and the owner scoped the change to the one-minute limits; the same as in part 1 and in `status.md`.
- Tests without any `.timeLimit` are unbounded locally; the Test step's 30-minute limit in `build.yml` bounds them in CI. Not changed; nothing was failing.
- `FailedVideoSaveTests` stays a separate suite although the reason for the split is gone; harmless, the engineer chose not to churn it.

## Follow-up (part 2)
Owner signed off on 2026-12-16, on commit c255bfa (the branch head: fix eb9f334, code review 93a388d, status wording 5b45fc3, QA c255bfa).

Before the sign-off the main session ran the full `swift test` on the branch (2155 tests plus 44 app-layer tests passed, bounded run) and `Scripts/build-app.sh all` (exit 0).

Check left open at sign-off:
- P2: watch CI's "Build and test" on `develop` after the merge and over the next few merges for any "Time limit was exceeded". Not yet reported done by the owner.
