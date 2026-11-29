# `stopDuringRetryCheck` independent of wall time: QA

Owner: qa-tester. Date: 2026-11-28. Step 4 of `docs/WORKFLOW.md` (bug fix, issue #308).
Tested: `bug/retry-check-test-timeout` at 5257301 (the fix is 477d48f), against `develop` at 4976172
(`origin/develop`, the merge base; the local `develop` ref is behind it), on an Apple M4 Pro
(14 cores), macOS 27.2.1 (26B131), Swift 6.4.2 with the macOS 27.2 SDK, and Xcode 26.3 for the CI
toolchain build.

## Verdict

Passes. The bug reproduces on `develop` and is gone on the branch, the test still fails when a Stop during
the check is not called off, and the app's connect still gives up at 30 s. The owner signed off 38de974 on
2026-11-28, accepting the one low finding (Q1, no test pins that 30 s) and code review's nit C1 as they are.
Nothing needs a person and no check is left open.

## Acceptance criteria

From the **Bug** section of `status.md` and the issue. "Scratch copy" is a `git archive` of the named commit
outside the checkout; every temporary edit was made there.

| AC | How | Evidence | Result |
|----|-----|----------|--------|
| B1 The bug: a Stop later than 30 s fails the test on `develop` | Test | `PublishJobTests.stopDuringRetryCheck`, scratch copy of 4976172: unaided passes (0.19 s); with `Task.sleep(31 s)` before `retry.cancel()` fails after 33.2 s at `PublishJobTests.swift:1184`, `.checkStopped`, "The request timed out.", ended 30 s after it started | Pass (bug shown) |
| B2 Fixed: the test passes with a delay longer than the old 30 s window before the cancel | Test | Same test, scratch copy of the branch: 31 s before `retry.cancel()` passes (32.7 s). 135 s before it, plus 31 s before `releaseHeldChecks()`, `racing.cancel()`, `beforePhotos.cancel()` and the last retry, passes (265.6 s) | Pass |
| B3 The test still fails when the called-off behaviour is broken | Test | M1 (the `Task.isCancelled` line removed from `PublishRetry.perform`): fails at `:1189`, "not called off: .checkStopped", in 0.18 s, and with 31 s inserted at `:1190` in 32.1 s. M2 (`task.cancel()` removed from `RemoteHTTPSession.perform`): the Stop is sent and the retry has not returned at 150 s (a hang, not a named failure: C1) | Pass |
| B4 Both halves of the fix are needed | Test | Held answer with the app's 30 s timeout, 31 s inserted: fails at `:1189`, "The request timed out." Day-long timeout with the old `.slowCheck(30 s)`, 31 s inserted: fails with 5 issues (`.ran`, writes and uploads changed) | Pass |
| B5 Repeated and loaded runs, recorded per "Determinism claims" | Test | See **Determinism**: 100 plain, 50 loaded, 6 full-suite runs, no failure; structural argument checked | Pass |
| B6 Full `swift test`, and the Xcode 26.3 `--build-tests` | Test | `swift test`: 1,678 tests in 229 suites passed, 6 of 6 runs (101.3 to 110.9 s). The required command (`.build-xcode26.3`) exit 0, already up to date there; a from-clean build of the branch's scratch copy with the same toolchain, "Build complete! (70.28s)", warnings outside CLibRaw only the two older ones (`SmartAlbumTests.swift:165`, `VirtualCopiesTests.swift:170`) | Pass |
| B7 The app's request timeout and behaviour are unchanged, including Stop during Retry Failed's check | Script | **Script 1** in the bundled app: Stop during a held check calls the retry off and leaves the results as they were; without a Stop the check ends as unreachable between 25 and 33 s with the server holding 90 s. Also a probe test on the public `PublishConnection.connect`: "The request timed out." after 30.50 s on both `develop` and the branch. Diff: the public connect forwards `RemoteHTTPSession.requestTimeout` (30 s); its three callers (`PublishModel.swift:364, 718, 1053`) use it; nothing in `Sources/` calls the new internal overload | Pass |

## Findings

**Q1 (low, non-blocking; missing test; accepted as it is by the owner, 2026-11-28).** Nothing fails if the
app's connect stops using the 30 s timeout.

- Steps: in `Sources/PhotoCore/Remote/PublishRetry.swift`, make the public
  `connect(_:catalog:keys:readsAccount:)` pass `requestTimeout: 86_400` in place of
  `RemoteHTTPSession.requestTimeout`, then run `swift test`.
- Expected: a test fails.
- Actual: all 1,678 tests pass. The probe (**Probe** below) does fail: no answer after 96 s.
- Note: the branch's behaviour is correct (B7). No test referred to `RemoteHTTPSession.requestTimeout`
  before this branch either; the branch adds the one argument where the app's value could now be changed.
  A test that waits out the real 30 s would put 30 s into the suite, so accepting the gap is reasonable.

**Code review C1 (nit; accepted as it is by the owner, 2026-11-28), confirmed.** With M2 the old test on
`develop` passes after 30.7 s, blind to the lost cancellation (`status.md` reasoned this; here it was run).
The new test hangs instead: run through the test helper, the log ends at "Test ... started" and the added marker "QA stop sent,
awaiting the retry". For the decision: locally, with `swift test` writing to a file and killed, the log held
no lines at all, so a CI log may not show even the "started" line. Not checked on CI.

## Security review

The main session ran a security review of the branch diff and reports no High or Medium findings. It was
static only and wrote no file. Recorded here as relayed; QA did not run it.

## Determinism

Structural argument, checked against the code: the test cancels only once the server holds the
`/server/version` answer (`heldCheckCount > 0`, set after the request arrived), the answer is released only
after the retry has returned, and the one timer on that request is the 86,400 s idle timeout (the resource
timeout is the default 7 days). The later parts read a clock only to guard a hang (`untilCancelled`, 3600 s)
or against a server that answers at once. The wait for the hold has no bound, as the old wait had none.

| Runs | Conditions | Result | This test |
|------|------------|--------|-----------|
| 100 | `swift test --skip-build --filter "PublishJobTests/stopDuringRetryCheck"` | 100 passed | 0.17 to 0.26 s |
| 50 | the 37 tests of `PublishJobTests`, `LIBDISPATCH_COOPERATIVE_POOL_STRICT=1`, beside 28 `yes` processes (load average 201 at the end) | 50 passed | 5.3 to 6.2 s |
| 6 | full `swift test` | 6 passed | 3.9 to 4.3 s |

No flake rate was suspected. By themselves the runs bound one at about 3% (plain) and 6% (loaded) at 95%;
the claim rests on the structural argument.

## Scripts

All temporary edits were in scratch copies; the checkout's `Sources/`, `Tests/`, `Scripts/` and
`Package.swift` were never changed. No golden was touched.

### Script 1: Retry Failed's check in the app (B7)

Bundle from `Scripts/build-app.sh` at 5257301, copied, identifier `<original>.debugtest`, re-signed ad hoc;
run from a shell (not activated) with `--library-root` on a scratch library of 3 JPEGs
(`photobench generate --jpeg 3`, then `photobench import`). The server is the fake one on 127.0.0.1.
The empty `search` clears a filter an earlier run had left in the test copy's preferences.

```
wait 3; sidebar all; search; wait 1; selectall; print selection; import server fake start 2; import server fake fault permissions all; publish sheet; publish serversheet add; publish serversheet field name Home; publish serversheet field address fake; publish serversheet field key fake; publish serversheet confirm on; publish serversheet submit; wait 2; publish album none; publish stacking off; import server fake fault answer POST /assets 400 1; publish start; publish wait; publish results; publish results close; import server fake fault clear; import server fake fault permissions all; import server fake fault slowcheck 90000; import server fake requests; publish results retry; publish job; publish stop; wait 1; publish job; publish activity; publish results; publish results close; publish results retry; wait 25; publish job; wait 8; publish job; publish activity; publish results; publish results close; import server fake fault slowcheck 0; publish results retry; publish wait; publish results; publish results close; quit
```

Showed (exit 0):

- First run: 2 published, `IMG_00002.JPG` failed (the faked 400).
- Retry with the check held: job "Checking “Home”…", Stop enabled. After `publish stop`: no job, no new
  Activity message, results as before (same run time, Retry enabled).
- Retry again without Stop: at 25 s still "Checking “Home”…"; at 33 s ended, "Publishing stopped: Can't
  reach “127.0.0.1”.", the failed photo still listed.
- Retry with the fault removed: "Published 3 photos.", no Retry left.

### Probe (B7, Q1)

A temporary test in both scratch copies (not in the checkout): `PublishJobTests.fixture`, the fake server with
`.slowCheck(.seconds(90))`, then the public `PublishConnection.connect(f.service, catalog:keys:readsAccount:
false)`, timed, expecting 29 s to 60 s. `develop`: failed after 30.50 s, "The request timed out.". Branch: the
same, 30.50 s. Branch with Q1's mutation: not failed after 96.0 s, and the probe fails.

### Safety

No app instance and no test or load process was left running. The owner's library folder had no file newer
than the start of QA. The app was never activated or opened with `open`.

## For a person

None. The change is test code, the fake server and an internal overload; nothing needs eyes. There is no
design review for this fix, so no M-numbers.

## Follow-up

**Owner's sign-off (step 5), relayed by the main session.**

- Date: 2026-11-28.
- Commit signed off: 38de974 (`docs: QA of #308`). It differs from the tested 5257301 only by this file.
- Asked "Do you sign off 38de974 with C1 and Q1 accepted as they are, or should they be fixed first?", the
  owner replied "Sign off and create a pr".
- Q1: accepted as it is. Not fixed.
- Code review C1: accepted as it is. Not fixed.
- Checks left open: none ("For a person" was empty).

No fixes followed QA, so there were no reruns. QA ran nothing to record this sign-off.
