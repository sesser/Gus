# Time-limited tests independent of wall time on CI: QA

Owner: qa-tester. Date: 2026-11-28. Step 4 of `docs/WORKFLOW.md` (bug fix path).
Tested: `bug/ci-wall-time-tests` at `6ef51e2` against `develop` at `4c99958`
(the merge base), on an M4 Pro (14 cores, 24 GB), macOS 27.2.1 (26B131),
Swift 6.4.2 (SDK 27.2) and, for the CI toolchain build, Swift 6.2.4
(Xcode 26.3). Issues #259 and #274; the **Bug** section of `status.md`;
`code-review.md` (three passes, C1 to C5 fixed).

## Verdict

Passes. No test failed in any run of the branch, loaded or not, each changed
test fails when the behaviour it guards is broken, and `develop` fails under
the same conditions where the branch passes. One test still depends on a 30 s
window (Q1, recorded by the engineer, not blocking in my view), and the first
run on a real CI runner is still to come (P1).

## Acceptance criteria

A bug fix has no PRD. The rows come from the Bug section, #259's three fixes,
#274 and what "Done" was defined as. M numbers are mutations and S numbers are
slow-machine stand-ins, both under **Scripts**.

| AC | How | Evidence | Result |
|---|---|---|---|
| A1. No test fails because the machine is slow (Bug, Expected) | Test | Full suite: 5 runs of the branch, 0 failures, including 3 on a one-thread pool beside 28 busy processes and 1 throttled to background priority (603 s). The changed tests: 260 repeat runs, 0 failures. One residual: Q1 | Pass (see Q1) |
| A2. #259 (1): the work lane tests are independent of wall time | Test | `WorkLaneTests`, all five. M1b, M2, M3, M4, M5b fail them; M5 hangs (Q2). S1 to S4 fail `develop`'s tests and pass the branch's | Pass |
| A3. #259 (2): the suites that block run off the cooperative pool | Test | `BlockingWorkTests.widthIsBounded` (M13), `TraitTests.runsOffThePool` and `eachCase` (M14). 44 suites carry the trait, `MaskDetectionTests`, `ColorAlignmentTests`, `DeferredRenderTests`, `LiveRegionRendererTests` and `SpotRenderingTests` among them; in 40 of the files the declaration is the only change. Under the same load the full suite took 152 to 164 s on the branch and 562 s on `develop` | Pass |
| A4. #259 (3): `LiveRegionRendererTests.compare` is cheaper and gives the same results | Test | M12 fails seven comparisons. Scratch check of the old loop against the new function: 4,000 random cases (2,989 with values over the tolerance, 1,011 without), 0 differences in worst, mean, count or first values over. The whole suite ran in 0.7 s under M12 | Pass |
| A5. The importer's cancellation test waits for events | Test | `ImporterTests.cancellationStopsAtAChunkBoundaryAndKeepsWholeChunks`: M8 fails it; S5 fails `develop`'s and passes the branch's | Pass |
| A6. The history list check asserts no time (edit-history AC15) | Test | `EditHistoryTests.longHistoryReads`: M9, M20, M20b each fail it. Blocked pool: `develop` fails 2 of 2, branch passes 2 of 2. Owner's ruling under **Follow-up** | Pass |
| A7. The unreachable check waits for the listener's end | Test | `RemoteCheckTests`: M10 fails the unreachable case; `stopListeningAfterStop` fails under M21 (at its 60 s bound). I did not make `develop`'s 100 ms sleep fail | Pass |
| A8. The session tests' bound only ends a hang | Test | `RemoteSessionTests.endBeforeWait`: M11 fails it (and the C24 test) at the bound; S6 fails `develop`'s 10 s bound and passes the branch's 60 s | Pass |
| A9. The log read does not depend on when the line arrives | Test | `GPUDemosaicDecodeTests.fallbackOnFailure`: M22 fails both cases after the bound. I did not make `develop`'s single read fail | Pass |
| A10. #274: the memory cache checks do not depend on the cache keeping an entry | Test | `serviceGeneratesOnceThenServesFromCache` and `serviceCachesByHeadroom`: M6, M6b (never stored), M15, M15b (stored, then thrown away) fail them. S7 (the cache lets the entry go) fails `develop`'s and passes the branch's, with a `dropped` line | Pass |
| A11. The drop count behind #274 is right, and freeing the cache is safe | Test | `memoryCacheCountsWhatItLetsGo` (M7, M16, M17), `memoryCacheSkipsOnlyItsOwnRemovals` (M16, M17, M18), `freeingACacheThatHoldsEntriesIsSafe` (M19: the process dies on signal 6) | Pass |
| A12. Repeated and loaded runs meet `WORKFLOW.md`'s "Determinism claims" | Test | **Determinism** below: counts, the bound they prove, and the structural arguments in `status.md`, which I checked against the tests | Pass |
| A13. The full `swift test` passes | Test | 1,678 tests in 229 suites passed in 105.9 s, no `dropped` line | Pass |
| A14. The CI toolchain build passes | Test | `WORKFLOW.md`'s command (**Commands**), exit 0 (incremental, nothing to rebuild), and again from an empty scratch path on a copy of `6ef51e2`: "Build complete! (110.33s)", exit 0. The only warnings in the app's and tests' own targets I found are the two older ones (`SmartAlbumTests.swift:165`, `VirtualCopiesTests.swift:170`) | Pass |
| A15. The bug shows on `develop` and is gone on the branch | Test | **Before and after** below | Pass |

