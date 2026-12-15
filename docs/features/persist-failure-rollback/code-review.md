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

See Pass 2 below: C1 Fixed (`950c3a3`, tests `dcb4e8b`), C2 Fixed with one
gap left open as C4 (`950c3a3`, `dcb4e8b`, `9ef283d`), C3 Fixed (`dcb4e8b`).

# Pass 2

Date: 2026-12-15. Reviewed `edfbf2a`..`4a29a31` (`950c3a3`, `dcb4e8b`,
`e66bd80`, `9ef283d`, `4a29a31`), all signed (`G`). The designer's findings
are in `review.md`; the designer is not doing a second pass, so D1, D2 and D6
were checked here against it word for word.

Build and tests: `swift build --build-tests` clean. `swift test --filter
"PhotoAppTests|MaskRasterCatalogTests|WriteChainTests"` 5 of 5, and 15 of 15
with 14 `yes` loops on 14 cores (load average up to 110; the loops started
and stopped by PID): 57 tests each run. Full `swift test` once: 2155 passed,
1 known issue (#346), 120 s; no GPU failure, no Cocoa error 512, no
video-export hang this time. `Scripts/test-pre-push.sh` all passed.
`Scripts/test-app.sh` 3 of 3 (7 scenarios, 32 to 33 s; `failedsave` 4.7 to
4.9 s); no copy of the app left running.

## Verdict (pass 2)

Ready for QA once C4 is fixed. C1, C2 and C3 are fixed and their tests catch
the mutations they should; D1, D2 and D6 are done exactly as the designer
wrote them. C4 is a gap in C2's fix: a search edit that changes no search
term during the restore's read leaves the list unrestored with the burst
over and the warning saying it was restored. Its fix is about five lines,
tried in a scratch copy (below).

## Pass 2 findings

| # | Severity | Where | Finding | Failure | Rule |
|---|---|---|---|---|---|
| C4 | Should fix | `Sources/PhotoApp/Model/LibraryModel.swift:1819` | `finishRestore` skips the list when the filter or `reloadsStarted` changed, trusting that the change started (or will start) a reload. `LibraryFilter` compares the raw search text, but `searchText` starts a reload only when its *terms* change (`LibraryModel.swift:315`): a space, a trailing space or a trailing comma changes `filter` and starts none. | The person types a space in the search field (or after "beach") while the restore reads: the restore skips the list, no reload comes, the burst ends, and the warning says photos are back to their saved values while A still shows 5 stars and the catalog has none. `await writes` passes, so the debug script can't see it either. Shown by a probe in a scratch copy, using the engineer's seam: the hook sets `searchText = " "`; after `restored(1)` and `itemsAreLoaded`, A shows the unsaved rating and `shown != stored`: failed 3 of 3 on `4a29a31`. Candidate fix, tried in the scratch copy: when the list is skipped, call `reloadItems(keepFocus: true)` (an `else` branch); a reload that already started for the new source is replaced by one for the same source, and `await writes` waits for it. With it the probe and all 16 `FailedSaveTests` and `DetectionSaveTests` passed 3 of 3. (Comparing `searchTerms` instead would also close this case, but the reload is the rule that can't miss one.) Worth adding the probe, or a test like it, with the fix. | Owner's ruling 3; C2 |

## C1 to C3, D1, D2, D6

| # | Status | Evidence |
|---|---|---|
| C1 | Fixed (`950c3a3`; tests `dcb4e8b`) | `rastersForNextSave` is now `unsavedRasters` by digest. `land` adds and no longer empties; `apply` takes only the results its stack names (`unsavedRasters(namedBy:)`, from `local.maskRasterDigests`) and removes them only after its write succeeded; `finishSession` empties the rest. **Path (a), read through:** `land` adds D → `changeMasks` → `commit` asks the lens question and returns → D stays → Change → `finishLensFrameQuestion` → `apply(adjustments.editStack)`, which names D → `setEditStack(…storing: [D])`. Closed. Cancel leaves D unused until the session ends (one result, 2 to 110 KB). **Path (b):** the nudge's stack doesn't name D, so its write takes nothing; the detection's write takes D (`aWaitingSpotNudgeDoesNotCarryOffTheResult`). **Concerns checked:** a queued write keeps its own copy of the results, so `finishSession` (leaving the photo, the loupe, or the restore finding the stack unreadable) can't take them from it; if that write then fails, the catalog has neither stack nor result and the restore puts the window back (the editor is on another photo or closed, so nothing to restore there). A failed landing keeps D, so a later save of the same photo that still shows the mask stores both. Undo and redo of a detection: the first successful write stored D; redo finds the row in the catalog (rows are cleaned only at launch). A deleted mask, a second detection or an Update on the same mask: the result no stack names stays in memory until the session ends, never written. Another photo's undo reaching its stack can't take this photo's results (the session's dictionary is emptied when the photo changes). The lens path itself is not driven by a test (the question is an `NSAlert`); `aFailedLandingStoresNeitherTheResultNorAStackNamingIt` checks the property it rests on (the result is still waiting after `land` returned). Mutation reproduced: `develop`'s separate `storeMaskRaster` write, and `apply` storing nothing: both `DetectionSaveTests` fail (4 issues). |
| C2 | Fixed, with a gap (C4) (`950c3a3`; tests `dcb4e8b`, `9ef283d`) | `SavedState` notes the filter and `reloadsStarted` before the read; when either changed, `finishRestore` leaves the list and total alone and still empties undo, restores the editors, bumps the Info, suggestion and History revisions, ends the burst and posts the one warning (read in the code; the test checks undo, the warning count and the catalog). The seam `restoreWillReadList` is `@ObservationIgnored`, nil unless a test sets it, and only awaited (`await restoreWillReadList?()`), so it is inert in the app. A reload that started and was then cancelled: only `reloadItems` cancels a reload, and it starts a newer one that applies the catalog's list; a reload that fails reports "Could not load photos". The gap is a filter change that starts no reload (C4). Mutation reproduced: the list put in place whatever the source: `aSourceChangedDuringTheRestoreKeepsTheNewSourcesList` fails (all three photos and total 3 over the album's one). |
| C3 | Fixed (`dcb4e8b`) | `theRestoreWaitsForQueuedWritesAndEmptiesUndoAgain` (my recipe) and `eachFailureOfABurstEmptiesUndoAtOnce`. Mutations reproduced: M1 (no wait for the chain) fails 4 expectations of the first; M2 (no second clear) fails its `!canUndo`. `pollUntil` has no bound of its own but returns on cancellation and records an issue, so the suite's one-minute time limit ends it; it yields, never sleeps. `Gate` is a `OneShot`, so an `open()` before `wait()` lets the waiter through; both tests also open their gates in a `defer`. No test passes by timing: the "not restored yet" checks hold however long the test waits while a gate is closed, and the burst test checks the second failure only once the chain has started the write after it, which runs after that failure's handling. |
| D1 (and D3) | Done (`950c3a3`, `e66bd80`) | The two catalog keys and values are exactly `review.md`'s final text: "The change couldn't be saved. Photos are back to their saved values, and Undo and Redo were cleared." and "%lld changes couldn't be saved. Photos are back to their saved values, and Undo and Redo were cleared." The old keys are gone from the catalog, `Sources`, `Scripts` and the guide (`grep` for "undo history" and "Your change couldn't": none). `test-app.sh`'s `failedsave` greps the new text and passed. |
| D2 | Done (`950c3a3`) | The row is always `ActivityTitle.saveChanges`; `FailedSaveBurst.action` and the `undoActionName` read are gone. Tests updated (`aFailedCullingWrite…`, `aFailedKeywordChange…`). |
| D6 | Done (`e66bd80`) | `docs/USER_GUIDE.md` lines 510 to 517 equal `review.md` lines 123 to 130 exactly (`diff`: no difference). "The History panel is not affected" is true: History rows are written by `recordHistory` inside the same `database.write` as the stack (`AdjustmentPresets.swift`, `setEditStacks`), so a failed save leaves no row, and the panel reads the catalog; clearing Undo and Redo never touches it. The guide still builds (`test-app.sh` builds the bundle and its Help Book). |

