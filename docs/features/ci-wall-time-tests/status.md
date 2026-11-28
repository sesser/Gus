Issue: #259 · Complexity: Hard

# Time-limited tests independent of wall time on CI: status

Owner: swift-macos-engineer. Bug fix (no PRD or design, `docs/WORKFLOW.md`
"Bug fixes"). Branch `bug/ci-wall-time-tests`, from `develop` at `4c99958`
(which has PR #307). Also fixes #274 (see **#274** below).

**Status: Done** (2026-11-28, again after the code review's findings: **Code
review, first pass** and **Code review, second pass** below). Next:
code-reviewer's third pass on the C5 change (on opus, as the earlier passes),
then qa-tester. No UI changed, so no design review.

States: Not started · In progress · Done · Blocked · Deferred.

## Bug

**Report.** PR #307's required job "Build and test (macos-26)" failed on
2026-11-27 with two wall-clock limits in "Publishing runs" (fixed on that
branch, `docs/features/publishing-engine/status.md`, "CI fix (PR #307)").
Before it, `WorkLaneTests.cancellingTheLastWaiterCancelsTheJob` (a 10 s
sleep) failed on PR #256 (`docs/features/core-image-split-render/status.md`,
"CI"; fixed in `a269f4c`). In those logs trivial tests took 200 to 390 s from
start to end.

**Steps to reproduce** (before the fix; macOS 27.2, M4 Pro, 14 cores).
1. `swift test` with the event stream
   (`--event-stream-output-path FILE --event-stream-version 0`) and `sample`
   of the test process every 2 s (scratch tools, not committed: a sampler and
   a parser that charges each 10 ms sample of a cooperative-pool thread to the
   outermost test frame on it).
2. The same with the pool narrowed. E1: a scratch test (never committed)
   blocks eleven of the fourteen pool threads for 450 s, as on a three-core CI
   runner. E3: `LIBDISPATCH_COOPERATIVE_POOL_STRICT=1`, a one-thread pool from
   the start. In both a probe measures every 100 ms how long a `Task.yield()`
   takes to come back (the time a continuation waits for a pool thread). See
   **Starvation, before and after**.

**Expected.** A test fails only when the behaviour it guards is broken. How
long the machine takes to run it decides nothing.

**Actual.** (1) Even on 14 cores the median test function took 71 s from
start to end (1,504 of 1,629 over 60 s), against 3 s after the fix. (2) With
three pool threads, see the table under **Starvation, before and after**.
(3) In the first full run here, `PreviewTests.serviceGeneratesOnceThenServesFromCache`
(#274) and `GainMapHDRTests.serviceCachesByHeadroom` (both cases) failed
together, 55 s in: the memory cache had dropped the entry just stored.

**Root cause.** Two things together, and a third for #274.
- *The pool is held.* Swift Testing starts every test at once and runs them
  on Swift concurrency's cooperative pool, one thread per core (three on the
  CI runners). A test whose body renders, runs Vision, compares millions of
  values or scans sources synchronously holds a pool thread for its whole
  time; every other test's continuations (each `await` that resumes, each
  timer that fires) wait for a free thread. Sampling showed 44 suites doing
  this, holding pool threads for about 478 s of a 120 s run here (the issue
  named five; most were others: **Which suites**).
- *Tests that read the clock.* A test that sleeps "long enough" for
  something to happen, polls until a deadline, or compares an elapsed time
  with a limit fails once those waits outlast its numbers. The inventory below
  lists every one.
- *#274* is the same theme by another route: NSCache evicts under memory
  pressure, which a loaded machine has and which no setting turns off.