Also checked: all 21 commits on the branch are signed; no golden or reference
image changed; the four source changes are the ones `status.md` lists. No UI
changed, so nothing was launched or scripted.

## Before and after

All on this Mac, `develop` in a scratch copy of `4c99958`.

**The full suite under one load** (one-thread cooperative pool, 28 `yes`
processes on 14 cores):

| Tree | Runs | Result |
|---|---|---|
| `develop` | 1 | **Failed** after 561.8 s, 1,672 tests, 1 issue: `higherPriorityAndNewerRequestsRunFirst` at `PreviewTests.swift:352`, the order of the lane's jobs |
| Branch | 3 | Passed: 1,678 tests in 163.6 s, 152.8 s and 152.1 s |

This is a natural failure of one of the old timing tests; `status.md` records
that the engineer could not force one of these.

**A blocked pool** (one thread, and a scratch test that holds it 1 s at a time
for 150 s): `develop`'s `longHistoryReads` failed 2 of 2
(`listed < .milliseconds(250)`, measured 1.002 s and 1.001 s); the branch's
passed 2 of 2 (measured 0.3 ms).

**Slow-machine stand-ins** (the same delay put into both trees' tests or, for
S7, source):

| # | Stand-in | `develop` | Branch |
|---|---|---|---|
| S1 | The five same-key requests arrive 300 ms apart | fails (`runs == 1`) | passes |
| S2 | The newest urgent request arrives 500 ms late | fails (order) | passes |
| S3 | The second waiter arrives 500 ms late | fails (`second.value == 7`) | passes |
| S4 | The urgent request arrives 3 s late | fails (2 issues) | passes |
| S5 | The Stop comes 3 s late | fails (3 issues) | passes |
| S6 | An awaited call takes 12 s longer | fails (10 s bound) | passes |
| S7 | The memory cache lets the entry go (cost limit 1) | #274's test and both gain-map cases fail | pass, each printing `dropped, 1 drops` |

A first S2 that delayed the oldest request passed on both trees: it arrived
last, which is where the expected order puts it. It says nothing either way
and is replaced by the S2 above.

## Determinism

"The set" is the 35 tests in 10 suites that cover everything this branch
changed except `LiveRegionRendererTests` (a pure comparison, covered by A4 and
the full runs).

| What | Condition | Runs | Failures |
|---|---|---|---|
| The set | One-thread pool, other builds running for part of it | 100 | 0 |
| The set | Default pool, builds and mutation runs beside it | 100 | 0 |
| The set | One-thread pool, 28 `yes` processes (load average rose to 178) | 60 | 0 |
| Full suite | Default pool | 1 | 0 |
| Full suite | One-thread pool, 28 `yes` processes (load average up to 290) | 3 | 0 |
| Full suite | `taskpolicy -c background` | 1 | 0 |

