# Time-limited tests independent of wall time on CI: code review

Owner: code-reviewer. Date: 2026-11-28. Step 4 of `docs/WORKFLOW.md` (bug fix path).
Reviewed: `bug/ci-wall-time-tests`, 4c99958..af997fa (10 commits, all signed), against
issues #259 and #274 and the **Bug** section of `status.md`.
Build and tests: `swift build --build-tests` clean (only the two older warnings,
`SmartAlbumTests.swift:165`, `VirtualCopiesTests.swift:170`); full `swift test`
1,675 tests in 229 suites passed in 104.2 s; CI toolchain
(`DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build
--build-tests --scratch-path .build-xcode26.3`) "Build complete!"; repeated and
loaded runs under **Determinism** below. No golden or tolerance touched.

## Verdict

Ready for QA once C1 and C2 are fixed (both small); nothing here is a Blocker.
The fix does what #259 asks: the wall-clock waits in `Tests/` are now events or
hang guards, the suites that held the cooperative pool moved off it with a trait
whose executor I found no deadlock path through, and the changed tests still
fail when their behaviour breaks. Two things in the #274 part need work: the
check it relies on can't tell an NSCache eviction from the service removing its
own entry (C2), and the new cache delegate is safe only because of the order the
properties are declared in (C1).

## Findings

| # | Severity | Where | Finding | Failure | Rule |
|---|---|---|---|---|---|
| C1 | Should fix | `Sources/PhotoCore/Preview/PreviewService.swift:541-562` | `NSCache.delegate` is `assign` (`@property (nullable, assign) id<NSCacheDelegate> delegate`, i.e. `unowned(unsafe)`), and NSCache calls `cache(_:willEvictObject:)` for every remaining object when it deallocates. `MemoryCache` is safe today only because Swift happens to destroy stored properties in declaration order, and `cache` (541) comes before `drops` (543). The language doesn't promise that order. | A scratch program (`swiftc -O`) with the same two properties declared the other way round (delegate first, then the cache holding one entry) crashed on deallocation with SIGSEGV (exit 139). With the order as in `MemoryCache` it printed the evictions and exited cleanly. So swapping lines 541 and 543 (a tidy-up, or `fullResolutionKey` moved), or anything that ever keeps the NSCache alive longer than `MemoryCache` (an eviction under way on another thread when the service goes), makes freeing a `PreviewService` that still caches an image a use-after-free, in the app as well as in the tests. Fix: `deinit { cache.delegate = nil }` in `MemoryCache` (its deinit runs before any stored property is destroyed). | Correctness; app code under a "testability only" change |
| C2 | Should fix | `Tests/PhotoCoreTests/PreviewTests.swift:247`, `GainMapHDRTests.swift:507`; counter at `PreviewService.swift:552-557` | The fallback that #274's two checks accept (`kept == nil && memoryDropCount > dropsBefore`) counts every object NSCache lets go of, including what `MemoryCache` removes itself: `removeAll` (the new test asserts `droppedCount == 2` after it, `PreviewTests.swift:283`), the earlier key that `insertFullResolution` removes, and a second insert under the same key (the scratch program showed NSCache calls the delegate when an object is replaced, and again when it is removed). So the check can no longer tell "the cache evicted it under pressure" from "the service threw its own entry away". The old assertion could. | Suppose a regression in `PreviewService.image(for:)` stores the thumbnail and then removes it, say a stray `memory.removeAll()`/`clearMemory()` after `memory.insert` (line 179), or a removal by key. Then `kept == nil`, `memoryDropCount` is 1 and `dropsBefore` is 0, so `serviceGeneratesOnceThenServesFromCache` passes. Before this branch, `!= nil` failed on it. `serviceCachesByHeadroom` misses the same regression in the HDR path. M6 and M6b only cover "never stored", not "stored and then removed". Fix: count only the evictions NSCache makes on its own. For example, `MemoryCache` sets a flag under `lock` around its own `removeObject`/`removeAllObjects`/replacing `setObject`, and the delegate skips those. `memoryCacheCountsWhatItLetsGo` should then assert that `removeAll` is not counted and that a cost-limit eviction is. | Tests: a changed assertion weaker than #274 needs (rule: a loosened check is a finding) |
| C3 | Nit | `Tests/PhotoCoreTests/EditHistoryTests.swift:246, 284` | The 250 ms limit has gone, which is what #259 asks for, and the new check (snapshots made unreadable, list unchanged; M9) guards the main regression more directly. Two loose ends: the test's title still says it "takes a fraction of a frame's budget", and the query-plan assertion left to guard the list's query is empty (`plan.contains("editHistory")` holds for every plan, a full table scan included). The new check also passes if the list query selects the `stack` blobs without decoding them. | A change that drops the `versionId` index, or adds `stack` to the list's `SELECT` without decoding it, passes. Suggest asserting that the plan uses `index_editHistory_on_versionId` (GRDB's name for `.indexed()`), and rewording the title. See also Q1. | Tests |
| C4 | Nit | `Sources/PhotoFixtures/FakeImmichServer.swift:255` | `stopListening()` waits for a `.cancelled` state update. If the listener has already been cancelled (`stop()` was called first, or `stopListening()` runs twice), that state was delivered before the new handler was installed, and the call never returns. The doc says "Call it once", but nothing enforces it, and the fixture is linked into the app for the debug script. | `server.stop(); await server.stopListening()` hangs forever, with no bound. Return at once when `listener.state == .cancelled`, or have `stop()` and `stopListening()` share one cancellation. | Test support robustness |

