Issue: #399 · Complexity: Hard

# A failed catalog write leaves the grid and undo stack out of step: status

Owner: swift-macos-engineer. Branch `bug/persist-failure-rollback`, from
`origin/develop` at `2d9ee0f`.

**Status: Done.** Next: code-reviewer (opus: the undo and `persist` chain is
a risk area), the apple-ui-designer for the warning's wording (see Design
questions), then qa-tester, then the owner's sign-off.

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
their saved values, and undo history was cleared. Every caller of the shared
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
(11 tests; table under Evidence) and the `failedsave` scenario of
`Scripts/test-app.sh`.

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
  the warning's text.
- `Sources/PhotoApp/Model/AdjustmentEditor.swift`: `restoreSaved` puts the
  open photo back to its stored stack when its saved values differ (the
  existing `catalogChanged` path), keeps an open crop over them, and turns
  editing off when the stored stack can't be read. `apply` saves a landing
  detection's results with its stack (`rastersForNextSave`).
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
- Tests: `Tests/PhotoAppTests/FailedSaveTests.swift` (new, 11 tests);
  `MaskRasterCatalogTests.stackAndResultsTogether`; `Scripts/test-app.sh`
  scenario `failedsave`.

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
  stack is never saved without its result. A result no stack ends up naming
  (the mask limits refused it, an Update that changed nothing) now stays in
  memory only instead of being stored and cleaned up at the next launch.
  This also removes the reason `removeUnreferencedMaskRasters` had to be on
  the chain (it stays there, harmless).

No owner decision was needed.

**2. A burst: one restore, one warning.** A burst runs from the first
failure until the restore puts the window back (`finishRestore`). A failure
in that time only counts (`FailedSaveBurst.count`); the restore runs once
the chain is idle, so it comes after every write queued meanwhile, failed or
not. The warning counts the failures ("5 changes couldn't be saved…") and is
titled with the failed step's undo name for one failure, "Save Changes" for
several. A failure after the restore is a new burst with its own restore and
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
  even when it saved; the warning says undo history was cleared.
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
  total ("87 of 4,623") is read again.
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

All on this Mac (M4 Pro, macOS 27.3), 2026-12-15.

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
| Scripted suite | `Scripts/test-app.sh` × 3 | 3 of 3: 7 scenarios passed, 33 s each (the new `failedsave` 5.0 s; the suite was about 28 s). Its log has `debug-script: message [Set Rating] warning Your change couldn't be saved. Photos are back to their saved values, and undo history was cleared.` then `SQLite error 13: database or disk is full`. No copy of the app left running; the real library (`~/Library/Application Support/Gus`) has no file changed since this session began |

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

## Design questions

For the apple-ui-designer:

1. **The warning's wording** (owner's ruling 2: no alert, clearer text). Proposed, as Activity's first line (VoiceOver
   hears only this line), with the system's reason on a second line (for example "SQLite error 13: database or disk
   is full"):
   - one failure: "Your change couldn't be saved. Photos are back to their saved values, and undo history was cleared."
   - several in a row: "%lld changes couldn't be saved. Photos are back to their saved values, and undo history was
     cleared." (the count is always 2 or more, so no plural forms)
   - Row title: the failed step's undo name ("Set Rating") for one failure, "Save Changes" for several (the existing
     `ActivityTitle.saveChanges`).

   "Photos" also covers changes that aren't to a photo (an album or project rename, a smart album); options: keep
   "Photos" (owner's wording), or a neutral "Everything is back to its saved state". Recommendation: keep "Photos",
   since nearly every failing write is to photos. The reason line is SQLite's English text; it was already shown the
   same way before.
2. Nothing else in the UI changed: no new control, no alert, no layout.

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