260 clean runs of the set bound a per-run flake rate at about 1.2% (95%). Five
clean full runs bound very little on their own (about 60%); for the rest of the
suite the argument is the structural one in `status.md`'s inventory. No run
printed a `dropped` line outside S7, so NSCache's eviction under real memory
pressure is still unobserved, as `status.md` says.

What still reads a clock, and passed in every run: Q1's 30 s window; the 60 s
bounds in `RemoteSessionTests.returns`, `fallbackLogged` and three
`PublishJobTests`; and the 5 s URLSession idle timers against the fake server.
A machine slow enough to exceed one of these for a single step would still fail
the test.

## Findings

For the engineer. Numbered for this file; "code review Q1" is a different item,
under **Follow-up**.

**Q1. `PublishJobTests.stopDuringRetryCheck` still depends on wall time
(follow-up, not blocking).** Follow-up filed as issue #308.
Steps: in a copy of the tree, add
`try await Task.sleep(for: .seconds(31))` before `retry.cancel()`, then
`swift test --filter stopDuringRetryCheck`.
Expected by the Bug section: a test fails only when the behaviour is broken.
Actual: it fails (`PublishJobTests.swift:1183`, the `.calledOff` check),
because the test's cancel must land within 30 s of the fake server seeing the
request (`.slowCheck(30 s)` against the app's 30 s client timeout).
It did not fail unaided: the whole test took up to 60 s in my loaded runs and
passed. `status.md` lists it ("Not done") with a probe showing a worst wait of
6.4 s for a thread on a one-thread pool after the fix, 211 s before. The fix
needs a client timeout parameter on `PublishConnection.connect`.
Proposed issue, for the main session to file: title "stopDuringRetryCheck
still fails if one step takes 30 s", label `bug`, proposed Complexity `Hard`
(network code), slug `retry-check-test-timeout`.

**Q2. Nit, no change asked: one broken behaviour hangs instead of failing.**
With the lane never cancelling a running job that has no waiters (M5),
`cancellingTheLastWaiterCancelsTheJob` ran for 180 s and I killed it. By
reading, `develop`'s test waits on the same gate, so this branch did not
introduce it. CI would end it at the Test step's 20 minute limit. The cleaner
sibling mutation M5b fails at once.

## Scripts

No debug script was run: nothing visual changed and the app was not launched.
The owner's library had no file newer than the start of this pass
(10:18:49). A copy of Gus from `/Applications`, running since 06:39, is the
owner's own and was left alone.

Mutations, stand-ins and scratch tests ran only in copies of the tree made with
`git archive` in the session's scratch folder; the checkout's `Sources/`,
`Tests/`, `Scripts/` and `Package.swift` were never edited. After the mutation
run the copy's tracked source and test files matched `HEAD` byte for byte.

### Commands

```sh
swift test
```

```sh
DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3
```

The filter for "the set":

```sh
swift test --skip-build --filter 'WorkLaneTests|cancellationStopsAtAChunkBoundary|longHistoryReads|RemoteCheckTests|RemoteSessionTests|serviceGeneratesOnceThenServesFromCache|memoryCache|freeingACache|serviceCachesByHeadroom|fallbackOnFailure|BlockingWorkTests'
```

A one-thread pool is the same command with `LIBDISPATCH_COOPERATIVE_POOL_STRICT=1`
in the environment. The load was 28 `yes > /dev/null` processes, stopped after
each set of runs (none left). The throttled run:

```sh
/usr/sbin/taskpolicy -c background swift test --skip-build
```

The blocked-pool run added one scratch suite to both copies, whose test loops
`usleep(1_000_000)` then `await Task.yield()` for 150 s, and ran it with
`LIBDISPATCH_COOPERATIVE_POOL_STRICT=1 swift test --filter 'longHistoryReads|scratchHog'`.

### Mutations

One at a time, built, the named tests run, the file restored.

| # | Mutation | Result |
|---|---|---|
| M1b | `WorkLane.run` makes each request's key unique (no coalescing) | `requestsForTheSameKeyShareOneJob` fails (waiter count, `runs == 1`). A first form that only skipped the join lost a continuation and hung |
| M2 | Oldest first within a priority | `higherPriorityAndNewerRequestsRunFirst` fails |
| M3 | One waiter's cancel cancels the shared job | `aJobKeepsRunningWhileOtherWaitersRemain` fails |
| M4 | Reserved slot ignored | `reservedSlotsStartOnlyUrgentJobs` fails |
| M5 | A running job with no waiters is not cancelled | `cancellingTheLastWaiterCancelsTheJob` hangs (Q2) |
| M5b | A pending job with no waiters is not dropped | the same test fails |
| M6, M15 | Loaded thumbnail not kept; kept then `removeAll()` | `serviceGeneratesOnceThenServesFromCache` fails |
| M6b, M15b | The same for the gain-map HDR version | both cases of `serviceCachesByHeadroom` fail |
| M7 | The drop counter is not the cache's delegate | `memoryCacheCountsWhatItLetsGo` fails |
| M16 | The counter counts the cache's own removals | both memory cache count tests fail |
| M17 | An insert's mark skips every eviction in the call | both fail |
| M18 | The mark applies on every thread | `memoryCacheSkipsOnlyItsOwnRemovals` fails |
| M19 | `drops` declared before `cache`, and `cache.delegate = nil` removed | the test process dies on signal 6 |
| M8 | A cancelled hash becomes a failed file | the importer test fails (`hashed == 14`) |
| M9 | The history list decompresses every snapshot | `longHistoryReads` fails |
| M20 | The list's statement also selects `stack` | fails (columns) |
| M20b | No `versionId` index (scratch only) | fails (plan) |
| M10 | An unreachable local server reported as not local | `RemoteCheckTests` fails |
| M21 | `stopListening` swaps in a handler again | `stopListeningAfterStop` fails at 63 s |
| M11 | A result that came before the wait is dropped | `RemoteSessionTests` fails at 64 s |
| M12 | The live region rendered 0.05 EV brighter | seven comparisons fail |
| M13 | The blocking executor has no width | `widthIsBounded` fails |
| M14 | The trait runs the test where it is | both trait tests fail |
| M22 | The fallback log line reworded | `fallbackOnFailure` fails after 122 s |

## For a person

Nothing needs running or looking at before sign-off. No designer check exists
(no UI changed, so no `review.md` and no M numbers).

**P1. The pull request's CI, the first run on a real 3-core runner** (after
sign-off, step 7). Covers no designer check.

