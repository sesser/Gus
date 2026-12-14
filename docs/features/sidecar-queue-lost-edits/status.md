Issue: #391 · Complexity: Hard

# Sidecar queue loses edits: implementation status

Owner: swift-macos-engineer. Bug fix (no PRD or `design.md`,
`docs/WORKFLOW.md` "Bug fixes") for GitHub issue #391, data-integrity items 1
and 2 of the 2026-12-14 code audit. Branch `bug/sidecar-queue-lost-edits`, on
top of `047982f`.

**Status: Done.** Next: code-reviewer (opus: Hard, XMP sidecars are a risk
area), then qa-tester. No design review: nothing on screen changes.

States: Not started · In progress · Done · Blocked · Deferred.

## Bug

**Steps to reproduce** (at `047982f`, sidecar writing on in Settings).

Edit lost during a run:
1. Select many photos (a few hundred, so a run takes a while) and change
   their rating, so a sidecar run starts about 1.5 s later.
2. While that run is writing, re-rate one of the photos in its batch (it
   reads up to 256 masters and their values, writes them one by one, then
   takes the whole batch off the queue).
3. Wait for the runs to finish and read that photo's `.xmp`.

Failure never retried:
1. Make a photo's folder read-only (or fill its disk), or put an unparsable
   `.xmp` beside it.
2. Rate it. Activity shows "Could not write 1 sidecar files."
3. Make the folder writable again (or fix the file), then edit any other
   photo, quit and relaunch, or remount the volume.

**Expected.** The sidecar ends with the last rating. A failed sidecar is
tried again by the next run (next edit, launch, volume mount) and written once
the cause is gone; Activity warns once per run that has failures.

**Actual.** The sidecar keeps the first rating until the next edit to that
photo. The failed sidecar is never written: the photo is off the queue and
nothing reads its `writeFailed` status, so it stays out of step until the
photo is edited again.

**Root cause.** `SidecarSync.processQueue` reads a batch of queued owners and
their values (`Catalog.sidecarTargets`), writes each sidecar across awaits,
then deletes the batch's queue rows unconditionally
(`Catalog.dequeueSidecarWork`). The queue triggers (`CatalogSchema`,
migration "sidecars") insert with `INSERT OR IGNORE` on `sidecarQueue`'s
primary key, so a change made after the batch was read adds no row while the
master is queued; the delete then removes the only row, and with it the
record that the sidecar is behind. Separately, a master whose sync reported a
failure (`markFailed`: unwritable file, unreadable sidecar) went into the same
`done` list as the successes and was deleted from the queue too; its
`writeFailed` status is written but never read, so nothing retried it.

The same two faults were in the other two `dequeueSidecarWork` callers:
`resolve` (Changed on Disk review) and `writeSidecars(forImages:)` (sidecars
for metadata applied at import, copy import, Immich import, HDR merge). See
"Other callers" below.

**Fix** (owner rulings 2026-12-14: no migration, no trigger changes).
- `Catalog.dequeueSidecarWork(synced: [owner: values])` (new,
  `Catalog/SidecarState.swift`): in one `database.write`, re-reads each
  owner's library values (`Catalog.sidecarValues`, the function
  `sidecarTargets` uses) and deletes the owner's and its pair partner's rows
  only when they are `sameAs` the values the run synced, the comparison the
  sync itself makes. Returns the owners left queued. A change can land only
  before that transaction (the owner stays queued) or after it (the row is
  gone, so the trigger inserts a new one). An owner whose image row is gone
  is deleted. The unconditional `dequeueSidecarWork(_:)` stays for owners
  whose master is gone from the catalog.
- `processQueue`: a master whose `sync` reports `failed > 0` goes into the
  run's `skipped` set (as an offline one does) and is not dequeued; every
  other synced master goes through the conditional dequeue. A master the
  library changed during the pass stays queued and the loop's next pass syncs
  it again with the new values.
- `Catalog.queuedSidecarOwners(limit:excluding:)`: the skip set is now
  applied inside the query, paging through the queue until `limit` owners
  outside it are found. The old `limit: 256 + skipped.count` followed by a
  filter counted owners against rows: a skipped RAW+JPEG pair can hold two
  rows, so 256 or more skipped pairs whose rows sort first gave an empty page
  and ended the run with work left. Before this fix only offline masters were
  skipped; failures now are too (a read-only card of pairs), which made that
  reachable in normal use.
