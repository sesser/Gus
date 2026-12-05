Issue: #308 · Complexity: Hard

# `stopDuringRetryCheck` independent of wall time: status

Owner: swift-macos-engineer. Bug fix (no PRD or design, `docs/WORKFLOW.md`
"Bug fixes"). Branch `bug/retry-check-test-timeout`, from `develop` at
`4976172` (which has the merge of #309, the fix of #259). Follow-up of
`docs/features/ci-wall-time-tests/qa.md` Q1.

**Status: Done** (2026-11-28; the fix is `477d48f`). Next: code-reviewer (on opus: Complexity Hard,
network code), then qa-tester. No UI changed, so no design review.

States: Not started · In progress · Done · Blocked · Deferred.

## Bug

**Steps to reproduce** (before the fix; macOS 27.2, M4 Pro, 14 cores). In
`Tests/PhotoCoreTests/PublishJobTests.swift`, `stopDuringRetryCheck`, insert
`try await Task.sleep(for: .seconds(31))` on the line before `retry.cancel()`
(the first Stop, "while the server is being asked"), then
`swift test --filter "PublishJobTests/stopDuringRetryCheck"`.

**Expected.** A test fails only when the behaviour it guards is broken (a Stop
during Retry Failed's server check calls the retry off and leaves the run as it
was). How long the test's own task takes to issue the Stop decides nothing.

**Actual.** Fails after 31.8 s at the `.calledOff` check:
`not called off: .checkStopped(… ending: .stopped(.checkFailed(.unreachable(reason:
"The request timed out.", isLocalHost: true))), endedAt: 30 s after it started)`.
Unaided it passed (0.2 s here; up to 60 s for the whole test in #259's loaded
runs): it was never seen to fail on its own.

**Root cause.** The test held the check with the fake server's
`.slowCheck(.seconds(30))` (head and half of `/server/version`'s body, a 30 s
pause, the rest), and the client `PublishConnection.connect` builds has the
app's 30 s idle timeout (`RemoteHTTPSession.requestTimeout`). Both ends of
the check therefore finish about 30 s after the server sees the request: the
answer completes, or URLSession gives up ("The request timed out."). The
test's Stop had to land inside that window; a later Stop found the check
already over with `.failed(.unreachable)`, so `PublishRetry.perform` (rightly)
returned `.checkStopped`. The product behaves as designed; the test raced a
clock.

**Test that fails without the fix.** `PublishJobTests.stopDuringRetryCheck`
with the 31 s delay above: fails on `develop` (`4976172`), passes with the fix
(see **Checked**).

## The fix

Test code and test support, plus one internal overload in the product:

- `PublishConnection.connect(_:catalog:keys:readsAccount:)`
  (`Sources/PhotoCore/Remote/PublishRetry.swift`) is unchanged for the app: it
  calls a new internal overload with `requestTimeout:
  RemoteHTTPSession.requestTimeout`. The overload passes the timeout to
  `ImmichClient(connection:requestTimeout:)`, which already took one. Nothing
  else differs: the same key read with its row (`RemoteSavedKey`), the same
  address and pinned certificate, the same allowlisted requests, the same
  ephemeral session. No caller in `Sources/` uses the overload.
- `FakeImmichServer.Fault.holdCheck` (`Sources/PhotoFixtures/FakeImmichServer.swift`):
  `/server/version` is answered only when the test calls `releaseHeldChecks()`;
  `heldCheckCount` says how many are held. Built like `holdUploadAnswer`.
  `.slowCheck(Duration)` stays as it was, for the debug script's
  `import server fake slowcheck <ms>` (`DebugServerCommands.swift`).
- `stopDuringRetryCheck`: holds the check (`.holdCheck`), checks with
  `requestTimeout: PublishJobTests.heldCheckTimeout` (86,400 s), waits until
  the server holds the answer (`heldCheckCount > 0`, polled with
  `Task.yield()`, no clock), cancels, and releases the held answer only after
  the retry has returned (to a connection the client has closed). Waiting for
  the hold rather than for the request to be recorded also makes sure the
  answer can't be on its way when the Stop comes.

## What still reads a clock in this test, and why it only guards a hang

- **The client's idle timeout in the first Stop: 86,400 s.** URLSession's
  `timeoutIntervalForRequest` counts from the last byte; the held answer sends
  none, so a Stop later than a day would lose. CI's Test step is ended at 20
  minutes (`.github/workflows/build.yml`), so no run can reach it. Checked:
  the fixed test passes with 31 s and with 130 s inserted before the Stop
  (130 s is past both the app's 30 s and this suite's 120 s fixture timeout,
  so no shorter limit sits in between), and a scratch probe (URLSession with
  86,400 s against a server that accepts and never answers) was still
  waiting after 1,260 s (21 minutes), so it is not cut below CI's step limit.
  `.infinity` was not used: in the probe it did not time out within 75 s
  either, but what URLSession does with it is not documented, while a finite
  idle timer is.
- **What happens when the Stop never ends the request.** With the request's
  cancellation handler removed in `RemoteHTTPSession.perform` (mutation M2
  below), the test hangs (no result after 120 s; stopped by hand), and CI's
  20-minute step limit would end it as a failure. Before this fix that
  mutation would have let the test pass after about 30 s, since the timed-out
  check returned while the task was cancelled (`calledOff`); this is reasoned
  from the code, not run.
- **Later parts of the test, unchanged.** `untilCancelled()` sleeps at most
  3600 s, in the "racing" and "before any photo" Stops; the Stop is sent
  after an event (`AsyncStream`), and the sleep matters only if the Stop
  comes more than an hour after it (the "before any photo" case would then run
  its job and fail); CI's step limit ends the run first. The last retry and the earlier publish use the app's
  30 s timeout (and the fixture client 120 s) against a server that answers at
  once from its own Dispatch queue: URLSession reads on its own queue whatever
  the pool does (#259's inventory, "Safe"). `makeJob`'s `endingBound: 2 s`
  applies only to uploads awaited when a run ends, which this test never has.
  URLSession's resource timeout is its default, seven days.

## Checked

| Check | Result |
|---|---|
| Unfixed, 31 s inserted before `retry.cancel()` | **Fails** after 31.8 s at `PublishJobTests.swift:1184` (`.checkStopped`, "The request timed out.") |
| Fixed, unaided | Passes (0.19 s) |
| Fixed, 31 s inserted | Passes (31.8 s) |
| Fixed, 130 s inserted | Passes (130.6 s) |
| M1: `if Task.isCancelled { return .calledOff }` removed from `PublishRetry.perform` | **Fails** at the `.calledOff` check (`PublishJobTests.swift:1189`) in 0.17 s |
| M2: `task.cancel()` removed from `RemoteHTTPSession.perform`'s cancellation handler | Hangs (no result in 120 s); see above |

The delays and mutations were temporary edits, reverted before committing.

## Determinism

Structural argument: in the first Stop the test waits for an event (the server
holding the answer, set on the server's own queue), then cancels; the answer
can't reach the client before `releaseHeldChecks()`, which runs after the
retry returned, and the only timer on that request is a day long. So the
outcome does not depend on how long any step takes or on the pool's order,
unless a single step takes a day. The parts after it are unchanged.

Runs (no suspected flake rate; this bounds a flake rate of about 6% at 95% for
the plain runs, about 10% for the loaded):

| Runs | Conditions | Result |
|---|---|---|
| 50 | `swift test --skip-build --filter "PublishJobTests/stopDuringRetryCheck"`, idle machine | 50 passed, 0 failed |
| 30 | the whole `PublishJobTests` suite, `LIBDISPATCH_COOPERATIVE_POOL_STRICT=1` (a one-thread cooperative pool), beside 28 busy processes (`yes`) on 14 cores | 30 passed, 0 failed, 222 s in all; this test's longest 6.3 s |
| 1 | full `swift test` | passed (below) |

## Build and test

- Baseline (`4976172`): `swift build --build-tests` clean; the test passed
  (0.22 s).
- `swift test` (full, with the fix): **1,678 tests in 229 suites passed** after
  103.0 s.
- CI toolchain:
  `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3`
  exit 0, "Build complete! (70.31s)". The only warnings outside the vendored
  LibRaw are the two older ones (`SmartAlbumTests.swift:165`,
  `VirtualCopiesTests.swift:170`); none in the files this branch changes.

## README

Nothing to change: no requirement, build command or layout changed.

## User guide

Nothing to change: no app behaviour changed.

## Open questions

None.
