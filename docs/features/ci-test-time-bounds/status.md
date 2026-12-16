Issue: #410 · Complexity: Routine

# CI: two tests fail on time bounds when the runner stalls: status

Owner: swift-macos-engineer. Part 1 (#411, merged): branch `bug/ci-test-time-bounds`,
from `develop` at `e68d1b0`. Part 2 (issue reopened): branch `bug/ci-test-time-limits`,
from `develop` at `2c25e92`; see **Part 2** at the end.

**Status: Done (part 1; part 2 below).** Next: code-reviewer (a test-only change), then qa-tester.

States: Not started · In progress · Done · Blocked · Deferred.

## Bug

**How it shows.** CI's "Build and test (macos-26)", step Test, fails on `develop`
after #408 (run https://github.com/sesser/Gus/actions/runs/49664810369, commit
`e68d1b0`) with two tests. It is not a local failure: on this Mac both pass in
under 2 s, and no local reproduction was made. The evidence is CI's log.

**Expected.** Both tests pass whatever the runner's speed, as they check logic,
not time.

**Actual.**

1. `DebugScriptCheckTests.comesTrueLater` ("A condition that comes true on a later
   read ends the wait then", #406): `Expectation failed: held` and
   `(reads → 2) == 4`, after 63 s.
2. `FailedSaveTests.aFailedTrimShowsTheStoredTrimAgain` (#408):
   `Time limit was exceeded: 60.000 seconds`, ended after 221 s.

**Root cause.** On the runner every one of about 2200 tests starts at once and
almost nothing finishes for the first 60 to 110 s (the last green run shows the
same stall), so wall-clock bounds in tests are reached by a stall, not by a defect.

1. `DebugScriptCheck.wait(timeout: .seconds(30), pollInterval: .milliseconds(1))`
   sleeps 1 ms between reads. The sleep resumed more than 30 s later, so the
   second read was at the deadline (`wait` reads the condition, then compares the
   clock with the deadline) and the wait returned false with `reads == 2`.
2. The suite had `.timeLimit(.minutes(1))`. The trim test is the suite's one video
   test and waits for a video to open (`video.state == .ready && video.frames !=
   nil`); video work takes minutes on the runner (PhotoCoreTests' video suites run
   255 to 460 s there and carry 10-minute limits). The other 18 tests of the suite
   ran 97 to 113 s and passed only because the limit did not fire during the stall.

**Fix (tests only; nothing under `Sources/` changed).**

- `Tests/PhotoCoreTests/DebugScriptCheckTests.swift`: `comesTrueLater` waits with
  a limit of 3600 s instead of 30 s. A wait's limit only decides a wait that
  fails; this one holds on its fourth read, however late that comes. The suite
  gets `.timeLimit(.minutes(10))` so a wait that stopped reading would fail in
  10 minutes with a recorded issue (cancelling the task makes `wait` read once
  more and return) and not take the hour.
- `Tests/PhotoAppTests/FailedSaveTests.swift`: `aFailedTrimShowsTheStoredTrimAgain`
  moved, unchanged, into its own suite `FailedVideoSaveTests` with
  `.timeLimit(.minutes(10))`, the limit the video suites use. It had to move: a
  test's own `.timeLimit` cannot lift its suite's (below), and a suite nested in
  `FailedSaveTests` inherits the parent's limit. `FailedSaveTests` keeps its minute
  and its other 18 tests are untouched.

**Swift Testing's rule for several limits.** The shortest wins. Source:
`Test.timeLimit` in swift-testing's `TimeLimitTrait.swift`: "If a test has more
than one time limit associated with it, the value of this property is the
shortest one" (the trait is recursive, so a suite's limit reaches its tests).
Checked by running, not only by reading: a throwaway package outside the
repository (scratchpad, deleted) with a suite `.timeLimit(.minutes(1))` holding a
test `.timeLimit(.minutes(10))` that sleeps 75 s failed with "Time limit was
exceeded: 60.000 seconds" after 64 s (Xcode 26.3, Testing library 1501).

**The test that fails without the fix.** Both are load-dependent, so there is no
failing local run of the unfixed code; the failing run is CI's (above). Why each
fixed test no longer depends on the runner's speed:

- `comesTrueLater`: its result is a function of the read count. The condition
  holds on read 4, and `wait` checks the condition before it checks the clock, so
  `held` is true and `reads == 4` whenever the clock at reads 2 to 4 is before
  the deadline, i.e. unless the test is stalled for an hour in total. Nothing
  else (no shared state, no pool order) enters the result. A 2 to 3 minute stall
  is 2 to 3 orders of magnitude inside the bound; a 30 s bound was inside it.
- `aFailedTrimShowsTheStoredTrimAgain`: it waits with `waitUntil`, which uses no
  clock and wakes on the model's own change, so the only time bound on it was the
  suite's limit. That bound is now 10 minutes, the same as the video suites'
  that ran 255 to 460 s on the runner: a stall like the one seen (221 s for this
  test) is inside it with a factor of 2.7. A video that never opens still ends in
  failure at 10 minutes (cancellation), not a hang.

## Sibling wait tests checked (`DebugScriptCheckTests`)

- `holdsAtOnce` (limit 30 s): not exposed. The condition is true on the first
  read, and `wait` reads it before looking at the clock, so the limit is never
  consulted. Left at 30 s.
- `neverHolds` (limit 100 ms, poll 10 ms): not exposed to a long stall. It
  expects false after at least 100 ms, which a late sleep only makes longer; the
  second read happens after the sleep whatever its length. One residual: if the
  thread were descheduled for more than 100 ms between `wait` taking its
  deadline and its first clock check (a few instructions apart), the first
  check would end the wait with `reads == 1` and `#expect(reads >= 2)` would
  fail. That is not a sleep stall, needs a descheduling inside a window of
  nanoseconds, and nothing in the failed run's log shows it; not changed.
- The other tests in the file parse and compare strings; they use no clock.

## Video work gate

`.videoWork` (Tests/PhotoCoreTests/Support/VideoWork.swift) is in the
PhotoCoreTests target. `PhotoAppTests` depends on `PhotoApp`, `PhotoCore`, `PhotoUI`
and `PhotoFixtures` only, so using the gate there would need it moved to shared
test infrastructure (a new test-support target or `PhotoFixtures`): not built,
as the brief says. The trim test therefore does not take the gate, and its
synthetic-video write and frame read are not serialized with PhotoCoreTests'
video suites (#369's VideoToolbox failures happened under that load). It is one
test of 1 s of 64x32 video, and nothing shows it failing that way. If it ever
does, the cost is the shared gate.

## Results

- `swift test --filter DebugScriptCheckTests` (default toolchain, Xcode on this
  Mac): 11 tests passed in 0.102 s.
- `swift test --filter "FailedSaveTests|FailedVideoSaveTests"`: 19 tests in 2
  suites passed (18 + the moved one) in 1.6 s.
- CI toolchain (Xcode 26.3, Swift 6.2.4, `/Applications/Xcode_26.3.app`), with
  `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer`:
  `swift build --build-tests --scratch-path .build-xcode26.3` built clean
  (cold, 117 s, exit 0); then `swift test --scratch-path .build-xcode26.3
  --filter DebugScriptCheckTests` (11 passed) and `--filter
  "FailedSaveTests|FailedVideoSaveTests"` (19 passed in 2 suites).
- Not run: the full `swift test` (it has hung in video export on this Mac, #376).
  Every run was filtered and bounded with `perl -e 'alarm N; exec @ARGV'`.

## Not filed

- Other tests with wall-clock bounds that a 2 to 3 minute stall could reach
  were not audited beyond `DebugScriptCheckTests`. Seen in passing:
  `DispatchSemaphore.wait(timeout: .now() + 30 or 60)` in
  `RemoteReviewFixTests` (line 379) and `LibraryLockFailOpenTests` (lines 374,
  385). They did not fail in the failed run, so nothing shows them failing; not filed.
- The other one-minute suites in `Tests/PhotoAppTests` (Adjustment editor,
  Culling and undo, Publish model, Detection save, the rest of
  `FailedSaveTests`) keep their limits, per the brief. They ran 97 to 124 s on
  CI and passed because the limit did not fire during the stall; the same risk
  holds for them. If the owner wants it closed, the one-line change is a
  longer `.timeLimit` per suite.

## Part 2: every one-minute test limit raised to ten minutes

Branch `bug/ci-test-time-limits`, from `develop` at `2c25e92` (after #412). Tests
only; nothing under `Sources/`, `Scripts/` or `.github/` changed.

### The new failure

CI on `develop` went red again after #412 (run
https://github.com/sesser/Gus/actions/runs/49838008319). Not a local failure and
no local reproduction was made; the evidence is CI's log.
`FailedSaveTests.theRestoreWaitsForQueuedWritesAndEmptiesUndoAgain` failed after
110 s with `FailedSaveTests.swift:338: Time limit was exceeded: 60.000 seconds`,
then `Waiting.swift:25: Cancelled (the time limit?) while waiting for a
condition` and `FailedSaveTests.swift:657: (model.failedSaveRestores → 0) ==
(count → 1)`. The last two follow from the cancellation: the time limit
cancelled the test's task, `waitUntil` recorded its issue and returned, and the
next `#expect` then saw the state before the wait would have ended. #412's
change is not at fault: the two tests fixed in part 1 passed in that run.

### Root cause

The same as part 1. On the runner all about 2200 tests start at once and little
finishes for the first 60 to 110 s. In that run all 19 failed-save tests took 91
to 114 s, every one-minute app suite ran 100 to 107 s, and the four one-minute
`SidecarSyncTests` tests took 81 to 90 s. A `.timeLimit` is enforced late during
the stall, so it fires for whichever test is still waiting at that moment, and
every one-minute test can fail on any run. Part 1 fixed the two tests that
failed that day and left the others, because the brief said so and nothing had
failed; this run showed they are the same risk (part 1's Not filed section
named it).

### What changed

`.timeLimit(.minutes(1))` became `.timeLimit(.minutes(10))` in:

- `Tests/PhotoAppTests/AdjustmentEditorTests.swift`, `CullingUndoTests.swift`,
  `DetectionSaveTests.swift`, `EditorLiveModeLeakTests.swift`,
  `FailedSaveTests.swift`, `PublishModelTests.swift`: the suite limit (six suites).
- `Tests/PhotoCoreTests/SidecarSyncTests.swift`: the test limits on
  `offlineMastersWaitAndReadOnlyFoldersFail`, `aFailedWriteIsRetriedOnTheNextRun`,
  `anUnreadableSidecarIsRetried` and `aFailedImportSidecarIsRetried` (four tests).

`git grep -n "minutes(1))" -- Tests` finds nothing now.

Comment fixed: the doc comment on `FailedVideoSaveTests` (in `FailedSaveTests.swift`)
said a longer limit could not lift `FailedSaveTests`' minute. It now says why the
suite was split (Swift Testing gives a test the shortest of its own and its
suite's limits), that both suites now carry ten minutes, and that it stays
separate (no churn). The doc comments on `waitUntil` and `pollUntil`
(`Support/Waiting.swift`) say "the suite's `.timeLimit`" without a figure and
are still true. Checked with `git grep -n -i "one minute\|1 minute\|minutes(1)\|60 s"
-- Tests docs/features/ci-test-time-bounds Scripts`: what remains is not about
these limits (other suites' 60 s bounds in `PublishJobTests` and
`RemoteSessionTests`, part 1's text and the reviews, which record the history and
are not edited).

### The four `SidecarSyncTests` tests

Each is a plain sequence of `await`s on the sync actor and the catalog (SQLite and
file operations in a temporary folder), with `chmod` to make a folder
read-only or an `.xmp` unreadable. None sleeps, polls, or reads a clock (grep for
`sleep|Duration|.seconds|deadline|timeout|ContinuousClock|milliseconds` in the
file finds nothing; the two `Date().addingTimeInterval(5)` calls set a file's
modification time in two other tests and are not waits).

What the limit guards against: a call that never returns. Three of them
(`aFailedWriteIsRetriedOnTheNextRun`, `anUnreadableSidecarIsRetried`,
`aFailedImportSidecarIsRetried`) are the #391 rules "a failed write is not retried
in the same run" and "no loop": if `processQueue` kept retrying a failing master
it would not return. `offlineMastersWaitAndReadOnlyFoldersFail` has the same
shape (a run that must end with `failed == 1`). A loop like that is ended by the
limit, at 10 minutes instead of 1, well inside CI's 30-minute Test step
(`build.yml`). They need no longer than a normal run needs
(0.1 s locally for the whole suite), so ten minutes is a bound for a defect, not
a budget.

No other wall-clock bound in these four tests or in the rest of
`SidecarSyncTests`. Nothing to report or ask.

### Why the stall seen no longer reaches these limits

Per WORKFLOW's Determinism claims, a structural argument rather than a run
count, because the failure is a stall of the runner, which cannot be produced
here:

- None of the ten limits is the only thing that decides what a test checks. They
  decide a test that does not finish. The assertions in these tests depend on
  state, not on elapsed time: `waitUntil` and `pollUntil` use no clock (they
  wake on the model's change or on a main-actor turn), and the app suites and
  `SidecarSyncTests` contain no `sleep`, `Duration`, deadline or timeout (grep
  above, plus `Tests/PhotoAppTests`). So the `.timeLimit` was the only wall-clock
  bound in them, and it is the one raised.
- A test now fails on the limit only if it takes more than 600 s. The worst time
  seen for any of these tests in the failed run is 114 s (and 124 s in an
  earlier run, per part 1's code review): 600 s is about 5 times
  the worst: 5.3 times the 114 s of this run, 4.8 times the 124 s of the earlier one. The slowest
  CI test of any kind seen (the video suites, 255 to 460 s) already runs under
  the same 10-minute limit. This is a margin, not a proof that no stall can
  exceed it: a stall longer than 10 minutes would also exhaust the 30-minute
  Test step soon after, and the failure would name itself.
- A wait that never comes true still ends. The limit is not removed: on expiry
  Swift Testing cancels the test's task, `waitUntil` and `pollUntil` check
  `Task.isCancelled`, record an issue and return, and the test fails after 10
  minutes. Verified by reading `Support/Waiting.swift`; not run to the limit (a
  ten-minute run per check was not worth it, and part 1's throwaway package
  already showed that the limit cancels).

### Results (part 2)

- Default toolchain (the Xcode on this Mac, Swift 6.x): `swift build --build-tests`
  complete (19.9 s). `perl -e 'alarm 1200; exec @ARGV' swift test --filter
  "AdjustmentEditorTests|CullingUndoTests|DetectionSaveTests|EditorLiveModeLeakTests|FailedSaveTests|FailedVideoSaveTests|PublishModelTests|SidecarSync"`:
  the run prints two test runs, 19 tests in 1 suite (`SidecarSyncTests`, 0.1 s)
  and 44 tests in 7 suites (the app suites, 3.0 s), all passed.
- CI toolchain (Xcode 26.3, Swift 6.2.4, `/Applications/Xcode_26.3.app`), with
  `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer`:
  `swift build --build-tests --scratch-path .build-xcode26.3` built clean (exit 0,
  19 s, warm scratch path from part 1); the same filtered, bounded `swift test
  --scratch-path .build-xcode26.3 --filter ...`: 63 tests in 8 suites passed in
  3.2 s, no warnings or errors in the output.
- These runs show the edit compiles and the tests still pass. They do not show
  the stall is survived: the stall exists only on the runner, and no local
  reproduction was made. CI's "Build and test" on `develop` after the merge is
  the check (QA's P1 for part 1 applies again).
- Not run: the full `swift test` (it has hung on this Mac, #376; the main session
  runs it).

### Review findings (part 2)

- C1 (ratio wording in the structural argument): fixed. It now gives 5.3 times the
  114 s of this run and 4.8 times the 124 s of the earlier one.

### Not changed, as the brief says

- `DispatchSemaphore.wait(timeout:)` in `RemoteReviewFixTests` and
  `LibraryLockFailOpenTests` (still not failing anywhere), and sharing
  `.videoWork` across targets.
- The 10-minute limit is not applied to tests that carry no limit; none was
  failing.

## README

No change.