**The tests that fail without the fix.** Here: #274's test and both cases of
`GainMapHDRTests.serviceCachesByHeadroom`, in the first baseline full run, and
`EditHistoryTests.longHistoryReads` in 2 of 2 starved runs (E4). The other old
timing tests did not fail in my starvation runs (E1, E2, E3 before all passed,
though E3 reproduced CI's 200 s starts and ends): what made them
fail on CI was a timer or another thread racing steps that waited, which these
runs did not force (see **Starvation, before and after**). Their failures are
in the CI logs cited above (#256: `cancellingTheLastWaiterCancelsTheJob`;
#307: the two publishing tests, fixed there). Each changed test still fails
when the behaviour it guards is broken: **Checked against broken behaviour**.

## The fix (tests and test support; four small source additions)

1. **A suite trait, on a bounded executor** (`Tests/PhotoCoreTests/Support/BlockingWork.swift`).
   `.offCooperativePool` is a `TestScoping` trait that runs each test case of
   a suite through `offCooperativePool` (`withTaskExecutorPreference`), so a
   suite moves off the pool with one word and no body changes. Code isolated
   to an actor (the main actor too) still runs there. `BlockingWorkExecutor`
   now runs at most one job per active core at once (an `OperationQueue` with
   that width over the same Dispatch queue): the suites moved there render no
   more at a time than on the pool, so memory stays as before; a job holds its
   place only while it runs. `BlockingWorkTests` checks the width and the
   trait (for a plain test and for each case of a parameterized one).
2. **The suites that hold the pool take the trait** (no body or assertion
   changed): see **Which suites**.
3. **The tests that read the clock** wait for events instead: see
   **Inventory**.
4. **`LiveRegionRendererTests.compare`** works a row at a time with
   Accelerate (`vDSP`: widen to float, subtract, absolute value, largest, sum,
   look up each value's tolerance, count those over) instead of an array
   subscript and a closure call per value in the unoptimized test target; it
   asks `allowed` once per 8-bit value, and lists the first values over the
   tolerance with a scalar pass, in the old order, only over rows that have
   any. Every value is still compared. Values are 0 to 255, so the float
   arithmetic is exact (a row's sum is far below 2^24, which a precondition
   holds). Evidence it gives the same results: a scratch test (not committed)
   ran the old loop and the new one on a random 1200 × 800 frame against a
   3000 × 2000 render, with differences up to ±12 so that many values are over
   the tolerance: same worst (12), mean, count (1,840,940) and first eight
   values over; and the ten reports the region and full-decode tests print
   (worst, mean, count and first values over) are byte for byte those of the
   old comparison (`cmp` of the sorted lines of a full run before and of a
   `LiveRegionRendererTests|ImageIOFullDecodeTests` run after). Time for that
   region: 0.57 to 0.58 s before, 0.008 to 0.010 s after (a raw-pointer loop,
   tried first, gave 0.35 s). In a run of the two suites alone,
   "Full-size ImageIO decodes" took 0.75 s (its `renderUnchanged` was 4.2 s
   before #253 and 2.1 s after, "the rest is `LiveRegionRendererTests.compare`")
   and "Live region renderer" 0.71 s.
5. **#274**, below.

**Source changes** (testability only, nothing in the app behaves differently):
- `WorkLane` (`Preview/WorkLane.swift`): two internal read-only accessors,
  `requestCount` (requests that reached the lane) and `waiterCount(forKey:)`,
  beside the existing test-only `pendingCount`.
- `MemoryCache` (`Preview/PreviewService.swift`): an `NSCacheDelegate` counts
  what the cache evicts on its own, past its limit or under memory pressure,
  and not what `MemoryCache` removes or replaces itself (`droppedCount`;
  `PreviewService.memoryDropCount`, internal; code review C2). For that,
  `insert` and `removeAll` now take the type's lock, as `insertFullResolution`
  already did. `deinit` clears the delegate, which NSCache holds unowned
  (code review C1).
- `Catalog.editHistoryListSQL` (`Catalog/EditHistory.swift`, internal): the
  history list's statement, named so `longHistoryReads` checks the statement
  the list runs (code review C3). Same SQL as before.
- `FakeImmichServer` (PhotoFixtures, test support linked by the app for the
  debug script): `stopListening()`, which cancels the listener and returns once
  it reports `.cancelled`, at once if it already has (after `stop()` or an
  earlier call; code review C4).

## Which suites

Pool time charged to each suite's test code in one sampled full run (10 ms
samples on cooperative-pool threads; 49 two-second windows covering about 98 s
of the 120 s run). Every suite with about a second or more takes the trait,
except two (below).

| Suite | Pool time before | | Suite | Pool time before |
|---|---|---|---|---|
| GainMapAdjustmentTests | 100 s | | EmbeddedLensTests | 4.6 s |
| DetectionMaskRenderingTests | 85 s | | BrandingTests | 4.4 s |
| GainMapHDRTests | 57 s | | LicenseTextTests | 4.2 s |
| MaskDetectionTests (named) | 26 s | | MachineLearningNoiseReductionTests | 4.1 s |
| ReferenceTests | 24 s | | ColorNoiseReductionTests | 3.6 s |
| LiveSessionTests | 19 s | | SharpeningMapTests | 3.6 s |
| BlackAndWhiteTests | 14 s | | SpotRenderingTests (named: SpotTests) | 3.5 s |
| CameraColorStepTests | 13 s | | GoldenTests | 3.2 s |
| ColorFringesTests | 9.5 s | | ColorAlignmentTests (named) | 3.2 s |
| StitchableKernelTests | 9.3 s | | EffectsRenderingTests | 3.1 s |
| LensRenderingTests | 8.6 s | | DemosaicKernelTests | 2.9 s |
| SharpeningMapSessionTests | 7.4 s | | GainMapRenditionTests | 2.5 s |
| GPUDemosaicDecodeTests | 7.1 s | | LocalizationTests | 2.3 s |
| RuntimeKernelTests | 6.6 s | | MaskReferenceTests | 1.8 s |
| RAWDecodeGraphTests | 6.0 s | | WhiteBalanceAcrossDecodersTests | 1.8 s |
| LiveRegionRendererTests (named) | 5.5 s | | GoldenHarnessTests | 1.7 s |
| EstimateEdgeTests | 5.4 s | | SharpenTests | 1.6 s |
| AdjustmentRendererTests | 1.6 s (after) | | MaskRenderingTests | 1.4 s |
| EditHistoryTests | 1.4 s | | PixelMagnifierTests | 1.4 s |
| LensCorrectionTests | 1.3 s | | LinearRawDecodeTests | 1.1 s |
| LibRawFallbackPipelineTests | 1.1 s | | RAWDecodeTests | 1.1 s |
| HDRChoiceOutputTests | 1.0 s | | DeferredRenderTests (named) | 0.9 s |

`DeferredRenderTests` spends its time on other threads here (Core Animation),
but the issue names it and its bodies are synchronous renders, so it moves
too. Left on the pool: `PublishJobTests` (1.9 s spread over about 30 tests,
mostly creating a render engine; its timing was settled in PR #307) and
`ImportHashMemoryTests` (serialized, one test at a time, and it measures the
process's memory while hashing). `ImageIOFullDecodeTests`,
`LensAlignStaleAreaTests`, `CopyAdjustmentsTests` and the merge suites already
used `offCooperativePool`.

After the change, one sampled full run: test code held pool threads for about
15 s (from 478 s), the largest share `ImportHashMemoryTests` 2.2 s; the moved
suites ran on the blocking-work threads.

## Inventory: every wall-clock dependence in `Tests/`

Searched for `.timeLimit` (none), `Task.sleep`, `usleep`/`sleep`, clocks and
`Date()` comparisons, `measure`, deadlines and polling loops, semaphores and
`wait(timeout:)`, `asyncAfter`, request timeouts and the fake server's delays,
in `Tests/` and `Sources/PhotoFixtures`.

| Where | What | Verdict |
|---|---|---|
| `WorkLaneTests.requestsForTheSameKeyShareOneJob` | 50 ms sleep for five requests to join before the gate opens | **Changed**: waits until the lane has received five (`requestCount`), checks they share one job (`waiterCount == 5`), then opens |
| `WorkLaneTests.higherPriorityAndNewerRequestsRunFirst` | 20 ms and 10 ms sleeps to order arrivals | **Changed**: each request is waited for before the next is made; the four are pending before the gate opens |
| `WorkLaneTests.cancellingTheLastWaiterCancelsTheJob` | already free of time (`a269f4c`); `while pendingCount == 0` could hang if the lane started the job | **Changed**: waits for two requests, then `#require(pendingCount == 1)` |
| `WorkLaneTests.aJobKeepsRunningWhileOtherWaitersRemain` | 20 ms sleeps for the first to start and the second to join | **Changed**: waits for each; checks two waiters, then one after the cancel. The job now fails if its task was cancelled (M3: the old test could not see that) |
| `WorkLaneTests.reservedSlotsStartOnlyUrgentJobs` | `eventually` polls to a 2 s deadline; a 50 ms sleep to see no third start | **Changed**: once all requests have reached the lane, those not started are pending (`#require(pendingCount == 2)`, before and after the urgent one); the lane decides in the same turn, so no wait |
| `ImporterTests.cancellationStopsAtAChunkBoundaryAndKeepsWholeChunks` | 15 ms per file in the hasher; the Stop raced the import (40 files could all finish first) | **Changed**: the hasher lets twelve files through and holds the rest until cancelled; the Stop comes once two are held, so it always lands in the second chunk with four hashed. Expects exactly 8 imported and 14 hashed |
| `EditHistoryTests.longHistoryReads` | `#expect(listed < .milliseconds(250))` | **Changed**: every snapshot is made unreadable and the list is unchanged (it reads no snapshot; M9 decodes them and fails); the list's own statement selects only `id, label, createdAt` and its plan is one search of `editHistory` by the `versionId` index (C3; M20, M20b). The timing is still printed, not asserted (whether AC15 stands on that is the owner's, review Q1) |
| `RemoteConnectionTests` (check's unreachable case) | `server.stop()` then a 100 ms sleep before expecting "unreachable" | **Changed**: `await server.stopListening()` |
| `RemoteSessionTests.returns(within:)` | 10 s bound that turns a lost result into a failure | **Changed**: 60 s, as `PublishJobTests`' bounds (worst step seen on CI 7 s, under the old starvation); a hang guard, never a wait. `alreadyCancelledCalls` stops at its first hang so a real hang costs one bound, not fifty |
| `PreviewTests.serviceGeneratesOnceThenServesFromCache`, `GainMapHDRTests.serviceCachesByHeadroom` | NSCache keeps the entry just stored | **Changed** (#274, below) |
| `RemoteConnectionTests.client` default 5 s request timeout; `RemoteSessionTests.session` 5 s | URLSession's idle timer | Safe: the fake server answers from its own Dispatch queue, whatever the pool does, and the client reads on URLSession's queue whatever its caller does (C16, `capWhileCallerStarved`). Tests that hold answers set their own: `PublishJobTests` 120 s |
| `RemoteImportTests.stop` | `.slow(2 s)` pieces; 300 ms sleep before "nothing sent after" | Safe: the Stop is sent from the server's own callback when the third original is asked for, synchronously; the 2 s pauses are server-side against the 5 s timer; the 300 ms sleep only limits what a negative check can see (slower makes it weaker, never false) |
| `RemoteImportTests.failures`, `unreachable` | 10 ms retry delays | Safe: lower bounds |
| `RemoteReviewFixTests.capWhileCallerStarved` | `answered.wait(timeout: 60 s)` on its own executor | Safe: the bound only ends the hold if the cap never comes; the result is an event |
| `PublishJobTests` | 60 s bounds (`endingRecordsAnAnswer`, `notFullySentCancelledAtOnce`, `personsStop`), 120 s client timeout, `endingGivesUpAtTheBound`'s lower bound, `stepsFollowEachUpload`'s 300 ms bound (decides nothing), `notFullySentCancelledAtOnce`'s 200 ms sleep (any Stop before the body is sent is the same case) | Safe as settled in PR #307 (publishing-engine `status.md`, "CI fix", "C15", "Q8") |
| `PublishJobTests.stopDuringRetryCheck` | `.slowCheck(30 s)` against the app's 30 s client timeout: the test's cancel must land within 30 s of the server seeing the request (one pool hop) | Safe as kept, with the pool no longer held: see the probe under **Starvation** (worst wait after the fix: 1.3 s with eleven of fourteen threads held, 6.4 s on a one-thread pool; before: 48 s and 211 s). Making it free of time needs a client timeout parameter on `PublishConnection.connect`: proposed follow-up |
| `HDRMergeJobTests` "Waiting with a deadline" | `MainActorWait` on a fake clock; `!whileTrue({ true }, timeout: 50 ms)` | Safe: fake time; the real one can only take longer and the condition never ends |
| `ExportTests.existingFilesAreSkippedOverwrittenOrKept` | 20 ms sleep so the overwrite has a new mtime | Safe: a lower bound |
| `WriteChainTests` (`await Task.yield()` before `!order.contains(4)`) | a negative check after one yield | Safe: slower only makes it see less |
| `ServerKeyPairingTests`, `PublishKeyPairingTests`, `PublishJobTests` polling loops | `while … { await Task.yield() }` with no deadline | Safe: no time |
| `EditHistoryTests.relativeWords` | "Today"/"Yesterday" against the real clock | Safe for load: fails only if local midnight falls inside the synchronous body |
| `PublishRulesTests` ±25 h dates against a day-old cutoff | dates | Safe: an hour of margin |
| `SharpeningMapSessionTests.refinementCostAndScale`, `RuntimeKernelTests` (large brush), `PresetPackSampleTests` | timings printed | Safe: nothing asserted |
| `VideoTests` duration ±0.2 s, `CopyImportTests` dates | media and file dates | Not timing |
| `SyntheticVideo` (PhotoFixtures) 2 ms poll of `isReadyForMoreMediaData` | no deadline | Safe |
| `DeferredRenderTests` fence, `MergeSafetyTests` `hdiutil` `waitUntilExit` | waits for completion, no bound | Safe |
| `BlockingWorkTests.widthIsBounded` (new) | 20 ms blocking per job | Safe: `most <= 2` cannot fail from slowness |
| `GPUDemosaicDecodeTests.fallbackOnFailure` (`fallbackLogged`) | reads the unified log (`OSLogStore`, this process) once, right after the decode logs its fallback: load-dependent, not wall-clock, if the log daemon takes the line late (code review Q2) | **Changed**: reads again every 0.1 s until the line is there; the 60 s bound only turns a missing line into a failure. A single read was not seen to miss (probe under **Code review, first pass**) |
| `RemoteConnectionTests.stopListeningAfterStop` (new, C4) | `RemoteSessionTests.returns`' 60 s bound | Safe: a hang guard; the listener's `.cancelled` is the event |

## #274

**In this change.** It is the same theme (a test fails because the machine is
loaded, not because anything is wrong), small, and it failed in the first full
run here, together with a second test of the same kind
(`GainMapHDRTests.serviceCachesByHeadroom`, both cases) that #274 does not
name. Both expected an `NSCache` to keep the entry just stored; NSCache evicts
under memory pressure and nothing turns that off. Keeping entries in a cache
that can't evict would change the app's memory behaviour, so the tests changed
instead: `MemoryCache` counts what NSCache evicts on its own, and each check
accepts a missing entry only when the cache evicted something since the
request (and, for the gain map, otherwise requires the very image returned).
After code review C2 the count leaves out what `MemoryCache` removes or
replaces itself, so a service that stores the entry and then throws it away
fails the checks (M15, M15b), as before this branch.
`memoryCacheCountsWhatItLetsGo` checks the count: removals and replacements
through the cache are not counted, what it evicts past its cost limit is,
once each; `memoryCacheSkipsOnlyItsOwnRemovals` checks the rule behind it;
M6, M6b, M7 and M15 to M18 below show the checks still fail when nothing is
stored, nothing is counted, or the cache's own removals are. A run where the cache
does drop the entry prints a line (`…: dropped, N drops`). No run after the
fix dropped it (eight full runs and 50 runs of these tests), so the fallback
has not been seen taken under real memory pressure here: that NSCache tells
its delegate of a pressure eviction rests on Apple's documentation of
`cache(_:willEvictObject:)` ("called when an object is about to be evicted or
removed") and on the cost-limit case above. If it did not, these two checks
would fail under pressure as before, no worse.

## Checked against broken behaviour

Each mutation was applied, the package built, the named tests run, the file
restored from a copy and compared with `cmp`, and `git status` checked clean
for it (scratch script; the full output is quoted in short here).

| # | Mutation | Tests run | Result |
|---|---|---|---|
| M1 | `WorkLane`: a request never joins an existing job | WorkLaneTests | `requestsForTheSameKeyShareOneJob` (waiterCount 5), `aJobKeepsRunningWhileOtherWaitersRemain` (waiterCount 2) fail; the latter then hangs on the lost cancellation (killed after 60 s; the old test hangs there too) |
| M2 | `WorkLane`: within a priority the oldest starts first | WorkLaneTests | `higherPriorityAndNewerRequestsRunFirst` fails (order) |
| M3 | `WorkLane`: cancelling one waiter cancels the job others still wait on | WorkLaneTests | `aJobKeepsRunningWhileOtherWaitersRemain` fails (waiterCount 1; `CancellationError`) (by reading the old test: its job ignored cancellation and returned 7 anyway, so the second waiter still got 7 and it passed) |
| M4 | `WorkLane`: reserved slots ignored | WorkLaneTests | `reservedSlotsStartOnlyUrgentJobs` fails (`pendingCount == 2`) |
| M6 | `PreviewService`: a loaded thumbnail is not kept in memory | serviceGeneratesOnceThenServesFromCache | fails (`kept != nil \|\| memoryDropCount > dropsBefore`) |
| M6b | `PreviewService`: a gain-map HDR version is not kept in memory | serviceCachesByHeadroom | both cases fail |
| M7 | `MemoryCache`: the counter is not the cache's delegate | memoryCacheCountsWhatItLetsGo | fails (at first `droppedCount == 2`; run again after C2 and after C5: the cost-limit bounds, 0 counted) |
| M8 | `Importer`: a cancelled hash becomes a failed file and the chunk goes on | cancellationStopsAtAChunkBoundaryAndKeepsWholeChunks | fails (`hashed == 14`: the import went on after the Stop). Nothing past the first chunk is committed even so: GRDB's reads throw on a cancelled task |
| M9 | the history list decodes every snapshot | longHistoryReads | fails (decompression error) |
| M10 | `ImmichClient`: an unreachable local server reported as not local | RemoteConnectionTests | the unreachable case fails (`isLocal`) |
| M11 | `RemoteHTTPSession`: a result that came before the wait is dropped (C22) | endBeforeWait | fails after the 60 s bound (63.9 s) |
| M12 | `LiveRegionRenderer`: the region rendered at +0.05 EV | LiveRegionRendererTests | all seven comparisons fail (`over == 0`) |
| M13 | `BlockingWorkExecutor`: no width | BlockingWorkTests | `widthIsBounded` fails (`most <= 2`) |
| M14 | the trait runs the test where it is | BlockingWorkTests | both trait tests fail (queue label) |
| M15 | `PreviewService.image(for:)`: `memory.removeAll()` right after `memory.insert` (the entry stored, then thrown away; C2) | serviceGeneratesOnceThenServesFromCache | fails (`kept != nil \|\| memoryDropCount > dropsBefore`) |
| M15-old | M15, with the counter counting every removal as at `1c4a322` | serviceGeneratesOnceThenServesFromCache | **passes**: the weakness C2 named, now closed |
| M15b | `gainMapHDRImage`: `memory.removeAll()` right after the insert | serviceCachesByHeadroom | both cases fail |
| M16 | `MemoryCache`'s counter counts its own removals and replacements | memoryCacheCountsWhatItLetsGo, memoryCacheSkipsOnlyItsOwnRemovals | both fail (`droppedCount == 0` twice, and before C5 the cost-limit bracket too; the rule's four counts) |
| M17 | an insert's mark skips every eviction of that call, not only the replaced entry | the same two | both fail (the bracket: the eviction past the limit inside the replacing insert is lost; the rule) |
| M17b | an insert that replaces nothing marks everything (a slip made and caught while writing the fix) | the same two | `memoryCacheCountsWhatItLetsGo` fails (0 counted, 17 missing) |
| M18 | the mark applies on every thread | memoryCacheSkipsOnlyItsOwnRemovals | fails (another thread's eviction during the mark not counted) |
| M19 | `MemoryCache`: `drops` declared before `cache`, and `deinit`'s `cache.delegate = nil` removed (C1) | freeingACacheThatHoldsEntriesIsSafe | the test process dies on signal 6 (the review's scratch program: SIGSEGV) |
| M19-control | the declarations swapped, `deinit` kept | freeingACacheThatHoldsEntriesIsSafe | passes: `deinit` is what makes it safe |
| M20 | the history list's statement also selects `stack` (C3) | longHistoryReads | fails (`columns`) |
| M20b | the `versionId` index dropped from `editHistory`'s schema (scratch only; migrations are never edited) | longHistoryReads | fails (`plan`) |
| M21 | `stopListening()` back to swapping in a handler for `.cancelled` (C4) | stopListeningAfterStop | fails at the 60 s bound (63.3 s) |
| M22 | the fallback's log line worded otherwise (Q2) | fallbackOnFailure | both cases fail after the 60 s bound (121 s, the cases run side by side) |

## Starvation, before and after

"Before" is the tests at `4c99958` built against this branch's sources (the
source additions are additive); "after" is this branch with
`BlockingWorkExecutor`'s width set to 3, a CI runner's core count. A scratch
test (never committed) adds the load and a probe: every 100 ms the probe times
a `Task.yield()`, which is how long a continuation waits for a pool thread.
"Start to end" is each test function's time from its start event to its end
event in the event stream, the measure in which CI showed 200 to 390 s for
trivial tests.

| Run | Before | After |
|---|---|---|
| Full suite, 14 threads, sampled (one run each) | pool held by test code ≈ 478 s; start to end median 71 s, 1,504 of 1,629 over 60 s | ≈ 15 s; median 3.2 s, 45 over 60 s (all in the moved suites, queued for the blocking-work threads) |
| E1: full suite, eleven pool threads held by blocking tasks for 450 s | passed; probe worst 48.5 s, 5 waits over 1 s; start to end median 38.6 s, 623 over 60 s | passed; probe worst 1.29 s, 1 over 1 s; median 1.7 s, 65 over 60 s (moved suites) |
| E3: full suite on a one-thread pool (`LIBDISPATCH_COOPERATIVE_POOL_STRICT=1`) | passed; probe worst 211 s, 5 waits over 1 s; start to end median 199 s, every test function over 60 s (1,523); the last test ended at 238 s | passed; probe worst 6.4 s, 1 over 1 s; median 8.8 s; every test ended by 91 s |
| E2: the changed timing tests beside three tasks blocking a one-thread pool 2.5 s at a time (45 s) | passed, 5 of 5 runs | passed, 1 of 1 |
| E4: `longHistoryReads` beside one task that blocks a one-thread pool 1 s, yields, and again, for 150 s (every continuation waits up to 1 s, but the test keeps moving) | **`longHistoryReads` failed 2 of 2**: `listed < .milliseconds(250)` with the list measured at 1.008 s and 1.010 s | passed 3 of 3 (the list measured at 0.3 ms: the suite now runs off the pool, and asserts no time) |

What this shows and does not show:
- The starvation is real here too, not only on CI: with fourteen threads a
  continuation waited up to 48 s for a thread before the fix, under 1.3 s after
  (E1). The old wall-clock limits (250 ms, 2 s, 10 s) sat well inside that.
- E1 narrows the pool only once its blocking tasks get threads, which they do
  after the tests already queued; E3 narrows it from the start, and before the
  fix it gives CI's picture: trivial tests 200 s from start to end, one
  continuation waiting 211 s for the thread. After: under 7 s.
- E4 reproduces one old failure on demand: a hog that blocks every
  continuation for up to a second puts the 250 ms limit out of reach.
- No other old timing test failed in these runs. The FIFO order of the
  cooperative queue mostly keeps a test's own steps in order however long they
  wait (E2), so these limits failed on CI only where a timer or another thread
  raced the waiting steps, as `cancellingTheLastWaiterCancelsTheJob`'s 10 s
  sleep did (#256) and PR #307's two did. I could not force those races here;
  the case for each change is the structure in the inventory, and each changed
  test is shown to still fail when its behaviour breaks.

## Determinism

By structure first (`docs/WORKFLOW.md`, "Determinism claims"); the run counts
below bound what is left.

- **Work lane tests.** Every wait is for state the test's own requests create
  (`requestCount`, `waiterCount`, `pendingCount`, read on the lane's actor),
  and every job waits on a gate the test opens. The lane decides in the same
  actor turn whether a request starts, joins or waits, so once
  `requestCount` says a request has arrived its effect is there. No timer,
  sleep or clock is left; the order of arrival is fixed by waiting for each
  request before making the next.
- **Importer cancellation.** The hasher holds every call past the twelfth until
  cancelled, and the cancel is sent only once two are held (so the four before
  them have finished: at most two run at once). The state the Stop meets is the
  same on every run.
- **Edit history.** No time is asserted; the list either reads the snapshots or
  it does not.
- **Unreachable check.** The listener's `.cancelled` state is the event; a
  connection made after it is refused by the system.
- **`RemoteSessionTests.returns`.** A result that exists returns at once and
  cancels the timer; only a lost one waits for the 60 s bound.
- **Memory-cache checks (#274).** Each passes whether or not the cache keeps the
  entry, as long as an eviction of NSCache's own is counted; NSCache's delegate
  is told of every object it lets go of (Apple's documentation of
  `cache(_:willEvictObject:)`; `memoryCacheCountsWhatItLetsGo` shows the
  delegate is wired and sees the cache's own evictions; see **#274** for what
  was and was not observed). After C2 an eviction under pressure is never
  skipped: it runs on a thread that holds no mark (the marked thread is inside
  `MemoryCache`'s own NSCache call), and a mark covers only its thread
  (`memoryCacheSkipsOnlyItsOwnRemovals`, M18).
- **`memoryCacheCountsWhatItLetsGo`.** The cost-limit part holds whatever
  NSCache evicts under pressure, and whenever (code review C5). k0 to k18 are
  inserted once and never removed or replaced, so each one missing is exactly
  one count. k19 is reckoned apart: its first entry adds 0 counts (replaced, so
  skipped) or 1 (evicted under pressure before the replace, leaving no key
  missing), its second 1 if it is gone. So `missing + secondGone <= countedAfter`
  and `countedBefore <= missing + secondGone + 1`, with the count read before
  and after looking. Before C5 the bracket counted k19 like the others, and an
  eviction of k19's first entry before the replace broke its lower half
  (E-old under **Code review, second pass**). The part asserting 0 for the cache's own removals and
  replacements (a 1 MiB cache of 64-byte entries) could fail only if NSCache
  evicted one of them under memory pressure inside that sub-millisecond
  stretch: the same exposure as the `droppedCount == 0` the test had before
  (accepted at the first review), bounded by the runs below.
- **`memoryCacheSkipsOnlyItsOwnRemovals`, `freeingACacheThatHoldsEntriesIsSafe`.**
  No NSCache state shared with anything (the first calls the counter directly;
  its other thread is joined by a semaphore before the count is read); the
  second frees caches it alone holds.
- **`stopListeningAfterStop`.** The listener reports `.cancelled` once, on the
  server's queue; the record is set under a mutex before waiters are resumed,
  and a waiter checks it under the same mutex, so any order of `stop()`, the
  report and `stopListening()` ends the same way. The 60 s bound only turns a
  hang into a failure.
- **`longHistoryReads` (C3).** A fixed statement's columns and its plan on a
  fixed schema with no `ANALYZE` statistics: nothing varies between runs.
- **`fallbackOnFailure` (Q2).** Passes once the line can be read; only a line
  that takes 60 s to reach the log store fails.
- **Suites moved off the pool.** No assertion changed; each test runs the same
  code in the same task on other threads.

Runs after C5 (at `4488769`), all passed: `memoryCacheCountsWhatItLetsGo`,
`memoryCacheSkipsOnlyItsOwnRemovals` and `freeingACacheThatHoldsEntriesIsSafe`,
200 unloaded and 100 on a one-thread pool (a per-run flake bound near 1%, 95%);
no `dropped` line.

Runs after the first review's fixes (at `223891a`), all passed:

| Set | Unloaded | One-thread pool (`LIBDISPATCH_COOPERATIVE_POOL_STRICT=1`) |
|---|---|---|
| Fast: `memoryCacheCountsWhatItLetsGo`, `memoryCacheSkipsOnlyItsOwnRemovals`, `freeingACacheThatHoldsEntriesIsSafe`, `stopListeningAfterStop`, `RemoteConnectionTests` (18 tests) | 100 | 50 |
| Slow: `longHistoryReads`, `serviceGeneratesOnceThenServesFromCache`, `serviceCachesByHeadroom`, `fallbackOnFailure` (4 tests, 6 cases) | 20 | 10 |

150 clean runs of the fast set bound a per-run flake rate there at about 2%
(95%), 30 of the slow set at about 10%; the claims rest on the structure
above. No run printed a `dropped` line.

Runs after the fix (before the first review), all passed (0 failures in all):

| Set | Unloaded | One-thread pool (`LIBDISPATCH_COOPERATIVE_POOL_STRICT=1`) | 14 `yes` processes beside it | Beside a CI-toolchain build |
|---|---|---|---|---|
| Fast: `WorkLaneTests`, the importer cancellation, `memoryCacheCountsWhatItLetsGo`, `BlockingWorkTests`, `RemoteConnectionTests` (25 tests) | 200 | 100 | 100 | 100 (the build stopped at a compile error partway; fixed in `d2646dc`) |
| Slow: `serviceGeneratesOnceThenServesFromCache`, `serviceCachesByHeadroom`, `RemoteSessionTests`, `longHistoryReads` (9 tests) | 20 | 10 | 10 | 10 |
| Full `swift test` | 6 (one sampled) | 1 (E3) | — | — |

The two sets ran at `d2646dc`; the two later commits changed only
`LiveRegionRendererTests.compare` (in neither set; its suites ran in the full
runs and under M12) and added an assertion to `memoryCacheCountsWhatItLetsGo`
that holds whenever the count sees every eviction (`>=`, whatever NSCache
chooses to drop). Plus E1 (eleven of fourteen pool threads held) once. 500 clean runs of the
fast set bound a per-run flake rate at about 0.6% (3/500, 95%); 50 of the slow
set at about 6%; the claims above rest on the structure, and the runs bound
what the structure might have missed. The memory-cache checks run once each
per full run and in the slow set: their remaining risk is the unobserved
pressure path described under **#274**.

## Build and test

Toolchain here: Swift 6.4.2 (Xcode default). CI toolchain: Xcode 26.3 at
`/Applications/Xcode_26.3.app` (Swift 6.2.4).

- **Baseline** (`4c99958`, before any change): `swift build --build-tests`
  clean (two warnings in `SmartAlbumTests.swift:165` and
  `VirtualCopiesTests.swift:170`, older than this branch). Full `swift test`:
  first run failed with 3 issues, #274's test and both cases of
  `GainMapHDRTests.serviceCachesByHeadroom` (1,671 tests, 99.9 s); the second
  run passed (120.1 s, sampled).
- **Latest** (after C5, at `4488769`): `swift build --build-tests` clean, no
  new warnings. Full `swift test`: 1,678 tests in 229 suites passed in 103.7 s,
  no `dropped` line. CI toolchain (`DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer
  swift build --build-tests --scratch-path .build-xcode26.3`): "Build complete!
  (12.62s)", exit 0, incremental.
- **After the first review's fixes** (at `223891a`): `swift build
  --build-tests` clean, no new warnings (the files changed compile with none;
  the two older ones remain). Full `swift test`: 1,678 tests in 229 suites
  passed in 103.2 s, no `dropped` line. Before the fixes: 1,675 tests, 103.8 s,
  105.3 s and 106.1 s at `23b4632`, 103.9 s at `8ed43ca`.
- **CI toolchain**: `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3`:
  the first run failed on `BlockingWorkTests.swift:36` (Swift 6.2 rejects a
  local `Mutex` captured by a child task's closure; Swift 6.4 accepts it),
  fixed in `d2646dc` with `Locked`; then "Build complete!" at `8ed43ca`, and
  last at `223891a`: "Build complete! (22.60s)", exit 0, incremental over the
  earlier build of that scratch path; only the older `VirtualCopiesTests.swift:170`
  warning.

## Code review, first pass (`code-review.md`)

Fixed by a fresh engineer on 2026-11-28, on top of `1c4a322`. Every fix was
checked against broken behaviour (M7 again, and M15 to M22: **Checked against
broken behaviour**), each file restored and
compared with `cmp` (Python `filecmp`, byte for byte) and `git status` clean
after each.

| # | Finding | Answer | Commit |
|---|---|---|---|
| C1 | `NSCache.delegate` is unowned and NSCache tells it of every entry left when it is freed; `MemoryCache` was safe only by declaration order | **Fixed**: `MemoryCache.deinit` sets `cache.delegate = nil` (a deinit body runs before any stored property is destroyed). New test `freeingACacheThatHoldsEntriesIsSafe` frees 100 caches holding entries. M19 (declarations swapped, `deinit` line removed): the test process dies with SIGSEGV. M19-control (declarations swapped, `deinit` kept): passes. | `f40356f` |
| C2 | The drop count also counted what `MemoryCache` removes itself, so the #274 fallback could not tell "the cache evicted it" from "the service threw it away" | **Fixed**: the counter skips the cache's own removals. NSCache calls its delegate synchronously on the calling thread for `removeObject`, `removeAllObjects` and a replacing `setObject`, and evicts past its cost limit inside `setObject` on the inserting thread (scratch probe, `swiftc -O`, below). So `MemoryCache` marks its own call with its thread: a removal by key or all marks everything that thread removes; an insert that replaces an entry marks only that entry (the same call's cost-limit evictions are still counted); an insert that replaces nothing marks nothing. Marks are made under `MemoryCache.lock` (`insert` and `removeAll` now take it too), so there is at most one; an eviction on any other thread (memory pressure) is always counted. `memoryCacheCountsWhatItLetsGo` now asserts that a replacing insert, the full-resolution swap and `removeAll` count 0, and that the cost-limit evictions are counted once each, including one made inside an insert that replaces an entry with a wider one (`countedBefore <= missing <= countedAfter`, read on both sides so a pressure eviction between can't break it). New `memoryCacheSkipsOnlyItsOwnRemovals` drives the counter's rule directly (no NSCache): outside a mark counted, inside `.everything` skipped, inside `.only(x)` only `x` skipped, another thread's eviction during this thread's mark counted, the mark gone after its call. **The mutation the review asked for**: M15 (`memory.removeAll()` right after `memory.insert` in `image(for:)`) fails `serviceGeneratesOnceThenServesFromCache`; M15-old (the same with the counter counting every removal, as at `1c4a322`) passes it, which is the weakness C2 named; M15b (the same in `gainMapHDRImage`) fails both cases of `serviceCachesByHeadroom`. M7, M16 to M18 below cover the counter itself. | `f40356f`, `223891a` |
| C3 | `longHistoryReads`' title still claimed a time, and its plan assertion (`contains("editHistory")`) held for any plan, on a hand-written copy of the query | **Fixed**: the list's statement is named (`Catalog.editHistoryListSQL`, internal, used by `editHistory(forVersion:)`), and the test checks that statement: its columns are exactly `id, label, createdAt` (GRDB `Statement.columnNames`), and its plan is exactly `SEARCH editHistory USING INDEX editHistory_on_versionId (versionId=?)` (one row: the index, no sort step, no other table, so "never touches the photo's own row" is now checked). GRDB names the `.indexed()` index `editHistory_on_versionId`, not `index_…` as the review guessed. Title: "AC15: listing 100 entries of large stacks reads no snapshot and never touches the photo's own row". The timing is still printed and not asserted (Q1 is the owner's; not changed). M20 (`stack` added to the list's `SELECT`) and M20b (the `versionId` index dropped from the schema) each fail it. | `b06d4bd` |
| C4 | `FakeImmichServer.stopListening()` hung for ever after `stop()` or a second call | **Fixed**: one record of the listener's end (`ListenerEnd`), filled by a state handler installed once at start; `stop()` and `stopListening()` both cancel, and `stopListening()` returns at once when the end is already recorded, else when it comes. New test `stopListeningAfterStop` (`stop()`, then `stopListening()` twice, under `RemoteSessionTests.returns`' 60 s hang guard). M21 (the old handler-swapping body back) fails it at the bound. | `d80dc50` |
| Q2 | `GPUDemosaicDecodeTests.fallbackOnFailure` reads the unified log right after the decode logs | **Made independent of it**: nothing documents a line as readable through `OSLogStore` once written (the store is read through the log daemon), so `fallbackLogged` reads again, every 0.1 s, until the line is there, with a 60 s bound that only turns a line that never comes into a failure. A scratch probe (`swiftc -O`; `Logger.notice`, then `OSLogStore(scope: .currentProcessIdentifier)` at once) found the line in 100 of 100 reads unloaded and 100 of 100 beside 14 `yes` processes and 14 spinning threads (a read took up to 3.8 s), so the single read was not seen to miss; the re-read is insurance against what is undocumented. Added to the inventory. M22 (the log line's text changed) fails both cases after the bound. | `7a76e46` |

## Code review, second pass (`code-review.md`, `3212207`)

| # | Finding | Answer | Commit |
|---|---|---|---|
| C5 | Nit: the cost-limit part of `memoryCacheCountsWhatItLetsGo` failed if NSCache evicted k19 under pressure before the k19 replace (one count, no key missing), and its comment said a pressure eviction couldn't break it | **Fixed** as the review suggested: `missing` counts k0 to k18 only (inserted once, never replaced: one count each), and k19 is reckoned apart (its first entry 0 or 1, its second 1 if gone): `missing + secondGone <= countedAfter && countedBefore <= missing + secondGone + 1`. The comment now says exactly that. The one thing this part no longer catches on its own is a replaced entry being counted (M16 added exactly the +1 the bounds now allow for k19): at the moment of the replace that is indistinguishable from a pressure eviction of k19's first entry, so no check here can catch it without failing under pressure. M16 still fails the test, at the two `droppedCount == 0` checks above it, and fails `memoryCacheSkipsOnlyItsOwnRemovals`. Checked (filter `memoryCacheCountsWhatItLetsGo`; each file restored, `filecmp` identical): M7, M17 and M17b fail the new bounds (line 319); M16 fails at lines 286 and 293. **The early-eviction stand-in**: a scratch `MemoryCache.dropUnmarked("k19")` (an unmarked removal, counted exactly as a pressure eviction) called right before the replace makes the test at `3212207` fail (E-old: `countedBefore <= missing && missing <= countedAfter`), and the new test pass (E-new). | `4488769` |

## README

Nothing to change: no requirement, build command or layout changed.

## User guide

Nothing to change: no app behaviour changed.

## Not done

- `PublishJobTests.stopDuringRetryCheck` keeps its 30 s window (see the
  inventory); a follow-up is proposed.
- Product code that blocks pool threads in the app (Vision's
  `VisionMaskDetector.detect` runs `performRequests` synchronously inside an
  async function; synchronous renders inside `Task.detached` work) is not
  touched: it is the app's own scheduling, not the tests'.

## Open questions

None.