Steps:

```sh
gh pr checks bug/ci-wall-time-tests
```

```sh
gh run list --branch bug/ci-wall-time-tests --limit 5
```

Then, with the "Build and test" run's id in place of `RUN_ID`:

```sh
gh run view RUN_ID --log | grep -E 'Test run with|recorded an issue|: dropped, |signal'
```

Look for: the checks green on the first attempt; 1,678 tests passed; no
`recorded an issue`. A `: dropped, ` line in a passing run is fine and worth
noting (the first real eviction under pressure). A test that fails on a time
bound, or a Test step that reaches its 20 minute limit, goes back to the
engineer as a finding on this bug, even if a rerun passes. Also watch for the
runner running short of memory: renders can now run on the pool's threads and
the blocking executor's at the same time (code review, "Checked and fine").

## Follow-up

- **Code review Q1 (edit-history AC15 without its 250 ms limit): closed.** The
  owner ruled on 2026-11-28, relayed by the main session: "Yes, drop the
  limit". AC15 rests on the structural check alone. The product manager records
  the ruling in `docs/features/edit-history/prd.md`.
- **Owner's sign-off: given on 2026-11-28.** Relayed by the main session: asked
  whether they sign off #259 at `d25ab5f`, the owner answered "Sign off".
- Commit signed off: `d25ab5f`. QA tested `6ef51e2`;
  `git diff --stat 6ef51e2 d25ab5f` shows three files changed, all under
  `docs/` (`ci-wall-time-tests/code-review.md`, `ci-wall-time-tests/qa.md` and
  `edit-history/prd.md`), so the source, tests, scripts and `Package.swift`
  signed off are the ones tested.
- Checks: the owner named none as left open and reported running none by hand
  (QA had nothing for a person to check before sign-off).
- **P1: open.** The pull request's first CI run cannot happen before sign-off.
  It stays open until that run, and is to be named in the pull request.
