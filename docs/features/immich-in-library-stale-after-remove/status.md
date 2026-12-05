Issue: #325 · Complexity: Routine

# Import from Immich: a removed photo stays In Library until relaunch: status

Owner: swift-macos-engineer. Bug fix, branch `bug/immich-in-library-stale-after-remove`, from `develop` at `750e74d`.

**Status: Done** (review fixes C1 and C2 made, see Review fixes). Next step: code-reviewer's second pass, then qa-tester (the designer only if the owner wants the in-place update looked at: no layout, copy or string changed).

States: Not started · In progress · Done · Blocked · Deferred.

## Bug

**Steps to reproduce.**
1. Open the import window, choose a server, import a photo from it (it is marked **In Library**).
2. Remove that photo from the library (File ▸ Remove from Library…), with the import window open or closed.
3. Look at the server in the import window again (same launch), or press Rescan.

**Expected.** The photo is no longer In Library and can be checked and imported again.

**Actual.** It stays In Library. Rescan does not clear it. Only choosing the server again (a new `ServerBrowse`) or relaunching does.

**Root cause (confirmed, and the issue's suspicion was right).** The catalog is correct: `remoteLink.versionId` and `remotePublication.versionId` both
`ON DELETE CASCADE`, so `Catalog.removePhotos` takes the rows with the version (the existing test
`PublishJobTests.records` already asserts the publication half; `RemoteLibraryMarksTests.removalDropsMarks` asserts both).
The stale state is only in `ServerBrowse`: `linked` and `published` were in-memory sets that `loadPage` only ever
`formUnion`ed, and nothing re-read them when photos were removed. `ServerBrowse` lives as long as the server stays the
source (it survives closing the import window), so Rescan, which reloads the pages through the same `loadPage`, kept the
old marks too (the sets were never cleared). Nothing else is stale: the importer decides "already imported" from the
catalog (`insertRemoteMaster` checks `remoteLink`), so only the marks and the unchecked state were wrong.

Other paths that delete a version or image (all of `Sources/`: `DELETE FROM image` is only in `LibraryRemoval.removeImages`;
`DELETE FROM version` only in `Copies.deleteCopies`):
- Remove from Library and Remove Project from Library (`removePhotos`, `removeProject`): both end in
  `LibraryModel.removalDidFinish`. Fixed there.
- Undo of Duplicate (`removeCopies`): a copy that was published since is removed with its record. Fixed there too.
- Undo of Merge to HDR (`removeMergedMaster`): the merged master is a new file with no link or record *at merge time*,
  but a merged photo can be published afterwards, and Undo then deletes its image and, by cascade, its record. Fixed
  there too (code review C1; the first version of this note dismissed the path wrongly).
- Undo of a removal: there is none (removal clears the undo stack and the guide says it cannot be undone), so "undo puts
  the mark back" can't happen; a restored photo has no link row either. Redo of Duplicate restores a copy without its
  publish record, as before; a copy then correctly shows no mark.

**Spec point (answered by the spec; no Requirements issue).** The issue cites "R20 of #271", but R20 of #271 is failure
handling. The mark comes from publishing's R20 (#28): "The Import window shows assets the app published to that server as
In Library". The answer to the question is #28 **R17**: "Records survive removing the server (and apply when it is added
again at the same address); **removing a photo from the library removes its records**." `docs/SCOPE.md` (publishing entry)
says the same: records "go with a photo removed from the library", and the schema comment on `addPublishing`. So a published
photo whose version is removed stops showing In Library, exactly like an imported one. What outlives a removal is the
record across removing the *server* (R17, R22), not across removing the photo; the issue's parenthetical had that backwards.

**Fix.**
- `Sources/PhotoCore/Remote/RemoteLibraryMarks.swift` (new): `RemoteLibraryMarks` (the two sets, `isInLibrary`, and
  `replace(among:with:)`, which takes a catalog reading as the answer for the ids it asked about and so can drop a mark) and
  `Catalog.remoteLibraryMarks(provider:address:among:)`, one read transaction for links and records. Lives in PhotoCore
  because PhotoUI has no test target.
- `ServerBrowse` (`Sources/PhotoUI/Import/ServerSource.swift`) holds `marks`; `linked` and `published` stay as read-only
  accessors for `ImportGrid`. `loadPage` replaces the page's marks instead of adding to them.
- `CardImportModel.libraryMarksChanged()` replaces `publishedRecordsChanged()`: reads the catalog again for the listed
  photos, and updates the grid in place both ways (a photo that stopped being In Library gets its check box, tooltip and
  full opacity back and is not checked; one that became In Library is unchecked, as before). It is called after a
  publish run records (as before), after a removal (`removalDidFinish`, window open or closed), after Undo of Duplicate
  and after Undo of Merge to HDR.
- No request is added: the catalog is the only thing read. If it can't be read the marks stay as they were.
- Reads are ordered (C2, see Review fixes), so an older catalog reading never overrides a newer one.

**Test that fails without the fix.** `PhotoCoreTests` can't reach `ServerBrowse` (PhotoUI has no test target), so the rule
sits in `RemoteLibraryMarks`, tested in `RemoteLibraryMarksTests`. With `replace` made add-only (what the old
`formUnion` did), the run fails:

```
✘ "A read replaces the answers for the ids it asked about…" Expectation failed: second == .init(marked: [], unmarked: ["a"])
✘ … Expectation failed: !marks.isInLibrary("a")
✘ "A photo both imported and published stays In Library while either record remains" Expectation failed: marks.isInLibrary("a") && marks.linked.isEmpty
✘ "Removing photos from the library takes their marks: imported, published and both (#325, issue #28 R17)"
     Expectation failed: changes.unmarked == ["linked", "both"] && changes.marked.isEmpty
     Expectation failed: ids.map(marks.isInLibrary) == [false, true, false, false]
     Expectation failed: marks == Marks()
✘ Test run with 4 tests in 1 suite failed after 0.030 seconds with 7 issues.
```

The end-to-end failing run on the unfixed bundle (the bug as the owner saw it) is under Debug-script results.

## Review fixes

Second round, from `code-review.md` (first pass, 750e74d..667d84e). Out of scope and not touched: Redo of Duplicate and
of Merge to HDR losing publish records (`restoreCopies`, `restoreMergedMaster`), a separate pre-existing bug.

| Finding | Fix | Check |
|---|---|---|
| C1 (Should fix): Undo of Merge to HDR deleted a published merged photo's record without telling the import window | `MergeModel.registerUndo`: `model.cardImport.libraryMarksChanged()` after `removeMergedMaster` returns non-nil (before the "removed" message), as Undo of Duplicate does. The Bug section above now lists the path as fixed | Debug script (below, "C1"): unfixed bundle `marked 1`, `1`, then `0` only after Rescan; fixed `marked 1`, `0`, `0`. `LibraryModel` is in the app target, which `swift test` can't load, so this is the script's check |
| C2 (Nit, fixed): an older catalog reading applied after a newer one wins, now that `replace` can drop marks (two `libraryMarksChanged` tasks, or a page read finishing after a removal) | `RemoteLibraryMarks` numbers its reads: `beginReading()` before the catalog read starts, and `replace(among:with:number:)` ignores a reading for any id a higher-numbered reading has answered already (per id, so a page's older reading still answers the new ids a refresh did not list). `loadPage` and `libraryMarksChanged` take a number on the main actor before their read. `libraryMarksChanged` takes one even with nothing listed yet, and a page whose number is no longer the latest calls `libraryMarksChanged()` after it has landed, so a removal that happened while the page was out is read for the page's photos too (this closes the page race the first version accepted) | `RemoteLibraryMarksTests`: `olderReadingIsDropped`, `publishedPhotoKeepsItsMark`, `olderReadingStandsForOtherIDs`, `laterOrEqualNumbersApply`. With the number check removed (`for id in ids`), `olderReadingIsDropped` and `publishedPhotoKeepsItsMark` fail (4 expectations) |

Why a newer number is always the fresher answer: a change calls `libraryMarksChanged()` after its write has committed,
so a reading numbered after the call sees the change; a later change numbers its own reading. A reading numbered earlier
whose query happens to run later therefore only loses to a reading that has seen at least as much. The tests are pure
value tests (no timing, shared state or pool order), deterministic by structure. The interleaving itself (a read taking
longer than the gap between two triggers) can't be driven by the debug script; the unit tests state it as an order of
`beginReading` and `replace` calls.

**Debug-script results.** Copies of `build/Gus.app` with identifier `me.sesser.gus.debugtest.bug325c1`, ad hoc signed;
scratch `--library-root` copies of a `photobench` library (`generate --jpeg 2 --dng 0 --heic 0 --videos 0 --brackets 1`,
then `import`); no activated launch, no clipboard command. C1 script: `wait 2; sidebar builtin all; search RAW_10; wait 1;
selectall; merge sheet; merge start; import open; wait 2; import server fake start 6; import server fake fault permissions
all; import server add Home fake; wait 2; publish sheet; publish album none; publish stacking off; publish start;
publish wait; import server rescan; wait 2; print items; import server print; undo; wait 2; print items; import server
print; import server rescan; wait 2; import server print; quit`. (`merge start` alone waits for the merge; a following
`merge wait` made the later `undo` find nothing to undo.)

| `marked` | after publishing the merged photo and Rescan | after Undo Merge to HDR (items `RAW_101 RAW_102 RAW_103`) | after Rescan |
|---|---|---|---|
| Without the C1 call | 1 | 1 | 0 |
| With it | 1 | 0 (also `0 of 7 selected`) | 0 |

Regression check on the fixed bundle: import 2 photos, `import close`, remove IMG_0002 (`removephotos; alert press
Remove`), `import open`: `marked 2` then `1`, and `1` after Rescan, as before.

## Baseline and results

- Baseline: `swift build` clean on `750e74d`.
- `swift build`: clean, no warnings, after the change.
- `swift test`: after the review fixes, 1788 tests in 240 suites passed (116 s), no warnings.
- CI toolchain, after the review fixes: `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3` → Build complete (14.43 s).
- `Scripts/build-app.sh` builds (bundle used below).

## Debug-script results (first round)

Copies of `build/Gus.app` with identifier `me.sesser.gus.debugtest.bug325`, re-signed ad hoc, a scratch `--library-root` on
each launch (empty, or a copy of a `photobench` library), the fake server, the in-memory key store. No activated launch, no
clipboard command. `$D` is a scratch folder. Common start `wait 2; import open; wait 2; import server fake start 6; import
server add Home fake; import dest $D; import toggle 0; import toggle 1; import run`; `marked` is from `import server print`.

| Scenario | Unfixed (`750e74d`) | Fixed |
|---|---|---|
| Import 2, window open, `key cmd+a; removephotos; alert press Remove`, then `import grid` | not run on the unfixed bundle | cell 1 (IMG_0002) is an `AXCheckBox` again, `value 0`, tip "IMG_0002.JPG / Edited on the server…", `marked 1` |
| Import 2, `import close`, remove IMG_0002, `import open`, `import server print` | `marked 2` | `marked 1` |
| …then `import server rescan; wait 2` | `marked 2` | `marked 1` |
| …then `import toggle 1; import run` (import it again) | not reachable | `done Imported 1 photo`, `marked 2`, library again holds IMG_0002-1 and IMG_0001 |
| Unfixed: choose the server again (`import server select Home`) | `marked 1` (new `ServerBrowse`) | n/a |
| Library of 4 photos, publish the focused one (`publish sheet; publish album none; publish stacking off; publish start; publish wait`), `import server rescan`, remove it, `import server print`, `import server rescan` | `marked 1`, `1`, `1` | `marked 1`, `0`, `0` |

## Open manual checks

For a person, only if wanted (nothing here is visual beyond what the grid probe printed): with a server open in the
import window, remove an imported photo from the library and look at its tile: the In Library badge and the dimming go,
and the check box is back. The scripted run showed the accessibility role, value and tooltip change, not pixels.

## README

No change. `docs/USER_GUIDE.md` already says a photo imported from or published to the server is marked In Library; it
does not describe removal, and the behavior it describes is unchanged, so it is not edited.

## Out of scope, noticed

- Redo of Duplicate (`restoreCopies`) and of Merge to HDR (`restoreMergedMaster`) restore no `remotePublication` rows. For a copy: it loses its
  records once Undo then Redo. By R17 a removed photo loses its records, so this follows the rule, but Redo bringing the
  copy back without them is a loss. Not touched; a proposed issue is in the report.