## Checked and fine (pass 2)

- The engineer's other mutation rows (M8a, M8b, the first-pass C1 rule, the
  `land`-drops-results rule) were not rerun; the four I reran (M1, M2, C2,
  `develop`'s separate write) each fail the test the table names.
- `unsavedRasters(namedBy:)` sorts the digests, so the order of results in a
  write is stable; `INSERT OR IGNORE` makes a result written twice harmless.
- No new string, migration, golden, pipeline-version or dependency change;
  no `CLAUDE.md` or `Sources/CLibRaw` edit.

## Not filed (pass 2)

- `unsavedRasters` keeps results nothing will save (a Cancel at the lens
  question, a mask refused by the limits, a replaced Update) until the
  person leaves the photo: a few hundred kilobytes at most, in memory only.
- A same-source reload started during the restore's read (a pair switch's or
  an album membership's own reload) now owns the list, and a plain reload
  selects the focused photo only, so the selection the restore would have
  kept is reduced to the focus. Cosmetic, and only in that overlap.

# Pass 3

Date: 2026-12-15. Reviewed `f26ded8`..`859de11` (`737805d` the C4 fix and
its test, `859de11` status), both signed (`G`).

Build and tests: `swift build --build-tests` clean. `swift test --filter
PhotoAppTests` 5 of 5, and 10 of 10 with 14 `yes` loops on 14 cores (started
and stopped by PID): 36 tests each run. Full `swift test` once: 2155 passed,
1 known issue (#346), 125 s; no GPU failure, no Cocoa error 512, no
video-export hang. `Scripts/test-app.sh` once: 7 of 7 (32 s; `failedsave`
4.8 s); no copy of the app left running.

## Verdict (pass 3)

C4 is fixed, and the engineer's fix is better than my candidate: the list
put in place is read for the filter shown, in the same main-actor step that
ends the burst and posts the warning, and the selection is kept. But dropping
`reloadsStarted` from the check reopens part of pass 1's C2 for catalog
changes made outside the write chain (C5). Ready for QA once C5 is fixed;
the fix is about three lines and keeps the engineer's design.

## Pass 3 findings

| # | Severity | Where | Finding | Failure | Rule |
|---|---|---|---|---|---|
| C5 | Should fix | `Sources/PhotoApp/Model/LibraryModel.swift:1799` (the stale check compares only the filter) with `1988` (the import's live refresh) | `WriteChain.read` treats a read as current while no *chain* write was queued during it. Imports write the catalog directly (`importer.importFolder`, not the chain) and then reload: every 1.5 s during a long import on All Photos (`importDidProgress`), and at the end (`finishFolderImport`). A reload is never overtaken by an older one (`reloadItems` cancels the one before), but nothing cancels the restore, and its read now counts as current whenever the filter is unchanged. Pass 2's `reloadsStarted` check covered this. | Add Folders runs, the sidebar on All Photos, and a save fails. The restore's `libraryItems` reads N photos; the importer commits k more; the live refresh starts a reload, which reads N + k and applies; the restore's fetch then finishes (with an open editor or a filter it still has a version read or a count to do), its filter is unchanged, and `finishRestore` puts the N photos back: the k new photos and the "N of M" total disappear until the next live refresh, or, if that reload was the import's last, until something else reloads. Not written to the catalog; the window shows less than the catalog has. Close: record `reloadsStarted` in `SavedState` again and throw `StaleRestoreRead` when it changed too, so the restore reads again, after that reload started and after every commit it saw. `readUntilCurrent` then covers it with no other change; a test can start a reload from `restoreWillReadList` after the restore has noted its state (the read then counts as stale and is redone). Shown by reading the code; I could not drive this race deterministically with the existing seam, which runs before the list is read. | Owner's ruling 3 (the window shows the catalog); pass 1, C2 |

## C4

Fixed (`737805d`). Mutations in a scratch copy of `859de11`:

- Pass 2's rule (skip the list when the filter changed, no re-read):
  `aSearchEditWithoutANewTermDuringTheRestoreStillRestoresTheList` fails (A
  shows the unsaved rating; `shown != stored`).
- Stale check removed: `aSourceChangedDuringTheRestoreKeepsTheNewSourcesList`
  fails (All Photos' three photos and total over the album's one).
- A stale read that gives up (`return` instead of `continue`): both tests fail,
  the restore never finishing (time limit).

Without any check at all (pass 1's code) the C4 test passes, as it should:
the list read for "" and for " " is the same list. It guards the pass-2 rule
coming back; the C2 test guards the check itself. Neither passes by timing:
the source or search changes inside `restoreWillReadList`, at a fixed point
in the read.

## Checked and fine (pass 3)

- **What the check compares.** `reloadItems` and the restore both read
  `catalog.libraryItems(matching: filter)`, and `LibraryFilter` holds
  everything that decides that list: the scope (album, project, smart album,
  keyword, date, Changed on Disk, Last Import with its run id), rating and
  flag rules, the search text, the sort, and pair grouping. The total depends
  only on the same values (`isFiltered`). So "same filter" means the same
  list for the same catalog; C5 is about the catalog, not the filter.
- **`readUntilCurrent` terminating.** Each turn awaits `writes.read` (the
  chain settled, then a real catalog read), so it never spins and never
  blocks the main actor; it stops at the first read during which the filter
  didn't change. No bound, rightly: a person typing through every read
  delays the restore (and its warning) until they pause; the window then
  shows their filter's list. Any other error leaves the loop and takes the
  existing path (`finishRestore(nil)` and a reload, which reports a read
  failure). The restore's task holds the model, so a window closed mid-read
  finishes on a model no longer shown: harmless.
- **The two retries.** `WriteChain.read` retries inside for a queued write;
  the stale check throws out of its `apply` (so `read` doesn't return) and
  the outer loop calls `read` again. No counter is shared, and nothing runs
  on the chain, so a held chain only delays it (the gate tests still pass).
- `SavedState` lost `reload`; `finishRestore` puts the list in place
  unconditionally again, after the check, with the selection kept.

## Not filed (pass 3)

- None new.

# Pass 4

Date: 2026-12-15. Reviewed `4af7586`..`7fd0171` (`1cb7dad` the C5 fix and
its test, `7fd0171` status), both signed (`G`). Then the failed-save section
of `LibraryModel.swift` (`persist` to `clearUndoHistory`, lines 1700 to
1870) again end to end, as it now stands.

Build and tests: `swift build --build-tests` clean. `swift test --filter
PhotoAppTests` 5 of 5, and 10 of 10 with 14 `yes` loops on 14 cores (started
and stopped by PID): 37 tests each run. Full `swift test` once: 2155 passed,
1 known issue (#346), 131 s; no GPU failure, no Cocoa error 512, no
video-export hang. `Scripts/test-app.sh` once: 7 of 7 (33 s; `failedsave`
4.9 s); no copy of the app left running.

## Verdict (pass 4)

Ready for QA. C5 is fixed and its mutation is caught. Reading the restore end
to end once more, I find no remaining path where the window ends up showing
something the catalog doesn't hold once the warning is posted, apart from
the residual risks listed below, which I would accept. No new finding.

## C5

Fixed (`1cb7dad`). `SavedState` records `reloadsStarted` again, beside the
filter, at the start of the read (`LibraryModel.swift:1785`); `apply` throws
`StaleRestoreRead` when either changed (`:1807`), and `readUntilCurrent`
reads again. Mutations in a scratch copy of `7fd0171`, 3 runs each:

- The reload check removed (pass 3's code):
  `aReloadBegunDuringTheRestoreKeepsWhatItRead` fails 3 of 3 (three photos,
  total 3, over the reload's four).
- No stale check at all: that test and
  `aSourceChangedDuringTheRestoreKeepsTheNewSourcesList` fail 3 of 3.
- Pass 2's rule (skip the list when either changed, no re-read):
  `aSearchEditWithoutANewTermDuringTheRestoreStillRestoresTheList` fails 3 of
  3 (A shows the unsaved rating).

**The seam moved** from before the list read to after it
(`restoreDidReadList`, `:1795`, nil in the app, `@ObservationIgnored`, only
awaited). The C2 and C4 tests still test a change *during* the read: the
source or search now changes after the list was read and before it is put in
place, which is exactly the window the stale check guards, and each still
fails under the mutation it guards (above). A change made before the read
starts but after the restore began is covered by construction: the read
notes the filter and the reload count when it starts and reads for that
filter, so it can't be stale for it. A reload begun before the read may
still apply after the restore; its list is read through the chain too, so it
holds no unsaved value; at most it lacks an outside-chain commit made after
its own read, which is a plain reload's behaviour with or without this
branch. Neither new test passes by timing: the change happens at a fixed
point inside the hook.

**Writers outside the chain** (engineer's survey, status.md "Pass 3, C5"),
spot-checked:

- Metadata refresh (`refreshStaleMetadata`, `Catalog.refreshMetadata`):
  writes image metadata (capture details, lens, revision), never a version's
  rating, flag or label, and starts no reload. The list shows its changes at
  the next reload, as before this branch. The restore's read and a plain
  reload are equally current for it, and neither carries an unsaved value.
  Nothing to cover: agreed.
- Sidecar sync (`processQueue`, `checkForChanges`): writes sidecar files and
  sync bookkeeping, and counts outside changes; the only path that writes
  listed values from a sidecar is `resolve` (`applySidecarValues`), which runs
  through `persist` and reloads after. Nothing to cover: agreed.
- Imports (folder and copying) are the only outside-chain writers that
  reload; they are covered by the reload count or by the filter (a switch to
  the new project; Last Import's scope carries the run id).

**Termination.** With both checks, a read is redone whenever a reload
starts during it. A stream of reloads comes only from a long folder import on
All Photos (at most one per 1.5 s); the list query is milliseconds at 50k
versions (`docs/PROFILING.md`), so a read is overtaken only on a library or
disk far slower than anything measured. Leaving the proposed cap unbuilt is
acceptable. If it ever happens, the consequence is limited: undo was already
emptied at the failure; the list stays right, because each live refresh
reads the catalog through the chain; only the warning and the open editor's
return to its saved stack wait until the import's last reload ends the loop.
Each turn is a real catalog read through the chain, so nothing spins or
blocks the main actor.

## The restore end to end: residual risks I would accept

- **The restore's read fails** (the catalog can't be read either):
  `finishRestore(nil)` posts the warning, then a plain reload, which reports
  its own failure; an open editor keeps its unsaved values. Needs reads to
  fail too. (Pass 1, Not filed.)
- **A reload stream during a long import** delays the warning and the
  editor's restore (above).
- **A later write saves the failed value** (a label after a failed rating
  writes the rating too; an edit after a failed edit saves both): the window
  ends equal to the catalog, the warning still says the change wasn't saved.
  (Pass 1, Not filed.)
- **Outside-chain writes that start no reload** (metadata refresh) show at
  the next reload: unchanged from `develop`.
- **The Info tab's text field** going back to the saved text, and the
  warning's second line in the popover: manual checks in status.md, for QA.
- **Debug script only:** `addlater` then a failure inside a later command's
  group raises at the script's `endUndoGrouping`. (Pass 1, Not filed.)

Everything else I traced reaches the catalog's values in the one step that
posts the warning: the list (any write queued during the read restarts it;
any source, filter or reload change during it reads again); the sidebar
(read before the list; every in-memory rename or membership change refreshes
the sidebar after its own write, failed or not); an open photo or video
editor (read in the same fetch, applied only to the same version still
ready; a photo opened meanwhile loads through the chain); the Info tab,
suggestions and History (revisions bumped in that step); undo and redo
(emptied at each failure and again in that step). One restore runs at a
time: a new one starts only when the burst is over, which is the last thing
the previous one does.

## Not filed (pass 4)

- None new.

# Pass 5

Date: 2026-12-15. Reviewed `3c1aaf8`..`e8f9dfd`: `3f7bcb8` (three tests,
`ScratchLibrary.Master.video`, two comments) and `e8f9dfd` (status). Both are
signed (`G`). This pass covers QA's test gaps Q1 to Q4 (`qa.md`).

Build and tests: `swift build --build-tests` was clean. `swift test --skip-build
--filter PhotoAppTests` passed 5 of 5 runs idle (40 tests each, 2.17 to 2.26 s)
and 5 of 5 under 14 `yes` loops (3.44 to 3.56 s). With the same load, the three
new tests alone passed 10 of 10. I started the loops and stopped them by PID,
and none was left. Every run was bounded by `alarm`. Per the coordinator, I did
not run the full `swift test`.

## Verdict (pass 5)

Ready for QA's re-check and sign-off. The production diff is two comments and
nothing else. Each new test catches the break QA named, and I reproduced three
of those breaks. The Q3 reasoning holds. No new finding.

## Production diff

`git diff 3c1aaf8..HEAD -- Sources` has 8 added lines, all `//` comments in
`LibraryModel.swift`: one at `restoreAfterFailedSaves`' sidebar reads and one
at `sourceTotal = state.sourceTotal`. No code line changed.

## The tests

- **Q1, `aFailedTrimShowsTheStoredTrimAgain`.** The setup is a video opened in
  `VideoEditor`, waited to `.ready` with frames. The in point is saved and
  checked in the catalog. The out point's save fails, and `applyVideoStack`
  shows the unsaved trim before its write. The test asserts the trim really
  changed, then waits on the observed `failedSaveRestores`. After that it checks
  the trim, `storedStack` against the catalog's stack, and that undo is empty.
  Without the fix, nothing else puts the trim back: the failed `persist`
  closure skips `catalogChanged`. The open finished its own read before the
  test acts, so no late read can do it either.
- **Q2, `theRestoreAsksInfoSuggestionsAndHistoryToReadAgain`.** The test
  can't pass by luck. Nothing else moves the three revisions during it:
  - `ScratchLibrary` imports through `Importer.importFolder` directly, not
    the model's import, so no keyword analysis runs. Analysis is the only
    background source of `suggestionRevision` bumps.
  - `setRating` bumps none of the three.
  - `historyChanged` is called only by edit-stack writes and the restore.
- **Q4, `aGestureOverSavedValuesIsLeftAloneWhenAnotherSaveFails`.** The
  committed exposure 0.5 is checked as saved. A `.changing` drag to 0.9 is
  left open, then a rating fails. Without the guard, `catalogChanged` puts
  0.5 back and ends the live frame. The test asserts 0.9, `showsLive`, the
  saved values and the catalog's culling.
- **`ScratchLibrary.write` made async.** It runs in the same isolation as
  before, and the JPEG and pair cases are unchanged, so it weakens no existing
  test. The PhotoAppTests count went from 37 to 40, and all 40 pass.

Mutations in a scratch copy of `e8f9dfd` (`cr399-pass5`), each run against
`--filter PhotoAppTests`, each failing only its own test:

| Break | Result |
|---|---|
| `video.restoreSaved` removed from `finishRestore` | Q1 fails: `video.trim == saved`, `storedStack…hasSameContent` |
| the `Adjustments(stack:) != committed` guard removed from `AdjustmentEditor.restoreSaved` | Q4 fails: `exposure.ev == 0.9`, `showsLive` |
| the three revision bumps removed from `finishRestore` | Q2 fails on all three revisions |

## Q3: defence in depth

The reasoning holds. Only two callers change the sidebar in memory before
their write:

- album rename (`AlbumActions.swift:90`);
- project rename (`showProjectName`, `LibraryOpsActions.swift:35`).

Both queue the read of their part right after the write
(`afterPendingWrites { refreshSidebar() }` and `refreshProjects()`).
Everything else in the sidebar (`albums`, `smartAlbums`, `projects`,
`keywords`, `sidebarCounts`) is assigned only from catalog reads.

`sourceTotal` is set by a reload and by `replaceItems`, which adjusts it by
the change in length. Each caller that changes the list's length does so
after its catalog write, inside the same chain step:
- Duplicate (`showCopies`, `hideCopies`);
- Merge's `hide`.

So no failure path needs the restore's own re-reads today, and a test of them
could not fail. Keeping them, with a comment saying why, costs one sidebar read
and one count per restore. That is a fair price for callers not yet written.

## Not filed (pass 5)

- No new items. Q2's Info field itself (`restoreRevision` in `updateNSView`)
  stays manual check P1, as `qa.md` and status.md say.
