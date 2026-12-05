# Import from Immich: a removed photo stays In Library: code review

Owner: code-reviewer. Date: 2026-12-02. Step 4 of `docs/WORKFLOW.md` (bug fix, issue #325).
Reviewed: `bug/immich-in-library-stale-after-remove`, 750e74d..667d84e (one commit).
Build and tests: `swift build` clean; full `swift test` passed, 1784 tests in 240 suites (113 s).

## Verdict

Second pass (835d2c4): ready for QA. C1 and C2 are fixed, and the fix commit adds no new finding; see Follow-up.

First pass:
Not ready yet: the fix is correct for the paths it covers, but it misses one more path that removes a
published photo, Undo of Merge to HDR (C1), which leaves the same stale In Library mark the issue
reports. That is a one-line call like the one added for Undo of Duplicate. C2 is an optional
hardening of the race the engineer accepted.

## Findings

| # | Severity | Where | Finding | Failure | Rule |
|---|----------|-------|---------|---------|------|
| C1 | Should fix | `Sources/PhotoApp/Model/MergeModel.swift:501` | Undo of Merge to HDR removes the merged master (`removeMergedMaster` → `removeImages` → `DELETE FROM image`, and `version.imageId` and `remotePublication.versionId` both cascade), so a merged photo published since loses its record. Nothing tells the import window. The Bug section dismisses this path because "the merged master is a new file with no link or record". That is true at merge time, but not after the person publishes it. The Duplicate path got the call for exactly this case ("a copy published since"). | Merge to HDR, publish the merged photo to server S, choose S in the import window (the new asset shows In Library), then Edit ▸ Undo Merge to HDR. The record is gone from the catalog, but the tile keeps its In Library badge, stays dimmed and can't be checked until you choose the server again or relaunch. Rescan clears it because pages re-read the catalog. This is #325 by another path. Fix: call `model.cardImport.libraryMarksChanged()` after `removeMergedMaster` returns non-nil, as in `DuplicateActions.swift:102`. | Correctness; Bug section ("Other paths that delete a version or image") |
| C2 | Nit | `Sources/PhotoUI/Import/ServerSource.swift:340-348`, `:565-575` | The race the engineer accepted is wider than the page case. Any catalog reading of the marks that is applied after a newer one wins, because `replace` can now take a mark away. Before this change, a reading could only add marks. Two `libraryMarksChanged` tasks (one per publish record, one per removal) and a page read each take a snapshot off the main actor and apply it later, with nothing ordering the applies. The failure in the new direction is a photo that is really published showing as not In Library: a reading from before its record, finishing after a later reading, takes the mark away. It can then be checked and imported again as a second copy. The importer refuses only linked photos, not published ones. It needs one read to take longer than the gap between two triggers (seconds between uploads), so it is unlikely in practice; Rescan corrects it. | Not reproduced; reasoning trace only. Cheap fix if wanted: a `marksGeneration` counter on `ServerBrowse`. `libraryMarksChanged` bumps it and applies its reading only if it is still current. `loadPage` captures it before its read and calls `libraryMarksChanged()` after applying when it moved. That would also close the page race in the Bug section. | Concurrency (state drifting from the catalog) |

## Questions

None for the designer or product manager. The spec reading is correct. #28 R17 says "removing a photo
from the library removes its records". `docs/SCOPE.md:1196` says records "go with a photo removed from
the library". The schema (`CatalogSchema.addPublishing`) cascades `remotePublication.versionId`. So a
removed published photo stops showing In Library, the same as an imported one. The issue's "R20 of
#271" parenthetical had it backwards: what outlives a removal is a record whose *server* was removed.

## Checked and fine

- `RemoteLibraryMarks.replace(among:with:)`: per id it sets both sets from the reading, leaves ids
  outside `ids` alone, and reports only In Library transitions. Linked → published-only reports no
  change, which is correct for the badge and check box.
- `Catalog.remoteLibraryMarks`: one `database.read`, so both answers come from one snapshot. The SQL
  is the same as `linkedRemoteIDs` and `publishedRemoteIDs` (same filters, 10 000-id chunks, bound
  arguments, no interpolated values). `agreesWithTheSeparateReads` pins this.
- `ServerBrowse.marks`: `linked` and `published` stay as read-only accessors, so `ImportGrid`'s
  `isPublished` tooltip is unchanged. Marks for ids not in a later reload linger in memory, but they
  are replaced the moment that id is listed again, so they never show.
- `loadPage`: `replace` gives the same result as the old `formUnion` on a fresh browse. On Rescan it
  now drops marks, which is the fix. If the catalog can't be read, the page shows no marks, as before.
- `libraryMarksChanged()`: main-actor (`CardImportModel` is `@MainActor`), and its catalog read runs
  off the main actor through GRDB. It rewrites only the shots whose state changed and sets
  `isDuplicate` both ways. The grid's `update` takes the equal-ids, changed-shots branch and refreshes
  visible cells in place, and cells off screen pick up the change when they are configured. A newly
  unmarked photo is not checked; newly marked ones leave the selection. The standalone importer
  (`library` nil) returns at the guard.
- Call sites. Both `PublishModel` calls are a rename of the old behavior. `removalDidFinish` covers
  Remove from Library and Remove Project from Library, after the write and with the window open or
  closed (the model outlives the window). The Duplicate Undo call runs inside the `persist` closure,
  after `removeCopies` has committed.
- Undo and `persist`: the new calls register no undo and write nothing. Each starts a read-only task
  and returns, so the step still records exactly what it changed and stays ordered on the chain. The
  read is not on the chain, which can't matter today: Redo (`restoreCopies`) restores no record, so
  any order gives the same marks.
- Every path that deletes a version or image: `LibraryRemoval` (covered), `Copies.deleteCopies` through
  `removeCopies` (covered), `removeMergedMaster` (C1). Nothing else in `Sources/` deletes them.
- Network: no request is added. `libraryMarksChanged` and the page's marks read only the catalog. The
  `Remote/` file is a value type plus a catalog read.
- The importer's own "already imported" decision is untouched and still catalog-based
  (`RemoteImporter` → `linkedRemoteIDs`).
- No new UI string, persisted name, migration, dependency or brand value.
- Tests. `RemoteLibraryMarksTests` are Swift Testing and deterministic by structure: two are pure value
  tests, and two use their own temporary-directory catalog, with no timing, shared state or pool-order
  dependence. No run count is needed. The engineer's mutation run (add-only `replace`, 7 failures) shows
  they catch the old `formUnion` behavior. The unfixed bundle's debug-script run (`marked 2` after
  remove and Rescan) shows the bug itself. The UI wiring has no unit test, since PhotoUI has no test
  target; QA covers it with the debug script.

