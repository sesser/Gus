# A failed catalog write leaves the grid and undo stack out of step: code review

Owner: code-reviewer. Date: 2026-12-15. Step 4 of `docs/WORKFLOW.md`.
Reviewed: `bug/persist-failure-rollback`, `2d9ee0f`..`30a62a2` (five commits;
`bc55cda`, the designer's wording review, landed during this pass and is
docs only). Build and tests: `swift build --build-tests` clean (no errors for
`FailedSaveBurst`, `SaveFailureText` or `storedStackUnreadable`: the
indexer's errors were stale); the touched suites 5 of 5 green; full
`swift test` run 1 hung in video export (below), run 2 green (2155 tests,
1 known issue, #346); `Scripts/test-pre-push.sh` all passed;
`Scripts/test-app.sh` 3 of 3 (7 scenarios, 32 s).

## Verdict

Not ready yet, for three Should-fix findings. The core design holds up: the
restore runs only once the chain is idle, puts the list, sidebar and editors
back from the catalog, and empties undo in the same main-actor step; the
undo grouping is safe in the app; `SimulatedWriteFailures` is inert outside
tests and the debug script; the catalog change is atomic and touches no
existing write. But the detection-result change can now lose a result
outright on one path (C1, a regression from `develop`), the restore can put
an old source's list on screen after the person switched sources (C2), and
the two rules the fix rests on (wait for the chain; empty undo again at the
restore) are not caught by any test (C3). Each is a small fix.

## Findings

| # | Severity | Where | Finding | Failure | Rule |
|---|---|---|---|---|---|
| C1 | Should fix | `Sources/PhotoApp/Model/MaskDetectionEditing.swift:294` (`defer { rastersForNextSave = [] }`) with `AdjustmentEditor.swift:1084`–`1086`, `1093`–`1098`, `816`–`818`, `1120`–`1121` | A landing detection's results are handed to "the next `apply`", and dropped when `land` returns. Two paths break the "saved with the stack that names them" rule: (a) the commit inside `land` can stop at the lens frame question, and the later Change answer saves the stack with no results; (b) a waiting spot nudge is committed first inside `change`, so its write takes the results and the detection's stack write carries none. No app-layer test runs `land`; replacing the change with `develop`'s separate `storeMaskRaster` write is caught by nothing (`MaskRasterCatalogTests.stackAndResultsTogether` tests only the catalog call). | (a) A Subject detection is running; the person drags a Lens slider that moves the frame (phase `.changing`). The detection lands: `changeMasks(.committed)` → `change` → `commit` → `asksLensFrameQuestion(committed → adjustments)` is true (a mask now exists, the warp differs), so the question goes up and `apply` is not called; `land`'s `defer` empties `rastersForNextSave`. Change → `finishLensFrameQuestion` → `apply` with `rasters == []`: the catalog stores a stack naming digest D with no `maskRaster` row. It renders this session from `MaskRasterStore`'s memory; after a relaunch the mask's detection is missing, with nothing said. On `develop` the row had its own write, so it was kept. (b) `spot nudge … hold`, or arrow-key nudges within their pause, then a detection lands: `SpotNudgeRule.savesPendingFirst` is true, `commitSpotNudge` → `apply` takes the results into the nudge's write (which doesn't name them); the stack naming them is a second write: the two-write split the branch set out to remove (a failure of the first alone leaves a stack naming a missing row). | `CLAUDE.md` Architecture rules (catalog integrity, issue's Expected); status.md Decision 1 |
| C2 | Should fix | `Sources/PhotoApp/Model/LibraryModel.swift:1768` (fetch reads `self.filter`), `1806`–`1809` (`finishRestore` puts it in place) | The restore's list is read for the source shown when its fetch starts and put in place without checking the source is still the same. `WriteChain.read` only retries for a queued write; a change of source queues none. | A save fails; the restore's fetch starts for All Photos (`libraryItems` of a large library takes a while). The person clicks an album, or types in Search: `reloadItems` starts for the new source, waits for nothing (the chain is idle), and, the album being small, applies first. Then the restore's fetch ends, `mark == queuedCount`, and `finishRestore` → `replaceItems` puts All Photos' items and total on screen under the album's title. It stays wrong until the next reload. Nothing is written. Close: note the filter (or `reloadsStarted`) when the fetch starts; in `finishRestore`, when it changed, leave the list and `sourceTotal` to the newer reload and do the rest (undo, editors, revisions, warning). | `CLAUDE.md` Architecture rules (the catalog is the truth: the window must show it); owner's ruling 3 |
| C3 | Should fix | `Tests/PhotoAppTests/FailedSaveTests.swift` | The two rules the fix rests on are untested. Mutations in a scratch copy, each run against the 11 tests: **M1** the restore reads and applies at once instead of after the chain is idle (`writes.settled()` removed, `writes.read` replaced by a direct fetch and apply): 11 of 11 pass. **M2** the second `clearUndoHistory()` in `finishRestore` removed: 11 of 11 pass. (Also uncaught, lesser: **M8** the first clear at each failure removed; **M7** the sidebar not read again, which is redundant today because every rename and membership change refreshes the sidebar after its own write.) | A probe test written in the scratch copy catches both: fail the next write; rate A (fails); queue `changeAdjustments(ofVersions:[C], preparing:)` whose `prepare` awaits a gate the test holds; poll (yielding) until `failedCommits == 1` and `isRestoringAfterFailedSave` (neither is observed, so `waitUntil` can't wait on them); rate B 2; do three `catalog.libraryItems` reads and 200 `Task.yield()`s; expect `failedSaveRestores == 0` and still restoring; open the gate; `restored(1)`; expect `shown == stored` for A, B, C, B rated 2, A unrated, `!canUndo`. Fix: 30 of 30 passed. M1: 0 of 3 (B shown unrated, the catalog has 2). M2: 0 of 3 (`canUndo`). Structural argument for its determinism: its own library and failure counter; the gate, not a clock, holds the chain; the only timing-sensitive part is the "not yet restored" check, which with the fix holds however long the test waits. The same gate also gives a direct test of C2's fix if the engineer wants one. | `docs/WORKFLOW.md` (Bug section: the test that fails without the fix); risk area: undo and `persist` chain |

## Questions

None for the designer or product manager. (One observation that is not a
spec question, under Not filed: a later write can save the value whose own
write failed.)

## Checked and fine

- **Owner's rulings.** (1) Undo and redo emptied at each failure and again at
  the restore; in the app the model's manager is the window's
  (`GridController.swift:278`), so text fields' typing steps and the editor's
  go too: "all of it". (2) Activity warning, no alert, one per burst, new text
  with the reason on a second line. (3) Every `persist` caller goes through
  `saveFailed`; the list, the sidebar, the Info tab, suggestions, History, an
  open photo editor and the video loupe are put back.
- **The restore against the chain.** `settled()` then `writes.read`: a write
  queued between the failure and the restore, during the sidebar reads or
  during the fetch is waited for (the fetch restarts on a new write), so the
  list is the catalog's after every queued write. The sidebar reads run beside
  the chain, but renames, album membership, keywords and smart albums each
  refresh the sidebar after their own write (`afterPendingWrites`), so a write
  queued during those reads self-heals. A failure during an undo or redo is
  handled like any other: the write runs on the chain after `undo()` has
  returned, so `removeAllActions` never runs inside `undo()` (test 1 covers it).
  A reload already in flight reads through the chain too and agrees with the
  catalog (only C2's source change breaks this). "No writes left" is reached:
  every `persist` comes from a person's action or the one launch-time cleanup;
  sidecar sync, disk checks, imports, exports and publishing are not on the
  chain, and Duplicate's and a merge's own landings are single, finite items.
  Fast culling with writes failing delays the restore until the person pauses,
  as designed. One library window per process (`LibraryLock`), so no second
  window on the same library.
- **Undo grouping.** Verified in a scratch AppKit program: with
  `groupsByEvent` on, `removeAllActions` inside AppKit's automatic group (a
  main-queue block, as a chain task is) raises nothing, and later events make
  separate, undoable steps; inside a group opened by hand it does raise at the
  opener's `endUndoGrouping`. The only hand-opened group in the app
  (`MergeModel.registerUndo`) opens and closes with no `await` inside, so no
  failure can land in it. The deferred clear (debug script, test manager)
  fires at level 0 only; mutation M6 (no deferral) crashes the open-group test
  with exactly that exception, so it is guarded.
- **`persist` call sites and dependencies** (status.md Decision 1). Culling,
  pairs, edit stacks (editor, video, batch, History revert), descriptive
  fields, renames: absolute values. Keywords, albums, smart albums,
  suggestions, Duplicate's and Merge's undo/redo: a later write reads a
  `Pending` an earlier one fills and treats nil as nothing to do; IDs created
  by a write (album, smart album, keyword, copies, merged photo) reach the
  window only after that write lands (`refreshSidebar`/`refreshKeywords`/
  `showCopies`/`show` after it), so nothing can be queued against an ID that
  never existed. `createAlbum(adding:)` creates and fills in one closure (two
  transactions; see Not filed). `resolveDiskChanges` is several transactions
  whose result the restore reloads. The detection pair is the one real
  dependency, and C1 is about its fix.
- **Editors.** No preview of an unsaved edit can be cached: the only
  `insertIntoMemory` is `seedPreviewIfRendered`, which needs the item's hash
  to equal the committed stack's, and the item's hash moves only in
  `showSaved`, after the write. The session's stage cache (`prepare`) is
  internal to `LiveRenderSession`. The "only when the saved values differ"
  rule: after a failed save followed by a successful one of the same photo,
  committed equals the catalog; after a failed one alone it differs and the
  editor goes back. Live-frame cost unchanged (`restoreSaved` runs once per
  restore). A single save over an unreadable stack: `setEditStacks` checks
  every stored stack inside the transaction and throws before any update, so
  "never write over" is untouched; treating it as a failed save is consistent
  (nothing was saved, the step named unsaved values).
- **`SimulatedWriteFailures`.** Made only by tests and the debug script's
  `failwrites` (`LibraryModel.debugWriteFailures`); nothing installs an
  observer otherwise, so no per-write cost. Throwing from
  `databaseWillCommit` makes GRDB roll back and rethrow, so the failure is a
  `DatabaseError` `SQLITE_FULL` through the same `catch` as a real one (a real
  full disk can also fail at a statement, not only at commit; same type).
- **Catalog.** `setEditStack` calls the same internal `setEditStacks` with the
  same history budget; `rasters` defaults to none, so every existing write is
  unchanged. Results are inserted (`INSERT OR IGNORE`) inside the stack's
  `database.write` and rolled back with it, including on the unreadable-stack
  throw. No trigger reads `maskRaster` or the edit stack, so the sidecar queue
  is unaffected. One version per call: pairs unaffected (edits are per file).
  No migration added, none edited (`CatalogSchema.swift` untouched).
- **Rules.** Two new strings in `Localizable.xcstrings` (`%lld` matches the
  `Int` interpolation), no brand literal; no pipeline-version bump and no
  golden touched; new state is main-actor (`LibraryModel`), the notification
  block runs on the posting (main) thread under `MainActor.assumeIsolated`,
  `SimulatedWriteFailures` is `Sendable` through a `Mutex`; no
  `AppKitScrollView`, menu or `Commands` change; no `CLAUDE.md` or
  `Sources/CLibRaw` edit; all five commits signed (`git log --format='%h %G?'`:
  `G`); the user guide's Activity section describes the behaviour; the debug
  script's `await writes` includes the restore and `ui-checks.md` says so.
- **Tests.** The 11 tests assert behaviour (catalog and window values, undo,
  warning count and text). Reproduced the engineer's table: with `develop`'s
  failure handling (plus the counter the tests wait on), 10 fail and
  `aBatchChangeSkippingAnUnreadableStackRestoresNothing` passes. Mutations
  caught: M3 (the burst never ends: 3 tests, two by the time limit), M5 (the
  editor not restored: 2 tests), M6 (no deferral: the open-group test
  crashes), M9 (the selection not kept: 1 test). Uncaught: M1, M2 (C3), M8,
  M7, and the detection change (C1).
- **Runs** (this Mac, 2026-12-15). `swift test --filter
  "PhotoAppTests|MaskRasterCatalogTests|WriteChainTests|DebugScriptCheckTests"`
  5 of 5 (30 + 33 tests). Full `swift test` run 1: 2088 passed, then 42 tests
  timed out at 600 s, all in the video suites (`VideoFormatTests`,
  `VideoAudioExportTests`, `HDRVideoTests`, `VideoLookTests`,
  `VideoLoupeLookTests`); a sample of the idle process showed it stuck in
  MediaToolbox under the `export.video` queue, and it never exited (stopped by
  its PID). No other failure; Branding, Localization and Goldens passed. It
  did not recur: those three video suites alone on the branch, 45 of 45; full
  run 2, 2155 passed with 1 known issue (#346), 128 s. No code on the branch
  touches video export, so I read it as the media stack wedging on this Mac,
  the same family as the engineer's Cocoa error 512. `Scripts/test-pre-push.sh`:
  all passed. `Scripts/test-app.sh` 3 of 3: 7 scenarios, 32 s each,
  `failedsave` 4.8 to 4.9 s; no copy of the app left running. The engineer's
  determinism evidence (35 app-layer runs, a 1-in-12 bound, and the structural
  argument: own library, own failure counter, observed completion counter, no
  background writer) holds up on reading; my 5 runs add little to the count.

## Not filed

- A later write can save the value whose own write failed: `applyCulling`
  writes all three culling values from the window, so a label set after a
  failed rating saves that rating too; an editor gesture after a failed save
  saves the earlier change with it. The window ends equal to the catalog, so
  the rulings hold; the warning still says the change "couldn't be saved".
  Rare, and arguably the person's latest intent.
- The warning's title is `undoActionName` when the failure is handled, which
  can name a later step (one registered before the failed write ran) or,
  after a failed undo, the step below it. Same rule as `develop`'s message.
- `createAlbum(named:adding:)` creates and fills the album as two
  transactions in one closure: on a disk that fills between them an empty
  album remains (shown, as the catalog has it) while the warning says the
  change wasn't saved. Pre-existing, and needs the disk to fill between two
  statements.
- When the catalog can't be read either, `finishRestore(nil)` leaves an open
  editor's unsaved values on screen (the list reload reports the read
  failure). Needs reads failing too.
- Debug script only: `addlater` leaves `groupsByEvent` on across later
  commands, so with `failwrites` on, a failure inside a later command's group
  is cleared at once and the script's `endUndoGrouping` raises (the M6
  exception). Needs both commands in one script.
- `LibraryModel.swift:816`–`817` says text fields keep their own undo; in the
  app the model uses the window's manager (`GridController.swift:278`), so
  they share it. Pre-existing comment; the behaviour is what ruling 1 wants.

## Follow-up

(After the engineer's fixes.)