- `Catalog.queueSidecarWork(_:)` (new): `INSERT OR IGNORE` of owners, for the
  direct writers (`resolve`, `writeSidecars`) whose master may not be queued
  at all when its write fails or has to wait.
- A test seam, `SidecarSync.setAfterQueuedSync` (internal, nil outside
  tests): awaited after each queued master's sync and before the dequeue.

**Termination.** A pass reads owners outside `skipped`; each one ends the
pass dequeued (synced with unchanged values, or gone), in `skipped` (offline
or failed), or still queued because the catalog changed its values during the
pass. With no outside writes the third set is empty, so each pass strictly
shrinks the queued set outside `skipped`, and the run ends when it is empty
(or on pause or cancellation, as before). It repeats a master only once per
change made to it, which is the point. A permanently failing master is tried
once per run; the app's `scheduleSidecarSync` reruns only when another
request came in during the run (`sidecarSyncPending`), so it causes no
rescheduling loop. `anUnreadableSidecarIsRetried` runs two runs against a
still-broken file and gets one failure from each (without the skip it would
spin and the test would hang).

**Other callers.**
- `resolve` (Changed on Disk: Keep Library, Use File, per field). Both faults
  apply and both are fixed. Settled masters go through the conditional
  dequeue. A master whose write fails, or whose sidecar is owed but cannot be
  written now (volume offline, file gone), is put on the queue, with its
  record's baseline set to the file's values as accepted (`change.disk`), so
  the queue's next sync sees the library differ from the file and writes it
  with `previous: change.disk`, which is what `resolve`'s own write does.
  Before, the offline case recorded the library's values as the baseline and
  dequeued: the doc comment's promise ("get their sidecar written when the
  volume returns") was never kept, since the later sync saw library equal to
  baseline and wrote nothing (`keepingTheLibraryOfflineWritesWhenTheVolumeReturns`
  fails at `047982f`). Masters missing from the catalog are dequeued as
  before.
- `writeSidecars(forImages:)`. Both apply. A master whose forced write fails
  is put on the queue (it is a new master, usually not queued); its
  `markFailed` record has an empty baseline, so the queue's sync writes the
  library's values exactly as the forced write would have. Written masters go
  through the conditional dequeue. Masters on volumes not in
  `mountedVolumes` are no longer dequeued (they were not written); every
  caller passes the import's own, mounted, volume, so in practice nothing
  changes there.

**Questions checked** (from the hand-off).
- *`.changedOnDisk` masters.* `sync` returns early for them and they are
  still dequeued, as before (through the conditional dequeue, so a change
  mid-run makes one more cheap pass, after which they go). Keeping them
  queued until review would make every run carry them in `skipped` for no
  gain: `resolve` takes the library's values when the review is settled
  (`diskChanges` reads them from the catalog; `.keepLibrary` writes them) and
  puts the master on the queue itself if it cannot write.
- *RAW+JPEG pairs.* The owner is the RAW; a queue row may be the JPEG's. The
  run syncs the owner's values (`sidecarValues` of the RAW) and the
  conditional dequeue compares the same function's result for the same owner,
  then deletes both rows. Pair writes (`ImagePairing`) reach both versions, so
  the RAW's values carry a change made through the JPEG (the test checks
  this for a keyword added to the JPEG).
  A change only the JPEG holds would not be written by the sync either, so
  comparing the owner's values is consistent with what is written.
  `pairsAreDequeuedByTheirOwnersValues` queues only the JPEG's row and
  checks both outcomes.
