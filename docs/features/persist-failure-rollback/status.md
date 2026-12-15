Issue: #399 · Complexity: Hard

# A failed catalog write leaves the grid and undo stack out of step: status

Owner: swift-macos-engineer. Branch `bug/persist-failure-rollback`, from
`origin/develop` at `2d9ee0f`.

**Status: Done** (review fixes: pass 1's C1 to C3, D1, D2, D6, pass 2's C4,
pass 3's C5, and QA's test gaps Q1 to Q4; see Review findings). Next: QA's
check of Q1 to Q4 if wanted, then the owner's sign-off (manual checks P1, P2
in `qa.md`).

States: Not started · In progress · Done · Blocked · Deferred.

## Bug

**Steps to reproduce.** Make any change the library window saves (a rating,
a flag, a keyword, an album rename, an edit in the loupe, an undo of any of
them) while the catalog can't be written: the disk full, the catalog's
folder gone read-only. Before this fix there was no way to make a write fail
on purpose; now `failwrites all` in a debug script does (see
`scenario_failedsave` in `Scripts/test-app.sh`):

```
await grid; await keyboard; focus IMG_00002; key 3; await writes; failwrites all; key 5; await writes
```

**Expected** (owner's rulings, 2026-12-15). The catalog is the truth. The
list, the sidebar and an open photo or video editor go back to what the
catalog holds; undo and redo are emptied for the window; Activity shows one
warning (no alert) saying the change was not saved, the photos are back to
their saved values, and Undo and Redo were cleared. Every caller of the shared
write path behaves the same.

**Actual** (`origin/develop`). `LibraryModel.persist` caught the error, logged
it and posted "Could not save the change: …". By then the caller had changed
the model and registered an undo step: the grid showed 5 stars while the
catalog held 3, the editor showed an edit that was never saved, and Undo
held a step for a change that never happened (its undo or redo would write
values the catalog never had). Every failed write posted its own warning.

**Root cause.** Every `persist` caller shows its change and registers its
undo step synchronously, before the write runs on the chain; the chain's
failure path (`persist`'s `catch`) did nothing to either. There was no
shared rule for a failed write, so each caller's in-memory state stayed
wherever it had been put.

**Tests that fail without the fix.** `Tests/PhotoAppTests/FailedSaveTests.swift`
(19 tests) and `DetectionSaveTests.swift` (2; tables under Evidence) and the
`failedsave` scenario of `Scripts/test-app.sh`.

## What changed

- `Sources/PhotoApp/Model/LibraryModel.swift`, Saving: `persist`'s failure
  path calls `saveFailed`, which empties undo and redo at once and, for the
  first failure of a burst, starts `restoreAfterFailedSaves` (outside the
  chain). The restore waits for the chain to be idle, reads the sidebar
  (projects, keywords, albums, smart albums, dates, disk changes), then reads
  the list, the open photo's stored stack and the video loupe's stored stack
  through `WriteChain.read` and puts them in place in one main-actor step
  (`finishRestore`) that also empties undo again, ends the burst, bumps the
  Info tab's, suggestions' and History's revisions and posts the one warning.
  `clearUndoHistory` handles an undo group opened by hand (below).
  `isRestoringAfterFailedSave` and the observed `failedSaveRestores` counter
  are the completion points (tests, `await writes`, the Info tab).
- `Sources/PhotoApp/Model/SaveFailureText.swift` (new): the burst record and
  the warning's text (design review D1). The row is always titled Save
  Changes (D2).
- `Sources/PhotoApp/Model/AdjustmentEditor.swift`: `restoreSaved` puts the
  open photo back to its stored stack when its saved values differ (the
  existing `catalogChanged` path), keeps an open crop over them, and turns
  editing off when the stored stack can't be read. `apply` saves landed
  detections' results with the first stack that names them
  (`unsavedRasters`, by digest; Decision 1).
- `Sources/PhotoApp/Model/MaskDetectionEditing.swift`: `land` no longer
  writes each result as a write of its own before the stack; they go into
  the stack's transaction (see Decisions, 1).
- `Sources/PhotoApp/Model/VideoEditor.swift`: `restoreSaved` adopts the
  stored stack (the loupe showed the unsaved one at once), or turns editing
  off when it can't be read; `Sources/PhotoCore/Video/VideoEditState.swift`
  gains `storedStackUnreadable`.
- `Sources/PhotoApp/Views/MetadataSection.swift`: the Info tab's fields take
  `failedSaveRestores` as an input, so a field showing typed text that wasn't
  saved shows the catalog's value again even when that value didn't change.
- `Sources/PhotoCore/Catalog/SimulatedWriteFailures.swift` (new): the test
  seam. A GRDB transaction observer that refuses each commit while on
  (`databaseWillCommit` throws `SQLITE_FULL`, "database or disk is full"):
  SQLite rolls the transaction back, so the catalog is unchanged and the
  write fails through the same path a real one would. Off unless a test or
  a scripted launch makes one; no production code makes one.
- `Sources/PhotoCore/Catalog/Catalog.swift`: `setEditStack` takes
  `storing rasters:` (the internal `setEditStacks(…storing:)` already wrote
  them in the stack's transaction, for `photocli mask add`).
- `Sources/PhotoCore/Support/WriteChain.swift`: `settled()` is public.
- Debug script: `failwrites all|<n>|off` (`DebugScript.swift`); `await writes`
  also waits for a restore (`DebugCheckCommands.swift`;
  `.claude/rules/ui-checks.md` updated).
- `Sources/PhotoUI/Resources/Localizable.xcstrings`: two new strings.
- `docs/USER_GUIDE.md`, Activity: what happens when a change can't be saved.
- Tests: `Tests/PhotoAppTests/FailedSaveTests.swift` (new, 19 tests),
  `Tests/PhotoAppTests/DetectionSaveTests.swift` (new, 2 tests), `Gate`,
  `Signal` and `pollUntil` in `Tests/PhotoAppTests/Support/Waiting.swift`;
  `MaskRasterCatalogTests.stackAndResultsTogether`; `Scripts/test-app.sh`
  scenario `failedsave`.
- `LibraryModel.restoreDidReadList`: a test seam (nil in the app) that runs
  when the restore has read the list and before it puts it in place, so a
  test can change the source or start a reload in between (code review C2,
  C4, C5).

No migration, no rendering change (goldens untouched, no pipeline bump), no
new dependency. `Tests/PhotoAppTests` now `import GRDB` (already linked
through PhotoCore) to write an unreadable stack the way PhotoCoreTests do.

## Decisions

**1. Writes queued behind a failed one still run** (the owner's default).
Each `persist` closure is a complete write of absolute values (a rating, a
stack, a name), so a later write never needs an earlier one to have landed,
with the exceptions checked here:

- Writes that read a `Pending` an earlier write fills (the undo and redo
  closures of keywords, albums, smart albums, suggestions, descriptive
  fields, batch adjustments, Duplicate and Merge) all treat a nil value as
  "nothing to do" (`guard let`, `?? []`, `case nil: break`,
  `restoreCopies([])` returns at once). A failed write leaves its `Pending`
  nil, so the dependent write does nothing, and its undo step is emptied
  anyway.
- **One real dependency: a detection's result and the stack naming it**
  (`MaskDetectionEditing.land`). They were two chain items. If the result's
  write failed and the stack's then succeeded, the catalog had a stack
  naming a result that isn't there: it renders from memory for the rest of
  the session and shows "missing" after a relaunch, with nothing said.
  Fixed by writing both in one transaction (`setEditStack(…storing:)`): the
  stack is never saved without its result. The landing keeps its results in
  `AdjustmentEditor.unsavedRasters`, by digest; `apply` passes the ones its
  stack names to that stack's write, and they leave only when such a write
  has succeeded, or when the session ends (code review C1). So the lens
  frame question's Change, answered after the landing returned, still saves
  them; a waiting spot nudge saved first (its stack doesn't name them)
  doesn't carry them off; and after a failed landing write the results wait
  for a later write that names them. A result no stack ends up naming
  (the mask limits refused it, an Update that changed nothing, a Cancel of
  the lens frame question) stays in memory only, until the photo is left,
  instead of being stored and cleaned up at the next launch.
  This also removes the reason `removeUnreferencedMaskRasters` had to be on
  the chain (it stays there, harmless).

No owner decision was needed.

**2. A burst: one restore, one warning.** A burst runs from the first
failure until the restore puts the window back (`finishRestore`). A failure
in that time only counts (`FailedSaveBurst.count`); the restore runs once
the chain is idle, so it comes after every write queued meanwhile, failed or
not. The warning counts the failures ("5 changes couldn't be saved…") and is
titled "Save Changes" (design review D2: the step on top of the undo stack
when a failure is handled can be a later one, or the one below a failed
undo). A failure after the restore is a new burst with its own restore and
warning (tested). The restore's read runs again if a write is queued while it
reads (`WriteChain.read`), so a failure of that write still joins the burst.

**3. When undo is emptied.** Twice, both through `clearUndoHistory`:

- At each failure, at once: the menus stop offering steps about a change that
  never happened while the restore waits for the chain.
- In the restore's single main-actor step, together with putting the
  catalog's values in place. A step registered between the failure and that
  step may have taken a never-saved value as its "previous" value (a rating
  on top of the unsaved one); it is emptied there. A step registered after
  it starts from the catalog's values. The sidebar is read before that step,
  so a rename made between the sidebar read and the step takes the saved
  name as its previous one; one made before is emptied. A change made while
  the restore reads queues a write, so the read starts again after it.
  Cost: the step of a change made during that short window is emptied too,
  even when it saved; the warning says Undo and Redo were cleared.
- Inside an undo group opened by hand with grouping by event off (the debug
  script's group around a command; `EventUndoManager` in the tests),
  `removeAllActions` also resets the grouping level, and the opener's
  `endUndoGrouping` then raises (checked in a scratch program: "must begin a
  group before registering undo"). There the stack is emptied when that group
  closes (`NSUndoManagerDidCloseUndoGroup` at level 0). AppKit's own group
  (grouping by event, the running app) is safe to empty at any time (checked
  the same way: the next registration opens a new group and the run loop
  closes it). Tested by `aFailureInsideAnOpenUndoGroupEmptiesTheStackWhenTheGroupCloses`,
  and in the real window by the `failedsave` scenario, whose `key 5` runs
  inside the script's group.

**4. The editors and other state a list reload doesn't restore.**

- `AdjustmentEditor`: the preview of an unsaved edit is never cached. The
  editor seeds a preview only when the item's hash equals its committed
  stack's hash, and the item's hash changes only in `showSaved`, after the
  write landed; on failure it keeps the saved hash. `restoreSaved` then puts
  the saved stack back (values, live frame replaced by one of the saved
  values, `showsLive` off so the loupe shows the saved edit's renditions).
  It acts only when the committed values differ from the catalog's, so a
  failure of some other write (a rating) leaves a gesture under way or an
  open crop alone; when it does act, an open crop stays open over the
  restored values and its image is rendered again. If the lens frame
  question is up, its answer becomes a no-op (the values equal the saved
  ones again).
- `VideoEditor`: shows a trim, look or sound change at once
  (`applyVideoStack`); `restoreSaved` adopts the stored stack.
- `MaskDetectionEditing`: Decision 1.
- `MergeModel`: only its undo and redo go through `persist`; the list is
  restored from the catalog, so the merged photo shows exactly when the
  catalog has it. No other state.
- Selection and focus: a plain reload selects the focused photo only;
  the restore keeps the selection and focus by version id
  (`replaceItems`), and a comparison through its own rules. The source's
  total ("87 of 4,623") is read again. When the source, filter or search
  text changed, or a reload began, while the restore read the list, the
  restore reads it again (code review C2, C4, C5) and puts it in place in the
  same step as the warning.
- Info tab: descriptive fields are read again, and a field still showing
  typed text that wasn't saved shows the catalog's value
  (`MetadataTextField.restoreRevision`). Keywords, suggestions, Changed on
  Disk and History are read again.
- Sidebar: projects, albums, smart albums, keywords, dates and counts are
  read again (an album or project shown renamed goes back).
- Not restored, on purpose: Delete Keyword moves the sidebar from the
  keyword to All Photos before its write; a failed delete leaves the sidebar
  on All Photos with the keyword listed again. That is navigation, not data.

**5. The refusal of a write over an unreadable stack.** Two paths:

- Batch writers (paste, presets, Remove Look) skip unreadable stacks without
  failing (`changeEditStacks` reports them, "N photos were left
  unchanged…"). Unchanged: no restore, no new warning, undo keeps the step
  (`aBatchChangeSkippingAnUnreadableStackRestoresNothing`, which passes on
  `origin/develop` too: it guards existing behaviour).
- A single save (`setEditStack`) throws `UnreadableEditStacks`. The editor
  never sends one for a photo it found unreadable (editing is off), so it can
  only happen if the stored stack changed under an open editor, which the
  library lock rules out for other processes. If it happens, it is a failed
  save like any other, which I think is correct: nothing was written, the
  editor showed values that were never saved, and the undo step named them.
  The restore reads the stored stack, finds it unreadable and turns editing
  off as opening the photo would; the warning now says the change wasn't
  saved, where before it said "Could not save the change" (the same
  situation, a warning both times).
  (`aRefusedWriteOverAnUnreadableStackTurnsTheEditorOff`.)

**6. What a failed write is.** Any error thrown by a `persist` closure,
`CancellationError` included (chain tasks are never cancelled, so it can't
come from the chain). Writes outside `persist` keep their own handling:
Duplicate's and a merge's own landing (their own warnings, no step
registered before the write), sidecar sync, metadata refresh,
`removeUnreferencedMaskRasters` (catches its own errors).

## Evidence

All on this Mac (M4 Pro, macOS 27.3), 2026-12-15. The first pass's runs come
first; the runs after the review fixes are under Review findings.

**Baseline** (`origin/develop` at `2d9ee0f`, this worktree before any
change): `swift build --build-tests` clean, two pre-existing warnings in
PhotoCoreTests (`SmartAlbumTests.swift:165`, `VirtualCopiesTests.swift:170`).

| Check | Command | Result |
|---|---|---|
| Build | `swift build --build-tests` | clean; only the two pre-existing warnings |
| CI toolchain | `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3` | clean, 85 s; the same two warnings (`/Applications/Xcode_26.3.app` is a symlink to `/Applications/Xcode-26.3.0.app`) |
| New tests on 26.3 | `… swift test --skip-build --scratch-path .build-xcode26.3 --filter "FailedSaveTests\|MaskRasterCatalogTests"` | 23 passed |
| Full suite, run 1 | `swift test` | 2155 tests: 6 failed, all GPU rendering comparisons in suites this branch doesn't touch (`SharpeningMapTests` 188/191, `HDRExportJobTests` 415, `ImageIOFullDecodeTests` 227, `EffectsTests` 161) and `VideoFormatTests` "a portrait clip is read as shown" with Cocoa error 512 after 60 s. The Mac had rebooted an hour before and `mediaanalysisd` was busy (load average 12–14). The five suites passed when rerun on their own (75 tests). |
| Full suite, run 2 | `swift test --skip-build` | 2155 tests passed, 1 known issue; 130 s |
| App layer | `swift test --skip-build --filter PhotoAppTests` × 20 | 20 of 20 passed (30 tests, 1.9–2.1 s) |
| App layer under load | the same × 15, with 14 `yes` loops on 14 cores (started and stopped by PID) | 15 of 15 passed (2.8–3.1 s) |
| Bundles | `Scripts/build-app.sh all` | both built and signed, no warnings |
| Scripted suite | `Scripts/test-app.sh` × 3 | 3 of 3: 7 scenarios passed, 33 s each (the new `failedsave` 5.0 s; the suite was about 28 s). Its log had the first pass's wording (`[Set Rating] … Your change couldn't be saved … undo history was cleared.`), then `SQLite error 13: database or disk is full`. No copy of the app left running; the real library (`~/Library/Application Support/Gus`) has no file changed since this session began |

The 35 app-layer runs bound a flake rate above about 1 in 12 at 95%; the
structural argument for the new tests: each makes its own library and its
own `SimulatedWriteFailures` on it (parallel tests share nothing), each
waits on the observed `failedSaveRestores` counter (no clock), and the
failures are counted commits, not timing. The libraries the failing-count
tests use start no background writer (sidecar writing is pinned off, no
volume refresh), so `failNext(1)` can only be taken by the test's own write.

**Fails without the fix.** A scratch copy (`git archive HEAD` into the
scratchpad) with `persist`'s failure path put back to `origin/develop`'s
(log, "Could not save the change: …") plus a bump of `failedSaveRestores`
so the tests' wait ends instead of hitting the time limit:

| Test | Without the fix | The assertions that fail |
|---|---|---|
| `aFailedCullingWriteRestoresTheCatalogsValuesAndEmptiesUndoAndRedo` | fails (4) | rating still the unsaved 3; undo and redo not empty; old warning text |
| `aFailedWriteFollowedByASuccessfulOneEndsWithTheModelEqualToTheCatalog` | fails (3) | A still shows 5; model ≠ catalog; undo not empty |
| `aBurstOfFailuresGivesOneWarningAndALaterFailureItsOwn` | fails (6) | old text, title; ratings unsaved; undo not empty; the second failure's photo |
| `aFailureInsideAnOpenUndoGroupEmptiesTheStackWhenTheGroupCloses` | fails (2) | rating unsaved; undo not empty |
| `aFailedChangeToASelectionKeepsTheSelection` | fails (2) | labels unsaved; undo not empty |
| `aFailedWriteToAPairRestoresBothHalves` | fails (3) | both halves still blue; undo not empty |
| `aFailedEditSaveRestoresTheSavedStackAndCachesNoPreviewOfIt` | fails (4) | editor keeps the unsaved 1.5; `showsLive` still on (the unsaved frame on screen); undo not empty |
| `aRefusedWriteOverAnUnreadableStackTurnsTheEditorOff` | fails (2) | editor still `.ready` with unsaved values; undo not empty |
| `aFailedKeywordChangeLeavesNoStepAndNoKeyword` | fails (1) | "Add Keyword" still on the undo stack |
| `aFailedAlbumChangeShowsTheCatalogsAlbum` | fails (3) | "Rename Album" and "Add to Album" still undoable (the name check also failed there, but only because the old path's own sidebar refresh hadn't run yet) |
| `aBatchChangeSkippingAnUnreadableStackRestoresNothing` | passes | by design: it guards existing behaviour (Decision 5) |

`MaskRasterCatalogTests.stackAndResultsTogether` uses the new
`setEditStack(…storing:)`, which doesn't exist on `origin/develop`; there the
result and the stack were two writes, and a failure of the first left the
second free to land (Decision 1).

## Review findings

From `code-review.md` (pass 1) and `review.md` (wording), 2026-12-15.

| # | Finding | What changed | Proof |
|---|---|---|---|
| C1 | A detection's results lost on the lens frame question's Change, or carried off by a waiting spot nudge's write | `rastersForNextSave` (taken by the next `apply`, emptied when `land` returned) replaced by `unsavedRasters`, by digest: `apply` takes the ones its stack names; they leave when that write succeeds or the session ends | `DetectionSaveTests` (2 tests, both run the real `land`); mutations below |
| C2 | The restore could put an old source's list over a newer reload's | `SavedState` notes the filter when the read starts; if it changed by the time the result is put in place, the restore reads again (C4 below replaced pass 1's skip) | `aSourceChangedDuringTheRestoreKeepsTheNewSourcesList`; mutation below |
| C3 | The wait for the chain and the second clear were untested (also M8, the clear at each failure) | The reviewer's held-chain test, plus one for a burst's clears | `theRestoreWaitsForQueuedWritesAndEmptiesUndoAgain`, `eachFailureOfABurstEmptiesUndoAtOnce`; mutations below |
| D1 | "undo history" collides with the History panel | Both strings: "… and Undo and Redo were cleared."; "The change", not "Your change" (D3) | String Catalog: old keys removed, new ones added; tests use `SaveFailureText`; `failedsave` greps the new line |
| D2 | The row's title could name the wrong step | Always `ActivityTitle.saveChanges`; `FailedSaveBurst.action` and the `undoActionName` read removed (no string of its own to remove) | Two tests now expect Save Changes; the scenario greps `[Save Changes]` |
| D6 | The guide's paragraph | Replaced with `review.md`'s text, "The History panel is not affected" kept: checked true. The panel lists saved changes only (an entry is added in the write's transaction, which a failed write rolls back), and the restore removes none; it re-reads the catalog (`historyChanged()`), which gives the same entries | `docs/USER_GUIDE.md`, Activity |
| D4, D5, D7 | Optional | No change, as directed | |

The C1 test can't drive the lens frame question itself: the question is an
`NSAlert`, and with no window (the tests have none) `WindowModal.run` calls
`runModal`, which blocks the test's main actor. Both C1 paths rest on the
same rule (results kept by digest until a write of a stack naming them
succeeds), which the two tests check through the real `land`: one shows the
results outlive the landing and its failed write (the lens path's need),
the other that a write of a stack not naming them leaves them alone.

**Evidence after the review fixes** (2026-12-15, same Mac):

| Check | Command | Result |
|---|---|---|
| Build | `swift build --build-tests` | clean, no new warnings |
| CI toolchain | `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3` | clean (incremental over the first pass's full build, which had only the two pre-existing warnings) |
| Tests on 26.3 | `… swift test --skip-build --scratch-path .build-xcode26.3 --filter "PhotoAppTests\|MaskRasterCatalogTests"` | 47 passed |
| Full suite | `swift test --skip-build` | 2155 tests in 272 suites passed, 1 known issue (#346), 127 s; then the 35 app-layer tests passed. No GPU, video-export or error-512 failure this time |
| App layer | `swift test --skip-build --filter PhotoAppTests` × 20 | 20 of 20 passed (35 tests, 2.0–2.3 s) |
| App layer under load | the same × 10, with 14 `yes` loops (started and stopped by PID) | 10 of 10 passed (3.1–3.2 s) |
| Bundles | `Scripts/build-app.sh all` | both built and signed |
| Scripted suite | `Scripts/test-app.sh` × 3 | 3 of 3: 7 scenarios passed, 32, 32 and 33 s; `failedsave` 5.0 s each, its one warning found by the scenario's grep. No copy of the app left running; nothing in the real library (`~/Library/Application Support/Gus`) changed during this pass |

The scripted warning, from `failedsave.out`:

```
debug-script: message [Save Changes] warning The change couldn't be saved. Photos are back to their saved values, and Undo and Redo were cleared.
SQLite error 13: database or disk is full
```

Determinism of the new tests: each has its own library and failure counter;
the held-chain and burst tests hold the chain with a `Gate` the test opens
(no clock), and poll by yielding only for state that is not observed
(`failedCommits`, `isRestoringAfterFailedSave`, a write having begun); the
one timing-sensitive check ("not restored yet") holds with the fix however
long the test waits. The source-change test waits for the new album's
selection (it comes after the album's write lands) and for no reload to be
under way before it starts, then changes the source from inside the
restore's read through the test seam (now `restoreDidReadList`). A first version of it skipped
that wait and could start from the album, passing without exercising the
path; the mutation run below caught that, and it was fixed before these
runs. The 30 app-layer runs above are of the fixed version.

**Mutations** (a `git archive HEAD` copy in the scratchpad; each run against
`FailedSaveTests` and `DetectionSaveTests`, 16 tests; unmutated: 16 of 16):

| Mutation | Caught by | Failing check |
|---|---|---|
| M1: the restore reads and applies at once (no `settled()`, no `writes.read`) | `theRestoreWaitsForQueuedWritesAndEmptiesUndoAgain` | restored before the held write ended; B shown unrated while the catalog has 2 |
| M2: no clear in `finishRestore` | `theRestoreWaitsForQueuedWritesAndEmptiesUndoAgain` | B's step still undoable |
| M8a: no clear at a burst's first failure | `eachFailureOfABurstEmptiesUndoAtOnce`, `theRestoreWaitsForQueuedWritesAndEmptiesUndoAgain` | A's (and C's) step undoable before the restore |
| M8b: no clear at a later failure of the burst | `eachFailureOfABurstEmptiesUndoAtOnce` | B's step undoable after its failure |
| C2: the list put in place whatever the source | `aSourceChangedDuringTheRestoreKeepsTheNewSourcesList` | All Photos' three photos and total over the album's one |
| C1: `land` drops the results when it returns (the lens path's loss) | `aFailedLandingStoresNeitherTheResultNorAStackNamingIt` | no result left waiting after the failed landing |
| C1: the first pass's rule (any write takes the results, `land` empties them) | both `DetectionSaveTests` | the nudge's failed write took the result; the stored stack names a digest with no row |
| C1: `develop`'s separate `storeMaskRaster` write put back | both `DetectionSaveTests` | the result's write failed, the stack's landed: the editor and the catalog keep a mask naming a missing row |
| C1: `apply` stores no results | both `DetectionSaveTests` | the stack names a digest with no row |

**Pass 2, C4** (code review pass 2). Pass 1's C2 fix skipped the list when
the filter or `reloadsStarted` changed during the read, trusting a reload to
come. `LibraryFilter` compares the raw search text, but a search edit
reloads only when its terms change: a space or a trailing comma changed the
filter, started no reload, and the burst ended with the warning shown and
the unsaved values still in the list.

- Fix (`LibraryModel.restoreAfterFailedSaves`): the read's `apply` checks
  the filter it was read for against the one shown and, if they differ,
  throws `StaleRestoreRead`; `readUntilCurrent` reads again through
  `writes.read`. `reloadsStarted` is no longer compared and `SavedState`
  no longer records it. So the list is always read for the filter shown and
  after the last write, and it goes in place in the same main-actor step
  that empties undo, ends the burst and posts the warning: the warning can't
  come before the list is right, and `await writes` (which waits for the
  burst) can't pass early.
- Why not the reviewer's candidate (`reloadItems(keepFocus: true)` when the
  list is skipped): it closes the gap, but the warning and the burst's end
  would come before that reload applies, and a plain reload keeps only the
  focused photo selected. Comparing search terms instead of the raw text
  would also close it, but would still rely on another path's reload to
  come; reading again doesn't depend on whether one does.
- A reload some change started during the read (a source change, a pair
  switch) still runs; it reads through the chain too, so whichever applies
  last shows the catalog's list. Selection and focus: the restore keeps them
  by version id as before (`replaceItems`); if that other reload applies
  after the restore, it keeps only the focused photo selected, as noted under
  the review's Not filed. This fix doesn't change that.
- Test: `aSearchEditWithoutANewTermDuringTheRestoreStillRestoresTheList`
  (the reviewer's probe: the hook sets `searchText = " "` mid-read). Without
  the fix (`4a29a31`'s `LibraryModel`, in a scratch copy): failed 3 of 3 (A
  still shows 5 stars; shown ≠ stored). With the stale check removed from
  the fixed code, `aSourceChangedDuringTheRestoreKeepsTheNewSourcesList`
  fails (All Photos' list over the album's). Fixed: 17 of 17.
- Evidence: `swift build --build-tests` clean; `swift test --filter
  PhotoAppTests` 5 of 5 plain (36 tests, 2.2 s) and 5 of 5 with 14 `yes`
  loops (3.2–3.4 s, loops started and stopped by PID); `Scripts/test-app.sh`
  7 of 7 scenarios passed, 33 s (`failedsave` 4.9 s), no copy of the app left running. Full suite not rerun: only the restore in
  `LibraryModel` and its tests changed.

**Pass 3, C5** (code review pass 3). Pass 2 dropped the reload count from
the stale check, so a read was current whenever the filter was unchanged.
But imports write the catalog outside the write chain (which `writes.read`
can't see) and then reload: every 1.5 s on All Photos during a long import
and at its end. A reload that began during the restore's read could list
photos the restore's read missed, and the restore then put its older list
over it; the new photos and the total vanished until the next reload.

- Fix: `SavedState` records `reloadsStarted` again, and the read's `apply`
  throws `StaleRestoreRead` when it or the filter changed, so
  `readUntilCurrent` reads again after that reload began (and after every
  commit it saw). The seam moved from before the read to after it
  (`restoreWillReadList` became `restoreDidReadList`): the C2 and C4 tests
  change the source or search there, which the stale check catches the same
  way, and it is the only point where this race can be driven.
- Test: `aReloadBegunDuringTheRestoreKeepsWhatItRead`. In the seam the test
  does what an import does: `model.importer.importFolder` adds D.JPG to the
  catalog directly, then `reloadItems(keepFocus: true)` (the live refresh's
  call) and waits for its list of four. After the restore: four photos,
  total 4, A at the catalog's rating, focus on A, undo empty. Without the
  fix (the reload check removed, pass 2's rule; scratch copy): failed 3 of 3
  (three photos, total 3). With no stale check at all: it and
  `aSourceChangedDuringTheRestoreKeepsTheNewSourcesList` fail. Fixed: 18 of
  18 FailedSave and DetectionSave tests.
- Other writers outside the chain, and whether the check covers them:
  - Folder import (Add Folders): live refresh and end reload, or a switch
    to the new project: the reload count, or the filter. Covered (the test).
  - Copying import (import window), `didFinishCopyImport`: a reload or a
    switch to the project. Covered.
  - Removal from the library, Duplicate, a merge: their writes are queued
    on the chain (`writes.enqueue`), so `writes.read` itself reads again;
    the list changes they make after (`reloadItems`, `replaceItems`) come
    after that. Covered.
  - Resolving outside changes (Changed on Disk): `persist` and then a
    reload. Covered by both.
  - Sidecar sync: writes sidecar files and its own bookkeeping, and only
    counts outside changes (`refreshDiskChanges`); it doesn't change listed
    values or reload. Nothing to cover.
  - Metadata refresh (`refreshStaleMetadata`): writes metadata outside the
    chain and starts no reload (the list shows it at the next reload, as
    before this branch). The restore's read includes whatever it committed;
    no list newer than the restore's can come from it. Nothing to cover.
  - Suggestions landing (`storeSuggestions`): not in the list; bumps the
    suggestions' revision only. Nothing to cover.
  - Volume availability (`refreshVolumeAvailability`): offline state comes
    from the in-memory `onlineVolumeIDs`, not the list. Nothing to cover.
  - Publish (folder map, choices, presets): not list data. Nothing to cover.
  - Launch-time mask raster cleanup: on the chain (`persist`). Covered.
  - `photocli`: can't write while the app holds the library lock.
- Termination during a long import: each turn is a real catalog read
  through the chain, never a spin, and it ends at the first read no reload
  overtook. Live refreshes start at most once per 1.5 s, so the restore
  finishes once one read fits between two of them. The list query takes
  4.4 ms at 10k versions and 24.6 ms at 50k (`docs/PROFILING.md`, All
  Photos), so normally the first or second read finishes. Only a read longer
  than 1.5 s (a list of millions, or a disk stalled under the import) could
  be overtaken every time; then the warning and the editor's restore wait
  until the import's last reload, and the list itself is still right
  meanwhile, since each live refresh reads the catalog through the chain.
  I don't think that needs more; if it ever does, the smallest remedy is to
  stop re-reading after a few turns overtaken by a reload of the same
  filter and leave the list to that reload (it began after the failed write
  had settled, so it lists the catalog), accepting that the warning may come
  a moment before that reload's list.
- Evidence: `swift build --build-tests` clean; `swift test --filter
  PhotoAppTests` 5 of 5 plain (37 tests, 2.1–2.2 s) and 5 of 5 with 14
  `yes` loops (3.4 s, loops started and stopped by PID);
  `Scripts/test-app.sh` 7 of 7, 32 s (`failedsave` 4.8 s), no copy of the
  app left running.

**QA findings Q1 to Q4** (`qa.md`). Test-only, apart from two comments in
`LibraryModel` (Q3); no behaviour changed. The scratch library can now hold a
one-second 64×32 H.264 clip (`ScratchLibrary.Master.video`,
`SyntheticVideo` from PhotoFixtures).

| # | Test | QA's break it now catches |
|---|---|---|
| Q1 | `aFailedTrimShowsTheStoredTrimAgain`: a video opened in the video editor, an in point saved, an out point whose save fails; after the restore the editor's trim and stored stack are the catalog's (the in point alone) | `video.restoreSaved` removed from `finishRestore`: fails (`video.trim == saved`, `storedStack.hasSameContent(stored)`) |
| Q2 | `theRestoreAsksInfoSuggestionsAndHistoryToReadAgain`: the Info tab's, the suggestions' and History's revisions move on a restore after a failed rating | the three bumps removed: fails (all three revision expectations) |
| Q3 | none: see below | |
| Q4 | `aGestureOverSavedValuesIsLeftAloneWhenAnotherSaveFails`: a drag (0.9) under way over a saved exposure (0.5) while a rating fails; after the restore the drag's values are still on screen and live, the saved ones unchanged | the "saved values differ" guard removed from `AdjustmentEditor.restoreSaved`: fails (`exposure.ev == 0.9`, `showsLive`) |

- **Q2, the field itself:** `MetadataTextField.restoreRevision` acts in
  `updateNSView`, which needs SwiftUI's context and a window; it stays a
  manual check (P1).
- **Q3:** I found no path where only the restore's own reads make the
  sidebar or the total right. Every caller that shows a sidebar change
  before its write reads that part again after the write, failed or not:
  album rename (`refreshSidebar`), project rename (`refreshProjects`), new
  album and smart album, membership (`membershipChanged`), keywords,
  culling counts (`scheduleSidebarRefresh`). No caller changes the list's
  length before its write (culling edits items in place; Duplicate, merge
  and removal change it only after theirs), so `replaceItems` already keeps
  the total. I kept both reads as defence in depth, with a comment saying
  so, rather than remove them: the burden of proof for "no path needs them"
  covers callers not yet written, and they cost one sidebar read and one
  count per restore.
- **Q4's crop case:** an open crop keeps its rectangle in the crop session,
  which `catalogChanged` doesn't touch, so with or without the guard it
  survives; a test of it could not fail under the break, so it isn't one.
- Evidence: mutations run in a scratch copy of 3f7bcb8 (`qa-gaps-399-r5`) against
  `swift test --filter PhotoAppTests`: baseline 40/40 passed; each break above
  failed only its test.
  - `swift build --build-tests`: clean, no warnings.
  - `swift test --filter PhotoAppTests` 10 runs, 40 tests each, all passed:
    5 idle (2.23 to 2.29 s), 5 under 14 `yes` loops (3.47 to 3.66 s).
  - Xcode 26.3 (`DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer
    swift build --build-tests --scratch-path .build-xcode26.3`): Build
    complete (17.62 s), no warnings; PhotoAppTests under it: 40 passed.
  - Full `swift test`: not required (the production change is comments only,
    no fixture changed). A run made anyway passed 2279 tests and then hung in
    video export (`Transcode.pump`, `export.audio`, the same hang code review
    hit in pass 1, in code this branch doesn't touch); the coordinator
    stopped it. Its only failures are exceeded time limits (600 s) in the video
    suites caught behind the hang (VideoAudioExportTests, VideoFormatTests,
    VideoLookTests, VideoLoupeLookTests, HDRVideoTests); none elsewhere.
  - `Scripts/test-app.sh` (unchanged this round, run once): 7 passed, 0
    failed (32 s); `failedsave` 4.8 s; no app left running.
  - No `test-app.sh` step for the video trim: the unit test is the
    requirement, and the suite's time is kept.

## Design questions

Answered in `review.md` (D1 to D7) and applied: the text is "The change
couldn't be saved. Photos are back to their saved values, and Undo and Redo
were cleared." (several: "%lld changes couldn't be saved. …"), the row is
always titled Save Changes, and the guide's paragraph is the designer's.
None open.

## Requirements issues

None.

## README

`README.md` line 407 says `Scripts/test-app.sh` runs "six scripted scenarios
(launch, checks, culling, editor, refusal, export)": there are seven now,
with `failedsave` (a save that fails, as on a full disk). No build command
or requirement changed.

## For the product manager (SCOPE)

`docs/SCOPE.md` could say, under the library window's saving and undo: a
change that can't be saved is undone in the window (the catalog wins), undo
history is cleared, and Activity gives one warning per burst of failures;
changes queued behind it still save. Not edited here.

## Manual checks (for a person)

- The Info tab's Metadata field: type a title with writes failing
  (`failwrites all` in a scripted launch, then type in the field and press
  Return): after the warning the field shows the saved title again. Not
  scriptable: the script's `metadata` command goes through the model, not the
  field.
- The warning row in the Activity popover reads well with its second line
  (the popover is a glass pane, so `snapshot` can't show it).

## Not filed

- First full run's rendering failures under load right after a reboot (see
  Evidence): not reproduced on the second run or in isolation; no code here
  touches rendering. Worth watching only if it recurs.
- Activity merges a message identical to an earlier one (same text and
  title): a second burst with the same text and reason moves the row rather
  than adding one. By design of `ActivityLog`.
- If the person leaves a photo before the restore runs, `pruneRenditions`
  keeps the unsaved hash's renditions (none exist) and drops the saved one's
  from the cache, which is rendered again on demand: a little rework, no
  wrong picture.
- The lens frame question, if up during a restore, stays up; its answer then
  changes nothing.
- Delete Keyword's move of the sidebar to All Photos is not undone by a
  failed delete (Decision 4).

## Open questions

None blocking. The wording is for the designer (Design questions, 1).