## Risk area, Complexity, security review

- Risk area: nominally yes, since the diff adds a call inside an undo step's `persist` closure. In
  substance no: it changes no undo recording, ordering or write, and adds no migration, parser,
  subprocess, file writing or network code. Complexity **Routine** is right.
- `/security-review`: not needed.

## Proposed follow-up (agreed)

The engineer's follow-up is real and predates this branch. `Catalog.restoreCopies`
(`Copies.swift:327`) restores keywords, albums and edit history but not `remotePublication` rows, and
`removeCopies` doesn't save them. So Duplicate, publish the copy, Undo, Redo leaves the copy without
its record. The next publish then won't ask Skip or New Copy for it, and the import window doesn't mark
its asset. `Copies.swift` isn't touched on this branch. The same gap exists for Redo of Merge to HDR:
`restoreMergedMaster` restores no `remotePublication` rows either. One issue can cover both. If it is
fixed, the Redo branches need a `libraryMarksChanged()` call too.

## Follow-up

Second pass, 2026-12-02, on commit 835d2c4 (667d84e..835d2c4). Build and tests: `swift build` clean; full
`swift test` passed, 1788 tests in 240 suites (114 s).

| # | Result | Commit | Note |
|---|--------|--------|------|
| C1 | Fixed | 835d2c4 | `MergeModel.registerUndo` calls `model.cardImport.libraryMarksChanged()` after `removeMergedMaster` has committed and returned non-nil, inside the `persist` closure, as Undo of Duplicate does. It registers no undo and writes nothing, so the step still records exactly what it changed. The engineer's debug-script run shows `marked 1` → `0` on Undo with the call and `1` → `1` without it. The Bug section now lists the path. |
| C2 | Fixed | 835d2c4 | Reads are numbered per id (see below). It also closes the page race the first version accepted. |

