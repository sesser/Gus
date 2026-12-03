# Import from Immich: a removed photo stays In Library: code review

Owner: code-reviewer. Date: 2026-12-02. Step 4 of `docs/WORKFLOW.md` (bug fix, issue #325).
Reviewed: `bug/immich-in-library-stale-after-remove`, 750e74d..667d84e (one commit).
Build and tests: `swift build` clean; full `swift test` passed, 1784 tests in 240 suites (113 s).

## Verdict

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

(For the second pass.)