- *Case-only keyword renames.* `sameAs` compares keywords ignoring case, as
  the sync does: a case-only change made mid-run is dequeued, and the sync
  would not have written it either. Consistent with the ruling ("the same
  comparison the sync uses"); see Not filed.

**Tests** (`Tests/PhotoCoreTests/SidecarSyncTests.swift`, "#391").

| Test | Covers | At `047982f` |
| --- | --- | --- |
| `aChangeMadeDuringARunIsWritten` | fault 1 (required) | fails: sidecar rating 2, `written == 1` |
| `aFailedWriteIsRetriedOnTheNextRun` | fault 2, write (required) | fails: queue empty after the failure, retry writes 0 |
| `anUnreadableSidecarIsRetried` | fault 2, read; others not held up; no loop | fails: owner not queued, retry writes 0 |
| `keepingTheLibraryOfflineWritesWhenTheVolumeReturns` | `resolve`, offline | fails: `written == 0`, sidecar keeps the other app's 4 |
| `aFailedImportSidecarIsRetried` | `writeSidecars` failure | fails: not queued, retry writes 0 |
| `pairsAreDequeuedByTheirOwnersValues` | conditional dequeue, pairs | new API (does not compile at `047982f`) |
| `skippedOwnersDoNotStarveTheQueue` | paging past skipped pair rows | new API (does not compile at `047982f`) |

The failing runs: the first five tests were added with the seam before any
fix and run against the unchanged queue logic: `swift test --filter
SidecarSyncTests` gave "Test run with 15 tests in 1 suite failed … with 14
issues", all 14 in those five tests (the expectations named in the table) and
the 10 existing tests passing. With the fix: 17 tests in the suite pass.

`skippedOwnersDoNotStarveTheQueue` checks the query directly with `limit: 1`
and two skipped pairs (four rows ahead of the one other row): the old form,
`limit + skipped.count` rows filtered afterwards, reads exactly those four
rows and returns nothing. A `processQueue` run that shows it needs 256
skipped pairs, too slow for the suite.

**Determinism.** Structural, no timing: `aChangeMadeDuringARunIsWritten`
changes the rating from the seam, which `processQueue` awaits inline between
`sync` and the dequeue, on the same call chain; the catalog write completes
before the run continues, nothing else runs, and the hook fires once (an
actor flag). The other tests are sequential calls on an in-memory catalog and
a private temporary folder, with no concurrent work. Read-only folders are
restored in a `defer`.

No migration, no trigger change, no pipeline bump, no rendering change, no
new string, no UI change.

## Results

- Baseline at `047982f`: `swift build --build-tests` clean.
- `swift build --build-tests`: clean; the one warning shown
  (`VirtualCopiesTests.swift:170`, redundant `#require`) is pre-existing and
  in a file this branch does not touch.
- `swift test --filter SidecarSyncTests`: 17 tests passed. The suites that
  call the sidecar queue or `writeSidecars` (`SidecarSyncTests`,
  `LibraryRemovalTests`, `CopyImportTests`, `HDRMergeJobTests`,
  `VirtualCopiesTests`): 102 tests in 10 suites passed, 3 runs of 3 (not a
  determinism claim; that rests on the structural argument above).
- `swift test`: 2126 tests in 270 suites passed, 1 known issue (in "RAW
  decode settings", not this change's).
- CI toolchain: `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer
  swift build --build-tests --scratch-path .build-xcode26.3`: Build complete,
  no errors; the only warnings are pre-existing, in files this branch does
  not touch (`SmartAlbumTests.swift:165`, `VirtualCopiesTests.swift:170`).
  `/Applications/Xcode_26.3.app` is a symlink to
  `/Applications/Xcode-26.3.0.app`.

## Debug-script checks

None run. The change is in PhotoCore only; the app's wiring
(`SidecarActions.scheduleSidecarSync`, which warns when `report.failed > 0`)
is unchanged, and PhotoCore's tests cover the queue directly.

## For a person

- P1. Rate a photo in a folder made read-only (`chmod a-w`): Activity warns
  "Could not write 1 sidecar files." Make the folder writable, rate any other
  photo: no warning, and the first photo's `.xmp` now holds its rating.
- P2. While the folder is still read-only, each later edit to any photo
  warns again (one warning per run with failures, as ruled). Check that this
  reads as reasonable rather than noisy.

## Open questions

None.

## Not filed

- `resolve` builds its values from the `DiskChange` the inspector loaded,
  which can be older than the catalog (a rating changed after the inspector
  loaded, if no reload followed). For Keep Library that is now caught by the
  conditional dequeue (the master stays queued and the queue writes the newer
  value), but per-field resolution writes the stale values for the fields it
  keeps back into the catalog. Proposed as an issue in the report, not fixed
  here: it touches sidecar and catalog writes (a risk area), and is a
  different fault from #391's.
- Case-only keyword renames never reach sidecars (`sameAs` ignores case).
  Long-standing and by design of the comparison; noted only.

## README

No change to requirements, build commands or layout.