## Questions

- **Q1 (product manager, edit-history AC15).** The owner accepted AC15 as "a
  structural guarantee plus timing" (edit-history PRD, ruling 6, RI-4). This
  branch removes the timing half: it is still printed but no longer asserted,
  and it was the half that broke under load. Is AC15 now acceptable on the
  structural check alone (with C3's tighter plan check)? I think yes, but the
  ruling is the owner's.
- **Q2 (engineer, not in the inventory).**
  `GPUDemosaicDecodeTests.fallbackOnFailure` (`GPUDemosaicDecodeTests.swift:170-193`)
  reads the unified log (`OSLogStore(scope: .currentProcessIdentifier)`) right
  after the decode logs its fallback. It reads no clock, but it does depend on
  the log daemon having taken the entry by then, which a loaded machine could
  delay. I couldn't make it fail and haven't seen it fail. Is that read
  synchronous with the write? If it isn't known, add it to the inventory as
  "load-dependent, not wall-clock".

## Checked and fine

- **Executor and trait** (`Support/BlockingWork.swift`):
  - `OperationQueue` over the concurrent queue, `maxConcurrentOperationCount =
    activeProcessorCount` (3 on a CI runner). A job holds its place only while
    `runSynchronously` runs, so a test that awaits frees it.
  - Deadlock needs a job that blocks while waiting for another job on the same
    executor. I found none:
    - No `DispatchSemaphore`, `DispatchGroup.wait` or `wait(timeout:)` anywhere
      in `Sources/PhotoCore`.
    - In the 44 moved suites the only blocking waits are Metal
      `waitUntilCompleted` (`DeferredRenderTests`, `RuntimeKernelTests`,
      `StitchableKernelTests`), which wait on the GPU.
    - The task groups in moved suites (`LibRawDecoderTests:368`) suspend the
      parent rather than block it.
    - Unstructured `Task {}` doesn't inherit the preference (SE-0417).
  - No product timer runs in a moved suite (the only `Task.sleep`s in PhotoCore
    are in `Remote/` and `MainActorWait`), so queueing for a slot can't trip a
    product deadline.
  - Memory: the moved suites render at most `width` at a time, as before. The
    suites that already called `offCooperativePool` (`ImageIOFullDecodeTests`,
    the merge suites) used to be unbounded and are now bounded too.
  - Residual: with the pool now free, total concurrent work can reach twice the
    core count (3 + 3 on CI). The full run here is fine; CI is the first check
    on a 3-core, 7 GB runner.
  - The trait is recursive. It scopes test cases only (`testCase != nil`), and
    `BlockingWorkTests` shows it covers plain and parameterized tests (M13,
    M14). Actor-isolated code still runs on its actor.
- **Work lane tests:**
  - `requestCount` and `waiterCount(forKey:)` are read on the lane's actor.
  - `run` increments `counter` and joins, starts or queues in the same actor
    turn, with no suspension in between. This compiles only because
    `withTaskCancellationHandler` and `withCheckedThrowingContinuation` inherit
    the actor's isolation, so "once `requestCount` says it arrived, its effect
    is there" holds by structure.
  - Every remaining wait is a `Task.yield` loop on state or a gate.
  - The new `try Task.checkCancellation()` in `aJobKeepsRunningWhileOtherWaitersRemain`
    makes the test stronger (M3).
- **Importer cancellation:**
  - `hashingConcurrency: 2`, `chunkSize: 8`: calls 1 to 12 hash, 13 and 14
    hold until cancelled, and nothing else is started while they are held.
    `hashFiles` adds a task only after a result arrives, and the group rethrows
    the first `CancellationError`.
  - `progressSeen > 0` means chunk 1 was committed.
  - So `count == 8` and `hashed == 14` hold exactly. Both are stronger than the
    old range checks.
- **`LiveRegionRendererTests.compare`:** checked the vDSP algebra.
  - `vsub(B,A)` is A−B, so the difference is expected − actual.
  - `vindex` reads the tolerance for each whole value.
  - `vlim` at 0.5 gives ±1 for over and not over on integer differences, and
    `over = (Σ + width) / 2`.
  - Sums are exact below 2^24, which the precondition holds. The listing pass
    keeps the old row, column, channel order.
  - Every value is still compared.
- **Remote and fixture changes:**
  - The `RemoteSessionTests.returns` bound going from 10 s to 60 s is only a
    hang guard.
  - `break` after a hung round.
  - `RemoteCheckTests` waits for the listener's `.cancelled` instead of sleeping
    100 ms.
- **Inventory:** I grepped `Tests/` and `Sources/PhotoFixtures` for sleeps,
  clocks, `Date()`, deadlines, timeouts, `asyncAfter` and polling loops (198
  hits). Every load-relevant one is in `status.md`'s inventory or harmless
  (fixed dates, file dates set in the future, printed timings). The one item
  outside the inventory is Q2.
- **Moved suites:** each diff is the trait word only; no body or assertion
  changed.
- `WorkLane` and `PreviewService.memoryDropCount` additions are internal and read-only.
- No golden, tolerance, migration, pipeline version or UI string touched.
  Nothing for `Localizable.xcstrings`, branding or dependencies.

## Determinism

The engineer's claims rest on structure (`status.md`, Determinism) plus run
counts: 200 unloaded and 100 on a one-thread pool for the fast set, 20 and 10
for the slow set, six full runs. I checked the structural arguments for the work
lane, importer, edit history, unreachable check and moved suites (above), and
they hold. The #274 argument depends on NSCache telling its delegate about
pressure evictions. That isn't observed here; it rests on Apple's documentation
and the cost-limit case, as `status.md` says. My own runs, all on this branch at
af997fa, M4 Pro:

- Full `swift test`: 1 run, passed (104.2 s, no `dropped` line).
- Fast set (`WorkLaneTests`, importer cancellation, `memoryCacheCountsWhatItLetsGo`,
  `BlockingWorkTests`, `RemoteCheckTests`) on a one-thread pool
  (`LIBDISPATCH_COOPERATIVE_POOL_STRICT=1`): 60 of 60 passed. Together with the
  engineer's 500, that bounds a per-run flake rate near 0.5% (95%). Mine alone
  bound it at 5%.
- Slow set (`serviceGeneratesOnceThenServesFromCache`, `serviceCachesByHeadroom`,
  `RemoteSessionTests`, `longHistoryReads`) on a one-thread pool: 12 of 12
  passed (about 2.5 s each). This adds little to the engineer's 50; it is a check
  that the set still runs, not a bound.
- Full `swift test` on a one-thread pool: 1 run, passed (1,675 tests, 105.4 s,
  no `dropped` line). That is the same time as the unrestricted run, because the
  heavy suites no longer need the pool. Before the fix, `status.md` E3 records
  238 s here.

## Follow-up

### Second pass (2026-11-28)

Reviewed: 1c4a322..87ce725 (six commits, all signed `G`): `f40356f`,
`b06d4bd`, `d80dc50`, `7a76e46`, `223891a` and the docs commit `87ce725`.
Build and tests at 87ce725: `swift build --build-tests` clean; full `swift test`
1,678 tests in 229 suites passed in 103.9 s, no `dropped` line; the CI toolchain
build (`.build-xcode26.3`) "Build complete!" (the sources are the ones the
engineer built at `223891a`; `87ce725` is docs only).

**Verdict:** ready for QA. C1 to C4 are fixed, and Q2 is answered with a
re-read. One new Nit (C5) is in a test comment and the bracket it describes,
and it doesn't block. Q1 is still with the owner.

| # | Result | Commit | Notes |
|---|---|---|---|
| C1 | **Fixed** | `f40356f` | `MemoryCache.deinit` sets `cache.delegate = nil`. A deinit body runs before the stored properties are released, so declaration order no longer matters. `freeingACacheThatHoldsEntriesIsSafe` frees 100 caches that hold entries. On its own it can't fail with today's order. It guards the reorder: the engineer's M19 crashes and M19-control passes, which matches the scratch program I ran on the first pass. |
| C2 | **Fixed** | `f40356f`, `223891a` | Checked: (1) Every NSCache mutation goes through `MemoryCache`, and each one now runs under `lock`: `insert`, `insertFullResolution`, `removeAll` and the private `set`. So at most one mark is held at a time. (2) A mark lives only inside a synchronous call on one thread (no `await` inside), so `pthread_self` identifies it. (3) An eviction on any other thread is counted. That covers memory pressure, which can't run on a thread already inside an NSCache call of ours. (4) `.only(replaced)` keeps the replaced box alive (`withExtendedLifetime`), so its `ObjectIdentifier` can't be reused while the mark is held. A cost-limit eviction inside that same insert is still counted. My probe of the counter's rule against a real NSCache (`swiftc -O`): 20 entries at 64 against a limit of 200 leave k17 to k19. Replacing k19 with a 128-cost box counts 18 for 18 missing, so the replaced box was not counted. (5) Lock order: `MemoryCache.lock` comes before NSCache's internal lock, which comes before `mark`. `mark` is never held across a call out, so there is no cycle. `image(forKey:)` still takes no lock, so the main actor's `memoryCachedImage` never waits on it. `insertIntoMemory` and `insert` now wait for a concurrent insert, but only for one `setObject`. `insertFullResolution` already held the lock that long. (6) The engineer's M15 is the regression I described (`removeAll` right after `insert` in `image(for:)`). It now fails `serviceGeneratesOnceThenServesFromCache`, and M15-old passes it, so the check is again as strict as before this branch. Residual, not a finding: a removal by key marks `.everything` on its thread, so if NSCache ever made a pressure eviction inline inside that `removeObject`, it would be skipped. Nothing observed or documented suggests NSCache does that. |
| C3 | **Fixed** | `b06d4bd` | The title no longer claims a time. The test now checks the statement the list really runs (`Catalog.editHistoryListSQL`, the same SQL). Its columns are exactly `id, label, createdAt`, and its plan is exactly one `SEARCH editHistory USING INDEX editHistory_on_versionId (versionId=?)`. That one string also shows there is no temp B-tree sort and no other table. The index name matches `.indexed()` on `versionId` in `CatalogSchema.addEditHistory`. Matching the plan text ties the test to SQLite's planner output format. That format has been "SEARCH <table>" since SQLite 3.36, older than macOS 15's SQLite, so this is acceptable. |
| C4 | **Fixed** | `d80dc50` | One `stateUpdateHandler`, installed once after `.ready`, records `.cancelled` in `ListenerEnd`. It captures `ended`, not `self`, and it also breaks init's handler-to-listener cycle. A waiter checks the record and adds itself under the same mutex, and the record is set before waiters are resumed, so every order of `stop()`, the report and `stopListening()` returns. `stopListeningAfterStop` covers `stop()` followed by two calls, and M21 fails it. |
| Q2 | **Answered** | `7a76e46` | `fallbackLogged` re-reads every 0.1 s until the line appears, bounded at 60 s, and the bound only turns a missing line into a failure. Its only caller expects `true`, so the re-read can't hide a negative check. The suite is `.offCooperativePool`, so `Thread.sleep` blocks a slot of the bounded executor and not the pool, and only while the line is still absent. It is a poll for an event that has no notification, not a timing assertion, so it is acceptable under the no-sleeps rule. |
| Q1 | **Open** (owner) | | Not changed and not ruled on here. `status.md` records that the timing is still printed and not asserted. |

New finding:

| # | Severity | Where | Finding | Failure | Rule |
|---|---|---|---|---|---|
| C5 | Nit | `Tests/PhotoCoreTests/PreviewTests.swift:295-312` (the cost-limit part of `memoryCacheCountsWhatItLetsGo`) | The comment says reading the count "on both sides" means "an eviction under pressure in between can't make them differ". That protects only the reads. The bracket's lower half, `countedBefore <= missing`, can still fail when a pressure eviction comes before the k19 replace: NSCache drops k19 (counted), and then the replacing insert stores a new k19 that is present, so one counted eviction has no missing key. | Scratch probe (`swiftc -O`, the counter's rule against a real NSCache; the eviction stood in for by an unmarked removal on another thread, which is counted exactly as a pressure eviction is). Without it: `countedBefore 18 missing 18`, the bracket holds. With k19 dropped before the replace: `countedBefore 19 missing 18`, so the bracket fails. The window is as short as the `droppedCount == 0` exposure that `status.md` accepts (sub-millisecond, and only under real pressure, which this Mac's full runs have produced: E3's first run). So it is a Nit, not a flake I saw. Fix options: count `missing` over k0 to k18 only and compare k19 separately, or loosen nothing and correct the comment to name the one key that can fall outside the bracket. | Tests (determinism claim in a comment) |

Determinism, my runs at 87ce725 on the M4 Pro:
- Full `swift test`: 1 run, passed.
- Fast set (`memoryCacheCountsWhatItLetsGo`, `memoryCacheSkipsOnlyItsOwnRemovals`, `freeingACacheThatHoldsEntriesIsSafe`, `stopListeningAfterStop`, `RemoteCheckTests`) on a one-thread pool (`LIBDISPATCH_COOPERATIVE_POOL_STRICT=1`): 40 of 40 passed. Together with the engineer's 150, that bounds a per-run flake rate near 1.6% (95%). Mine alone bound it at about 7.5%.
- Slow set (`longHistoryReads`, `serviceGeneratesOnceThenServesFromCache`, `serviceCachesByHeadroom`, `fallbackOnFailure`) on a one-thread pool: 8 of 8 passed. That only shows the set runs; it bounds nothing useful.

The structural arguments in `status.md` (Determinism, for the new tests) hold,
apart from C5's comment.
