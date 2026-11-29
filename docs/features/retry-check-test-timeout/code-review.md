# `stopDuringRetryCheck` independent of wall time: code review

Owner: code-reviewer. Date: 2026-11-28. Step 4 of `docs/WORKFLOW.md` (bug fix, issue #308).
Reviewed: `bug/retry-check-test-timeout`, 4976172 (merge base with `origin/develop`, 4976172)..8df3334
(477d48f the fix, 8df3334 `status.md`). Build and tests: `swift build --build-tests` clean; full
`swift test` 1,678 tests in 229 suites passed (103.0 s); CI toolchain
(`DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3`)
"Build complete!", no warning in the three changed Swift files.

## Verdict

Ready for QA. The test no longer races the client's 30 s timer, it still fails when a Stop during the
check is not called off, and the app's own connect, timeout, requests and key handling are unchanged.
One nit: a regression in the request's cancellation now shows as a hang, not a named failure.

## Findings

| # | Severity | Where | Finding | Failure | Rule |
|---|---|---|---|---|---|
| C1 | Nit (closed: accepted by the owner, 2026-11-28; see Follow-up) | `Tests/PhotoCoreTests/PublishJobTests.swift:1185`, `:1187` | A broken cancellation path now hangs the test rather than failing it. `status.md` already records this (M2). Two ways in: `RemoteHTTPSession.perform`'s `onCancel { task.cancel() }` is lost, so the held request waits out the 86,400 s idle timer. Or the check fails before its request reaches the server (key read, catalog), so `while f.server.heldCheckCount == 0` spins for ever. The second is as before the fix: the old loop waited on `requests` the same way. | Remove `task.cancel()` from `perform`: `swift test` never ends. On CI the Test step stops at its 20-minute limit (`build.yml:69`). The log says the step timed out and names the test only as a "started" line with no result among parallel tests. Optional: a `.timeLimit(.minutes(…))` trait on this test would name it. That brings back a clock, but only on the scale of a hang. The owner should decide: the issue asked for "no time at all", and this is a trade-off, not a defect. | Tests (diagnosability) |

No Blocker or Should fix.

## Questions

None for the designer or product manager.

## Checked and fine

- **The bug reproduces, and the fix holds against it.** I ran both myself. Develop's test file (the old `.slowCheck(.seconds(30))`), with `Task.sleep(for: .seconds(35))` before `retry.cancel()`, failed after 36.5 s at `PublishJobTests.swift:1184` with `.checkStopped(… .checkFailed(.unreachable(reason: "The request timed out." …)))`, as the Bug section says. The branch's test with the same 35 s delay passed after 37.6 s. Both were temporary test-file edits, restored with `git checkout`.
- **The test still guards the called-off behavior.** The branch's test does not depend on any timer. Mutation M1 removes `if Task.isCancelled { return .calledOff }` from `PublishRetry.perform` (`PublishRetry.swift:104`). The cancelled request then maps to `.cancelled`, which becomes `.unreachable(reason: "")` (`ImmichClient.swift:130`). The check returns `.failed`, and `perform` returns `.checkStopped`. The `if case .calledOff … Issue.record` at `:1189` records it. `ended(stopAsked: true)` alone would not catch it (nil for `.checkStopped`), but the second assertion does. This is reasoned from the code; I did not edit `Sources/` to run M1. The engineer's run of M1 (fails in 0.17 s at `:1189`) agrees.
- **M2 is now caught (as a hang).** Before the fix, a lost `task.cancel()` let the `.slowCheck` answer, or the 30 s timer, end the check about 30 s later. `Task.isCancelled` then gave `.calledOff`, so the old test passed blind to M2. Now the held answer and the 1-day timer keep the request open, so the test never ends (C1).
- **Determinism.** The evidence is the engineer's structural argument, which I checked premise by premise:
  - `heldCheckCount > 0` only after the server recorded the request and stored the reply closure, on its own Dispatch queue (`FakeImmichServer.swift:576–583`). So `task.resume()` has run inside `withTaskCancellationHandler`, and the cancel reaches `task.cancel()`.
  - The reply cannot reach the client before `releaseHeldChecks()`, which runs after `await retry.value`.
  - The only timer on the request is `timeoutIntervalForRequest = 86_400` (`RemoteHTTPSession.swift:87`; the resource timeout is the default 7 days). Nothing else in `perform` sleeps.
  - `.holdCheck` is added before the retry task starts, and `clearFaults()` precedes any later `/server/version` request.

  Runs on my side: 30 of 30 passes (`--filter "PublishJobTests/stopDuringRetryCheck"`, idle M4 Pro). That alone bounds a flake rate of about 10% at 95%. The structural argument is what carries the claim. The engineer's 50 plain runs and 30 loaded runs (one-thread pool, 28 busy processes) are consistent with it.
- **The app is unchanged.** The public `PublishConnection.connect(_:catalog:keys:readsAccount:)` forwards `RemoteHTTPSession.requestTimeout` (30 s), so its three `PhotoApp` callers (`PublishModel.swift:364, 718, 1053`) behave as before. The new overload is internal, so only `@testable import PhotoCore` reaches it, and nothing in `Sources/` calls it. It passes the timeout to `ImmichClient(connection:requestTimeout:)`, a public init that already took one, so no new public surface. The key is still read with its row through `RemoteSavedKey` (`RemoteKeyGate`). The address and pinned certificate come from the saved row, and the transport policy check stays in `RemoteHTTPSession.init`. No allowlist entry, request or header changed. CLAUDE.md's Network rules hold.
- **The fake server.** `Fault.holdCheck` is built like `holdUploadAnswer`. The request is recorded before it is held. The held closure captures the connection, holds `self` weakly, and sends to a connection the client has closed, after which `send`'s completion cancels it. `onAnswered` is nil in this test. `clearFaults()` leaves held replies alone, as its doc comment says, and the test releases them itself. `.slowCheck` stays for the debug script's `import server fake slowcheck` (`DebugServerCommands.swift:215`). No exhaustive switch over `Fault` broke. The fixture is linked into the app (ruling C10), but only code reaches `holdCheck`; no debug-script command uses it.
- **The rest of the test is unchanged.** The racing Stop, the Stop before photos, the no-writes and one-upload checks, the next retry's completion and `expectOnlyAllowedRequests` are as before. Removing `requestsBefore` leaves no dangling use.
- **Facts in `status.md`.** The CI Test step's 20-minute limit (`build.yml:69`) and the line numbers `:1184` (unfixed) and `:1189` (M1) match what I saw. "Before this fix that mutation would have let the test pass after about 30 s, since the timed-out check returned" is right in its conclusion. Strictly, either the late answer or the timer ends that check, but both give `.calledOff`.
- **Project rules.** The diff does not touch originals, migrations, the edit stack, rendering, goldens, sidecars, undo, UI, strings or branding. No dependency was added. Swift 6: the new state is behind the server's existing lock, and the closures are `@Sendable`.

## Follow-up

2026-11-28, owner ruling. Asked "Do you sign off 38de974 with C1 and Q1 accepted as they are, or
should they be fixed first?", the owner answered "Sign off and create a pr".

| # | State | Commit |
|---|---|---|
| C1 | Not fixed: accepted by the owner as it is (2026-11-28). A lost `task.cancel()` in `RemoteHTTPSession.perform`, or a check that never reaches the server, hangs `stopDuringRetryCheck` until CI's 20-minute step limit rather than failing it by name. No `.timeLimit` trait is added, in keeping with the issue's "no time at all". | None (no code change) |

No second pass over code was needed. `git log 477d48f..38de974` shows only docs commits after the
fix (8df3334 `status.md`, 5257301 this file, 38de974 `qa.md`). No commit touching `Sources/`, `Tests/`,
`Scripts/` or `Package.swift` landed after the reviewed range, so the review of 477d48f stands for the
signed-off commit 38de974. Nothing in this review is open.
