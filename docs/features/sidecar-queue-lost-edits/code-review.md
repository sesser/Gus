# Sidecar queue loses edits: code review

Owner: code-reviewer. Date: 2026-12-14. Step 4 of `docs/WORKFLOW.md`.
Reviewed: `bug/sidecar-queue-lost-edits`, 047982f..1e26b59 (one commit).
Build and tests: `swift build --build-tests` clean; `swift test --filter SidecarSyncTests` 17 of 17 passed;
`SidecarSyncTests|LibraryRemovalTests|CopyImportTests|HDRMergeJobTests|VirtualCopiesTests` 102 tests in 10 suites passed.

## Verdict

Not ready yet, but close. Both faults in the issue are fixed, the tests show it, and the extra changes are in
scope. One case is still open (C1). `resolve` puts a master whose sidecar it could not write back on the queue.
If a queue run that read the same master is still in flight, that run takes the master off the queue
afterwards, and the owed write is lost. I reproduced this with the branch's own test seam. The fix is a few lines.

## Findings

| # | Severity | Where | Finding | Failure | Rule |
|---|----------|-------|---------|---------|------|
| C1 | Should fix | `Sources/PhotoCore/Sidecars/SidecarSync.swift:107-114`, with `:384-388` | `processQueue` puts a master in `synced` even when `sync` returned at once because the master is waiting for review (`status == .changedOnDisk`). The conditional dequeue checks only the library's values. Keep Library does not change those values, so it cannot see that `resolve` has meanwhile made the master "owed". `queueSidecarWork` is `INSERT OR IGNORE` on a row that is still there, so it adds nothing, and the run's dequeue then deletes that row. | Steps: a photo is flagged (another app set its sidecar's rating to 4; the library has 1). The person edits it (caption "Edited"), which queues it. A queue run reads it and its batch carries on writing other files. The person clicks Keep Library on it while the folder is read-only, or after its volume went offline (so `resolve` gets mounted `[]`). Result: `resolve` records baseline = disk and leaves the master "owed", then the run dequeues it. Once the folder is writable or the volume is back, no run writes it: the sidecar keeps the other app's rating 4 and never gets the caption. Reproduced in a scratch copy (not committed): the hook from `setAfterQueuedSync` calls `sync.resolve(diskChanges, .keepLibrary, mountedVolumes: [])`, or `library.mounted` after a `chmod 0555`. After that run, `hasQueuedSidecarWork()` is false. A second run leaves `a.xmp` at rating 4 with no caption. Both variants fail with 3 issues each. Suggested fix, tried in the scratch copy: leave masters waiting for review queued and in `skipped` instead of `synced`, i.e. `if target.sync?.status == .changedOnDisk \|\| result.changedOnDisk > 0 { skipped.insert(...) }` before the `failed` check. `resolve` already settles them through the conditional dequeue, or keeps them queued when it owes a write. With that change, both reproductions and the `SidecarSyncTests`, `LibraryRemovalTests` and `VirtualCopiesTests` suites pass (69 tests). It also reverses the "Questions checked: `.changedOnDisk` masters" reasoning in `status.md`. The cost is one skipped row per flagged and edited master per run. The gain is that the review owns those masters' queue rows. Add the reproduction as a test. | Issue #391 expected behavior (a master is taken off the queue only when nothing is owed); CLAUDE.md XMP sidecars |
| C2 | Nit | `Tests/PhotoCoreTests/SidecarSyncTests.swift:329, 358, 452` | If the "skip a failed master for the rest of the run" behavior regresses, `aFailedWriteIsRetriedOnTheNextRun`, `anUnreadableSidecarIsRetried` and `aFailedImportSidecarIsRetried` hang the suite instead of failing. `status.md` says so itself. | A regression shows up as a stuck `swift test` or CI job, not as a named failure. Adding `.timeLimit(.minutes(1))` to these tests would make it a failure (the trait is already used at suite level in `HDRVideoTests`). | Testing |
| C3 | Nit | `Sources/PhotoCore/Catalog/SidecarState.swift:109` | The doc comment says "Returns the owners left queued". It actually returns the owners whose values changed. That includes owners that were never on the queue (for example `writeSidecars` masters that are not queued). | No caller uses the value outside tests. Only the comment is wrong. | — |
| C4 | Nit | `docs/features/sidecar-queue-lost-edits/status.md` (Tests, last paragraph) | The text says the old query "reads exactly those four rows". The old form with `limit: 1` and two skipped owners reads `1 + 2 = 3` rows. All three belong to the pairs, so the result is still empty. | Wording only. The test comment is correct. | — |

## Questions

- For the owner (relates to P2 in `status.md`): a queued master whose folder is gone, with the volume still
  mounted, now fails on every run, because `SidecarFiles.write` cannot create the file. This happens when the
  folder was deleted or moved in Finder. The master stays queued and the warning "Could not write 1 sidecar
  files." appears on every run, triggered by any edit to any photo, until the photo is removed or relinked.
  Before this branch it warned once and gave up. That follows the ruling (warn once per run that has
  failures), but the person cannot fix it the way they can fix a read-only folder. Should a missing master
  wait silently, as an offline one does, instead of counting as a failure?

## Checked and fine

- **Conditional dequeue** (`dequeueSidecarWork(synced:)`). The comparison and the delete happen in one
  `database.write`. It uses `sameAs`, the same comparison `sync` uses. It compares two catalog reads made by
  the same function (`Catalog.sidecarValues`), not a value written to a file and read back. A difference in
  XMP normalisation therefore cannot keep a master queued, and `processQueue` cannot loop on one. `sync`
  writes only `metadataSync`, and no trigger watches that table, so a run never queues its own work again.
- **Termination.** Each pass either takes each owner off the queue or puts it in `skipped`. The only
  exception is an owner whose library values changed during the pass. A master that fails permanently is
  tried once per run. `scheduleSidecarSync` repeats a run only when `sidecarSyncPending` is set. No loop.
- **Pause.** The pause still stops the run before the next file. What was synced before the pause goes
  through the conditional dequeue. The rest stays queued.
- **Pairs.** The owner is the RAW, and the queue row may be the JPEG's. The paging query maps rows to owners
  before excluding them. The delete removes the owner's row and its companions' rows (`imagePair` with
  `rawImageId` in the owners), so both rows go. Pair writes reach the RAW's values, so comparing the owner's
  values matches what the sync writes.
- **`queuedSidecarOwners(limit:excluding:)`.** Keyset paging (`imageId > last`) always moves forward and stops
  on an empty page. A pair split across pages is merged by the set. The cost per pass is the same as the old
  `limit + skipped.count` form. It is in scope: skipping failed masters (fault 2) makes the starvation
  reachable, for example a read-only card holding more than 256 RAW+JPEG pairs.
- **`resolve` with baseline = `change.disk` before an owed write.** I traced the queue's next `sync` for each
  state of the file:
  - File unchanged since the flag: `disk == nil`, the library differs from the baseline, so the queue writes
    with `previous: change.disk`. This is the same write `resolve` makes.
  - Only the file's date changed (same digest): the record is updated, then the same write.
  - Re-saved with the same values: `disk.sameAs(baseline)`, then the same write.
  - Changed again by another app: it differs from both the library and the baseline, so it is flagged and not
    overwritten.
  - File gone: the no-sidecar branch writes a new one.

  No case leads to a false "changed on disk", an overwrite of another app's change, or no write. A failed
  write in `resolve` goes through `markFailed` on the updated record (baseline = disk), so the queue repairs
  it the same way. `useFile` (`mustWrite` false) behaves as before.
- **`writeSidecars(forImages:)`.** A forced write that fails leaves a `markFailed` record with an empty
  baseline, so the queue's sync writes the library's values, as the forced write would have. Masters on
  volumes that are not mounted are no longer dequeued (every caller passes the import's own volume). Masters
  that are gone are dequeued unconditionally.
- **Swift 6 seam.** `afterQueuedSync` is actor state set through an actor method, and the closure is
  `@Sendable`. Awaiting it lets other work on the actor run in between, which is what the tests need. It is
  `internal`, so only `@testable` code can set it. In production it is nil: an optional call, no suspension.
- **Tests fail without the fix.** For the five tests that compile at `047982f`, the engineer reports a failing
  run there (14 issues, all in those five tests). I checked each against the old code: the unconditional
  dequeue explains every failing expectation named in `status.md`. The other two tests call the new API
  directly.
- **Determinism claim.** It is structural, and it holds. `aChangeMadeDuringARunIsWritten` changes the library
  from the seam, which `processQueue` awaits inline between `sync` and the dequeue. The hook fires once
  (`Once` actor), and the in-memory catalog and temporary folder belong to that test alone. The other tests
  make sequential calls with nothing running concurrently. No run count is needed. Like the existing
  `offlineMastersWaitAndReadOnlyFoldersFail`, the `chmod` tests assume a non-root user.
- **Scope of the extras.** `resolve` and `writeSidecars` had the same two faults, and `status.md` documents
  each change. The offline Keep Library fix keeps the promise already made in `resolve`'s doc comment, uses
  the same mechanism, and has a test that fails at `047982f`. Nothing unrelated was added.
- No migration, trigger, render, string, UI or dependency change. Originals are untouched.

## Not filed

- `dequeueSidecarWork(synced:)` holds the write lock for about four queries per owner. `writeSidecars` calls
  it once with all owners of an import. For a few thousand imported photos with preset metadata, that is a
  write transaction of a fraction of a second, once at the end of the import. Acceptable.
- A crash between `resolve`'s `saveSync` (baseline = disk, status in step) and `queueSidecarWork(owed)` leaves
  the owed write recorded but not queued. The window is one actor turn and the old code had the same kind of
  window. Not worth reordering for.

## Proposed follow-up

Folded together with the engineer's "Not filed" item about stale `DiskChange.library`. It clears the bar: lost
or wrong sidecar and catalog data.

- **Title:** Changed on Disk review applies the values loaded with the list, not the current ones
- **Type:** Bug
- **Body:** `SidecarSync.resolve` acts on the `DiskChange` that the review loaded. There are two problems.
  (1) Library side: a per-field resolution writes the library values from load time back into the catalog for
  the fields it keeps, which undoes a change made since. (2) File side: Keep Library and per-field resolutions
  write the sidecar (`SidecarFiles.write`, which sets every field) without checking that the file is still
  the one that was flagged. A second edit by another app between the listing and the click is overwritten with
  no new review. In both cases `resolve` should re-read the current values and file state, and flag again (or
  merge only the fields being decided) when they moved. Slug: `disk-review-stale-values`.
- **Reason:** sidecar data from another app can be overwritten without review, and per-field resolution can
  revert a library edit. Both are in the XMP sidecar risk area. Both are older than this branch.

## Follow-up

### Second pass

Reviewed `6e0d17b` (a19582e..6e0d17b, one commit). Build and tests: `swift test --filter SidecarSyncTests`:
19 of 19 passed. The commit touches only `SidecarSync.processQueue` (condition and doc comment), the doc comment in
`SidecarState.swift`, `SidecarSyncTests.swift` (two new tests, three `.timeLimit` traits) and `status.md`. Nothing
outside C1-C4 changed.

**Verdict:** ready for qa-tester. C1, C3 and C4 are fixed. C2 is fixed except for one test it missed, which I
file as a new nit (C5). Nothing else is new.

| # | Result | Commit | Notes |
|---|--------|--------|-------|
| C1 | Fixed | `6e0d17b` | Checked independently, not from `status.md`. See below. |
| C2 | Fixed, one test missed (see C5) | `6e0d17b` | `.timeLimit(.minutes(1))` is on `SidecarSyncTests.swift:328, 357, 499`. I simulated the regression in a scratch copy: a failed master is neither skipped nor dequeued, so the run spins. The tests at `:328` and `:357` then fail by name: "Time limit was exceeded: 60.000 seconds", 18 tests, 2 issues, 64 s. Cancellation ends the loop through `Task.checkCancellation()` at the top of each pass, as `status.md` says. Two problems remain. `aFailedImportSidecarIsRetried` (`:499`) cannot spin: its folder is writable again before `processQueue`, and it passed under the regression. Its limit is harmless. The test that does spin is the pre-existing `offlineMastersWaitAndReadOnlyFoldersFail` (`:279`), which has no limit. It hung the suite for over 9 minutes until I killed it. |
| C3 | Fixed | `6e0d17b` | `SidecarState.swift:109-110` now says what the function returns. |
| C4 | Fixed | `6e0d17b` | `status.md` says `1 + 2 = 3` rows. |

New on this pass:

| # | Severity | Where | Finding | Failure | Rule |
|---|----------|-------|---------|---------|------|
| C5 | Nit | `Tests/PhotoCoreTests/SidecarSyncTests.swift:279`; `status.md` (Tests, the C2 paragraph) | The test that spins if failed masters stop being skipped is `offlineMastersWaitAndReadOnlyFoldersFail`, not `aFailedImportSidecarIsRetried`. The first has no time limit. The second's limit can never fire. | Same regression as above: `swift test --filter SidecarSyncTests` hangs in `offlineMastersWaitAndReadOnlyFoldersFail` (sampled spinning in `processQueue` → `sidecarTargets`, `SidecarSync.swift:99`) instead of failing by name. Fix: add `.timeLimit(.minutes(1))` to `:279`, and in `status.md` name it instead of `aFailedImportSidecarIsRetried` (or alongside it). | Testing (C2) |

**C1 in detail** (`Sources/PhotoCore/Sidecars/SidecarSync.swift:111-117`):

- **Condition.** A master is skipped when `target.sync?.status == .changedOnDisk` (the record as read for this
  pass) or when its own `sync` just flagged it (`result.changedOnDisk > 0`). Either way it goes into `skipped` and
  not into `synced`, so the run never deletes its queue row. A stale read is still safe in both directions:
  - `resolve` ran between `sidecarTargets` and `sync`: the run still sees `.changedOnDisk` and skips the master.
    `resolve` has already settled the master or kept it queued.
  - The master was in step when read and is flagged by this sync: `result.changedOnDisk > 0`, so it is skipped.
- **Every `resolve` path** (`:333-395`) either takes the master off the queue or leaves it there with status
  `.inStep`, so a later run handles it:
  - Gone from the catalog: unconditional dequeue.
  - Settled (`useFile`, `.embedded` source, a written Keep Library or field choice): conditional dequeue. If the
    library changed after the review loaded its values, the master stays queued, now in step, and the next run
    syncs it.
  - Owed (offline, folder gone, or a failed write): the row stays (`INSERT OR IGNORE`). The record is in step with
    baseline = disk, so the next run writes it, or marks it failed and keeps it queued.
  - Removing the photo deletes its queue row (`LibraryRemoval.swift:187`).
  - Nothing else in `Sources` sets a `.changedOnDisk` record back to in step: `sync` returns early for it and
    `checkMaster` only flags. Pairing deletes a companion's `metadataSync` row (`Catalog.swift:337`,
    `MergedMasters.swift:76`). That row is not the owner's, so it cannot leave an owner stuck.
- **No loop, no starvation.** Each pass, a flagged master nobody settles costs one target read and one `sync`
  that returns at once, with no file I/O and an empty report: no warning and no `refreshDiskChanges`. After that
  pass it is in `skipped`. `queuedSidecarOwners(excluding:)` uses keyset paging (`imageId > last`) and drops
  excluded owners after mapping rows to owners, so flagged rows ahead in the queue cannot hide later ones, and a
  pass with nothing left breaks the loop. Each pass re-reads the queue from the start, so F flagged rows cost
  about F²/256 row reads per run in total: roughly 100k cheap reads for 5,000 flagged and edited photos.
  Acceptable.
- **App side.** No code under `Sources/PhotoApp` reads `hasQueuedSidecarWork` (only tests do), and neither
  the quit guard nor any status UI looks at the queue. `scheduleSidecarSync` (`SidecarActions.swift:12-41`)
  repeats only while `sidecarSyncPending` is set, and only `scheduleSidecarSync` calls set it, not the queue's
  contents. A queue that never empties therefore causes no extra runs and nothing shows as pending. Each run
  that edits schedule anyway carries the skip.
- **The tests fail without the fix, for the right reason.** I put the C1 fix back to the old `if result.failed > 0` in a
  scratch export of `6e0d17b` and ran `swift test --filter SidecarSyncTests`. Result: 19 tests, 6 issues, 3 in
  each new test:
  - `hasQueuedSidecarWork()` is false after the run (`:488`). The run dequeued the owed row.
  - The second run leaves `a.xmp` at rating 4 (`:493`).
  - The second run writes no caption (`:494`).

  All other tests passed. With the fix, all 19 pass. Determinism: the argument is structural, and the evidence
  holds. The `resolve` happens inside the `afterQueuedSync` hook, which `processQueue` awaits inline between
  `sync` and the dequeue. It fires once (`Once`), on a temporary library owned by the test.

Remaining: C5 (Nit), which the engineer fixes or drops and which does not block QA. The owner's question from the first pass (a queued master whose folder is gone warns on every
run) is still open in `status.md` and does not block QA.

### Third pass

Reviewed `c9b9dab` only (`89bc29d..c9b9dab`; not rebuilt: the diff is one test trait and `status.md`). C5: Fixed in
`c9b9dab`. `offlineMastersWaitAndReadOnlyFoldersFail` (`SidecarSyncTests.swift:279`) now carries `.timeLimit(.minutes(1))`.
`status.md` names it as a test that would spin and says that `aFailedImportSidecarIsRetried`'s limit is only a guard,
because its folder is writable again before `processQueue` (`:521-523`). Nothing else changed. No findings open.
The owner's question (a queued master whose folder is gone warns on every run) is still open and does not block QA.