### Review of 835d2c4

No new findings.

- **Per-id numbering is correct.** `beginReading()` runs on the main actor in both callers (`ServerBrowse` and `CardImportModel` are `@MainActor`, and both `Task {}` bodies inherit it), before the catalog read is issued. Every caller of `libraryMarksChanged()` calls it after its write has committed: `removalDidFinish`, Undo of Duplicate and of Merge to HDR inside `persist` after the `await`, and `PublishModel`'s `onRecorded` and run end. So a read numbered after a change sees it. A read numbered earlier whose query happens to run later can only lose to one that has seen at least as much. A newer change numbers a read of its own. `replace` skips an id only when a higher number has answered *that id*, so a page's older read still answers the new ids that a refresh never listed (`olderReadingStandsForOtherIDs`). `<=` lets the same number repeat for an id listed twice. Reads that never apply (cancelled page, failed `libraryMarksChanged` read, `self.browse !== browse`) leave no `answeredBy` entry and can't block a later one. A page whose catalog read fails still applies an empty reading under its number, which drops marks for its ids. That is the pre-existing "if it can't be read, none are shown". Any later `libraryMarksChanged` (higher number) overrides it.
- **The page re-trigger can't loop or storm.** It fires only from a page `Task` that landed uncancelled and whose number is no longer the latest. `libraryMarksChanged()` never loads a page or calls itself, so the chain ends there. One page is out at a time (`isLoadingPage`; `reloadPhotos` cancels the previous page, which returns at `guard !Task.isCancelled` before the check). So the worst case is one extra catalog read per page landed. That happens, for example, during a publish run, when every `onRecorded` bumps the number. One harmless spurious re-trigger exists: a cancelled page whose `client.page` returned before the cancel still takes a number. If that lands after the replacing page took its own, the replacing page sees a later number and reads once more.
- **Moving the empty-assets guard below `beginReading()` is right.** A removal while the first page is out (Rescan, or just chose the server) has nothing listed to read. It numbers anyway, so that page reads again once it has landed. Without that, the page's pre-removal reading would stand.
- **Per-id state is bounded.** `answeredBy` gains one `Int` per distinct asset id listed in this `ServerBrowse`. It is never pruned, like the `linked` and `published` sets before it (first pass). But ids are unique per server, so it is bounded by the server's asset count, and it goes when another server is chosen. Rescan and album changes re-list the same ids and overwrite them. That is a few MB for a 100 000-asset server at worst, which is not a finding.
- **`Equatable`.** `RemoteLibraryMarks` now compares `latestReading` and `answeredBy` too. Nothing in `Sources/` compares marks. The one test that did (`marks == Marks()`) now checks the two sets, which is what it meant.
- **Observation.** `marks` is an observed property of the `@Observable` `ServerBrowse`, and `beginReading()` is a mutation, so each read now notifies observers once more than before (at begin as well as at apply). The grid reads `browse.published` and `browse.linked` only in `configure`, from AppKit data-source calls, so I found no visible effect. Noted so it isn't re-checked.
- **Tests.** The four new `RemoteLibraryMarksTests` are pure value tests (no catalog, timing, shared state or pool order), so they are deterministic by structure, and no run count is needed. Without the `where` clause in `replace`, `olderReadingIsDropped` makes `late` non-empty and leaves "a" marked, and `publishedPhotoKeepsItsMark` drops "a". So both fail, as the engineer's mutation run says (4 expectations). The interleaving itself is in app code with no test target. The tests state it as an order of `beginReading` and `replace` calls, which is the right level.
- **Scope.** The Redo gap is still out of scope and untouched. `Catalog.restoreCopies` and `Catalog.restoreMergedMaster` don't restore `remotePublication` rows. Neither is in the diff: `restoreCopies` appears only as an unchanged context line of the `DuplicateActions` hunk, and the `MergeModel` hunk is in the Undo branch only. The proposed follow-up issue stands. If that issue is fixed, both Redo branches need a `libraryMarksChanged()` call too.
- No new UI string, persisted name, migration, dependency, network request, parser or subprocess.
