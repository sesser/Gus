Issue: #404 · Complexity: Hard

# Split state out of LibraryModel and AdjustmentEditor: proposal

Status: Done: part 3 of 3, the background work (steps L0 and L4 to L6), on
`feature/split-library-model-part3`. Part 1 (the editor, E0 to E3) merged as
#414, part 2 (the library panels, L0 to L3) as #416.

## Owner's rulings (2026-12-15, recorded on #404)

1. F1 was fixed first, as its own bug: #409, merged to `develop` as
   `2c25e92`. `finishSession()` now cancels the refinement and clears
   `selectedMaskID` and `pickingFringeSlot` before the render-state reset.
   Its tests are `Tests/PhotoAppTests/EditorLiveModeLeakTests.swift`, with the
   hooks `debugHasPendingRender` and `debugRefinement`. The split keeps that
   fix, and those four tests stay green unchanged.
2. `PhotoVisit` is an `@Observable` class, replaced whole in `endVisit()`
   (Q2).
3. Three pull requests. This one is the editor only ("Part of #404"). L1 to L6
   are not touched in this part (Q3).
4. The scope is the six models L1 to L6. The sidebar lists (L7) and the
   preferences (L8) stay in `LibraryModel` (Q4).

Part 1 started 2026-12-16, after merging `origin/develop` (which brings #409
and #410) into this branch.

## Part 1: the editor (E0 to E3)

### Commits

| Step | Commit | What |
|------|--------|------|
| Merge | `b31212b` | `origin/develop` merged (no rebase): #409, #410, #411 |
| Status | `77d7f4f` | The owner's rulings recorded |
| E0 | `6f4c1e9` | `Tests/PhotoAppTests/EditorVisitTests.swift`: the characterisation tests, green on the unsplit editor |
| E1 | `749e1dc` | New `Sources/PhotoApp/Model/PhotoVisit.swift` with the 94 per-photo properties that have no didSet; forwarding properties on the editor |
| E2 | `cd82d38` | The 10 didSet properties into the visit, with setter handlers; `finishSession()` becomes `endVisit()`; `apply` captures its visit |
| E3 | `2781212` | The hand reset deleted; `PhotoVisit.cancelAll()`; the Mirror allowlist test (E-T13) |

### What the split looks like

- `PhotoVisit` (`@MainActor @Observable final class`) holds 104 properties,
  grouped (the file, values, rendering, hover preview, crop, masks and
  detection, camera mattes, spots, maps, fringes and alignment, auto and
  machine learning), with the same initial values and the same
  `@ObservationIgnored` marks they had on the editor. The editor holds
  `private(set) var visit = PhotoVisit()`.
- The editor keeps 32 stored properties, every one of them listed with its
  reason in E-T13: dependencies, `state`, `item`, `loads`, the counters
  (`frameRevision`, `mapRefineGeneration`, `lensKernelsRevision`), the
  loupe's settings, `lastInputDate`, preferences, `unavailableRequests`, the
  detection results cache, `cropsWhenReady`, `isAskingLensFrame`, the debug
  settings and counters.
- **One deviation from 1.2:** every moved property keeps a forwarding
  property on the editor, and the editor's own files use those too (not
  `visit.x`). Rewriting about 1,200 internal references (in the editor and its extension files) would have made the
  diff unreviewable for no behavior; the forwarders are one indirection each.
  The 10 with a didSet store into the visit and then run the same body as
  before (`let oldValue = visit.x; visit.x = newValue; …`).
- **One deviation from section 3:** E1 kept the hand reset (followed by
  `visit = PhotoVisit()`), and E3 removed it, so that E1 and E2 were each a
  pure move with the old reset still in force.
- `endVisit()` now: (1) `commitSpotNudge()` (R1); (2) `endOverlayFlash()`
  (R2), `sharpeningMap.end()` (R3), and the Show Original input note (R9,
  below); (3) `pruneRenditions()` (R4); (4) `visit.cancelAll()` (R5) and
  `mapRefineGeneration += 1`; (5) `visit = PhotoVisit()`, then the overlay the
  map suspended comes back, with the render it asks for dropped as before.
  `follow` no longer resets `isPreviewing`, `previewValues`, `isRaw`,
  `usesFallbackDecoder`, `whiteBalanceControls` and `sourceIsMonochrome`:
  the new visit starts with those values.
- `PhotoVisit.cancelAll()` cancels its 21 tasks and 5 render tokens (the
  pending render's token included).

### Results (2026-12-16, after E3 at `2781212`)

| What | Command | Result |
|------|---------|--------|
| Build with tests, selected Xcode (`/Applications/Xcode.app`) | `swift build --build-tests` | Clean after each of E0 to E3. Only the two warnings already there (`SmartAlbumTests.swift:165`, `VirtualCopiesTests.swift:170`) |
| CI toolchain build | `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3` | "Build complete! (86.83s)", exit 0; the same two warnings only |
| App-layer tests | `swift test --filter PhotoAppTests` | 56 tests in 8 suites passed, 5 runs in a row (3.36 to 3.46 s), then 3 runs in a row with 28 CPU-bound processes on 14 cores (9.97 to 10.76 s). Also green after E1 and E2 (2 runs each) |
| Full suite, run 1 | `perl -e 'alarm 1500; exec @ARGV' swift test` | **Hung in the video tests (#376).** 48 tests hit the 600 s time limit, all in `HDRVideoTests`, `VideoAudioExportTests`, `VideoFormatTests`, `VideoLookTests`, `VideoLoupeLookTests` (PhotoCoreTests); 2,098 passed, no other failure. I killed my own `swiftpm-testing-helper` (PID 99070, this worktree's `.build`) after about 16 minutes; PhotoAppTests in that run: 56 passed |
| Full suite, run 2 | same | "Test run with 2155 tests in 272 suites passed after 125.941 seconds with 1 known issue." PhotoAppTests: "56 tests in 8 suites passed after 3.496 seconds." Exit 0 |
| Bundle | `Scripts/build-app.sh` | Exit 0; release build 137 s; signed; `vtool`: minos 15.0, sdk 27.3 |
| Scripted checks | `Scripts/test-app.sh --bundle build/Gus.app` | "7 passed, 0 failed (33 s)": launch, checks, culling, editor, refusal, export, failedsave |

No `PreviewCacheKey` bump, no golden change, no new strings.

### Side effects of the old hand reset, and where each went

Checked handler by handler (1.3) for anything that reaches state outside the
visit, since only that would be lost by replacing it:

| Old reset | Reaches outside the visit | Now |
|-----------|---------------------------|-----|
| `isEditingSpots = false` | Saves a waiting nudge (R1) | Explicit, first. It used to run after the session was dropped; now it runs while the session is up, so a nudge whose last frame was a draft asks for a full-quality render, which `cancelAll` stops at once. Nothing reaches the screen or the cache (the save's frame hand-off runs after the write, when the visit is gone, as before) |
| `endOverlayFlash()`, `sharpeningMap.end()` | `showsMaskOverlay` (R2, R3) | Explicit, as before |
| `stopMapRefinement()` | `mapRefineGeneration += 1` (a cancelled refinement's spinner checks it) | Explicit |
| `showsOriginal = false` | `noteInput()` sets `lastInputDate` when Show Original was on | Kept: `if showsOriginal, state == .ready { lastInputDate = Date() }` |
| `selectedMaskID = nil`, `pickingFringeSlot = nil` | A render for the photo being left (F1, fixed by #409) | Gone with the handlers; `cancelAll` cancels the refinement token #409's tests check |
| `adjustments = Adjustments()` | `loadDetectionResults`, `reportUnreadableCameraMattes`, `cancelUpdateIfCoveredChanged` on an empty stack: each returns at once | Gone (R6) |
| `loupeAwaitsFullRendition`, `loupeLoadsFullRendition`, `isBrushing`, `isSamplingColor` | Nothing (the debug counter counts only waits that start) | Gone (R10) |
| `cancelDetection(announcing: false)` | Nothing (no announcement) | Its task is cancelled by `cancelAll` |

### The F-items

| # | Disposition |
|---|-------------|
| F1 | Fixed by #409 before the split. Without the hand reset the cause is gone: replacing the visit runs no handler. `EditorLiveModeLeakTests` (4 tests) unchanged and green at every step |
| F2 | `hoverAlignmentTask` is cancelled on leaving (from E1, by `cancelAll` in E3). E-T15 checks that `cancelAll` cancels it; leaving with a hovered preset still measuring is not run end to end (it needs a raw held mid-measurement) |
| F3 | `spotSourceTask` is cancelled on leaving, as F2; E-T15 checks it |
| F4 | Partly. `lastFrameWasInteractive` and `wholeFrameIsInteractive` start fresh with the new visit. `renderingInteractive` does not by construction: the cancelled render loop's `defer { renderingInteractive = false }` still runs after the visit is replaced and writes the new visit's field, as it wrote the reset field before. Unchanged behavior; see Not filed |
| F5 | Unchanged, as ruled (`cropsWhenReady` stays on the editor) |
| F6 | `restoreSaved`'s failure path goes through `endVisit()`, so `isPreviewing`, `previewValues` and `previewRestoresCache` go with the visit. No visible effect, as found before |

### Tests

`Tests/PhotoAppTests/EditorVisitTests.swift`, suite "Leaving a photo in the
editor" (14 tests):

| Test | Name | Notes |
|------|------|-------|
| E-T1 | `aWaitingSpotNudgeIsSavedToThePhotoLeft` | One "Move Spot" step; its undo puts the spot back |
| E-T2 | `leavingDuringADragSavesNothing` | No write queued, no registration |
| E-T3 | `leavingWithTheMapShownBringsTheOverlayBack` | Also no live mode, no pending render, the map's input freed |
| E-T4 | `leavingDuringAnOverlayFlashLeavesTheOverlayOff` | Flash started with `flashOverlay(on:)` directly, not through a detection |
| E-T5, E-T6 | `EditorLiveModeLeakTests` (#409) | Not duplicated |
| E-T7 | `leavingWhileAutoToneMeasuresAppliesNothing` | A guard on the result, not a proof of the timing: the measurement may finish before or after leaving |
| E-T8 | `leavingWhileADetectionRunsAddsNothing` | `DebugMaskDetector(mode: .hang)` instead of a `Gate`. Since code review C1, it also checks that the detection's task is cancelled |
| E-T9 | `preferencesAndCountersOutliveThePhoto` | Also the loupe's settings, the detector, `debugFailsSamplePixels`; `spotTemplate` compared, not changed (it writes the defaults) |
| E-T10 | `followingTheSamePhotoKeepsTheVisit` | |
| E-T11 | `aPhotoOpenedAgainBeforeItsSaveLandsShowsTheSave` | The chain held by a `Gate` through `persist` |
| E-T12 | `afterAnUnreadableStackTheNextPhotoEditsNormally` | |
| E-T13 | `theEditorHoldsOnlyWhatOutlivesAVisit` | Mirror over the editor: its stored properties must equal the list, both ways |
| E-T14 (new) | `leavingDeletesTheRenditionsOfIntermediateEdits` | R4: the intermediate edit's disk rendition goes, the unedited and the last stay |
| E-T15 (C1, C3) | `endingAVisitCancelsEveryTaskAndToken` | Sets every task and render token on a `PhotoVisit`, calls `cancelAll`, then reads the visit back by reflection. 26 must be set and cancelled: every `Task<Void, Never>?`, the sample-pixel task, every `RenderCancellation?`, the nudge's task (`spotNudge`, a tuple) and the pending render's token (`pendingRender`, a tuple). Any other property whose type name contains `Task<` or `RenderCancellation` (in an optional, a tuple or a collection) fails the test until a branch handles it. Not covered: a task held inside another type whose name doesn't say so (a struct or class with a task field) |
| E-T16 (C2) | `aQueuedSaveClearsItsOwnVisitAndDoesNotKeepIt` | The chain is held by a `Gate`, and a detection lands on A, so its save waits. Then B opens. A's visit is released at once (a `weak` reference is nil). B is then given the same result digest as waiting: after A's save lands, the result is stored, and B's entry is still there |

### Code review (`code-review.md`, 2026-12-16)

| # | Finding | Answer |
|---|---------|--------|
| C1 (Should fix) | No test checked that leaving a photo cancels the visit's tasks | Fixed: E-T8 checks the detection's task, and the new E-T15 covers every task and token of the visit. Mutation: the reviewer's own (`_ = tasks` in place of the cancel loop and `samplePixelsTask?.cancel()`) gives "Test run with 58 tests in 8 suites failed after 3.575 seconds with 22 issues": 21 in E-T15 (`Expectation failed: task?.isCancelled == true`, and so on) and 1 in E-T8 (`EditorVisitTests.swift:168:13: Expectation failed: detection.isCancelled`). Reverted |
| C2 (Nit) | `apply`'s `[weak self, visit]` keeps the visit it left alive until its write runs | Fixed: `[weak self, weak visit]` and `visit?.unsavedRasters[…] = nil`. E-T16 pins both halves without a sleep. Mutation `self?.unsavedRasters`: "58 tests … failed … with 1 issue", `EditorVisitTests.swift:468:13: Expectation failed: editor.unsavedRasters[digest] != nil`. Mutation back to a strong `visit`: "… with 1 issue", `EditorVisitTests.swift:461:13: Expectation failed: left == nil`. Both reverted. With the weak capture, A's visit is gone when its save lands, so the test shows that B's entry stays, not that A's goes; nothing is left to read A's |
| C3 (Nit, pass 2) | E-T15's comment and row claimed any task or token added to the visit fails it; a `Task<Bool, Never>?` or a task in a tuple passed | Fixed (test only): the two tuples are handled by name, and any other property whose type name contains `Task<` or `RenderCancellation` is an `Issue.record`. The comment and the E-T15 row say what is still not seen. Mutation (an uncancelled `mutationBoolTask: Task<Bool, Never>?` and `mutationPair: (name: String, task: Task<Void, Never>)?` added to `PhotoVisit`): "✘ Test run with 14 tests in 1 suite failed after 1.207 seconds with 2 issues.", the issues "mutationBoolTask: Optional<Task<Bool, Never>> holds a task or token this test does not handle" and "mutationPair: Optional<(name: String, task: Task<(), Never>)> holds a task or token this test does not handle". Reverted. The C1 mutation still fails it ("… with 22 issues"). After the fix: PhotoAppTests "58 tests in 8 suites passed", 3 runs; the Xcode 26.3 test build "Build complete! (8.84s)" |

After the fixes: `swift build --build-tests` clean. PhotoAppTests: "58 tests in 8 suites passed", 5 runs (3.45 to 3.54 s) plus 3 runs with 28 CPU-bound processes (10.12 to 10.54 s). The Xcode 26.3 test build (`--scratch-path .build-xcode26.3`): "Build complete! (11.72s)", exit 0. `Scripts/build-app.sh`: exit 0 (release build 127 s). `Scripts/test-app.sh --bundle build/Gus.app`: "7 passed, 0 failed (33 s)". The full `swift test` was not run again: only `AdjustmentEditor.swift` (one capture) and the app tests changed since run 2 below.

**Determinism.** Every wait is on a condition (`waitUntil` on observed state,
`pollUntil` on the unobserved `frame` and `isRenderSettled`, the chain's
`settle`), never a sleep. E-T10 first used `waitUntil` on `frame` (unobserved)
and hit the 60 s limit; it polls now. Evidence: PhotoAppTests passed 5 runs in
a row unloaded and 3 in a row with 28 CPU-bound processes on 14 cores (results
below). E-T7 is timing-dependent in what it exercises (see above), not in
whether it passes.

The proposal below was written against `origin/develop` at `e68d1b0` (which
includes #399's failed-save restore in `LibraryModel`, `AdjustmentEditor` and
`VideoEditor`).

## Part 2: the library panels (L0 to L3)

Started 2026-12-16 on `feature/split-library-model-part2`, cut from
`origin/develop` at `7d4f224` (#414 merged). Scope as ruled: L1, L2 and L3,
each a `let` on `LibraryModel`; L4 to L6 are part 3.

### Commits

| Step | Commit | What |
|------|--------|------|
| L0 | `9bff589` | `Tests/PhotoAppTests/LibraryPanelTests.swift`: 11 characterisation tests in 3 suites, green on the unsplit model |
| L1 | `bbb3095` | New `HistoryPanelModel.swift`; `HistoryActions.swift` keeps `EditHistoryList`, the `historyChanged()` forwarder and `revertHistory(to:)` |
| L2 | `2902134` | New `PresetLibraryModel.swift`; `PresetActions.swift` keeps applying and previewing presets |
| L3 | `e9e11f7` | New `LoupeDisplayModel.swift`; `ComparisonActions` and `reconcileComparison` call `comparisonEnded()` and `forgetComparisonPane(_:)` |

`LibraryModel.swift` goes from 2154 to 2071 lines; 31 files change in all
(+996, −567, including the tests and this file).

### What each model owns

Each is a `@MainActor @Observable final class`, a `let` on `LibraryModel`
made with it, and reaches the window through `@ObservationIgnored weak var
library` (as `ExportModel` and `MergeModel` do) where it needs to.

- **`history` (`HistoryPanelModel`)**: `isExpanded` (was `showsHistory`, same
  defaults key `inspector.showsHistory`), `list` (was `history`), `revision`
  (was `historyRevision`), `wantsKeyboard` (was `historyWantsKeyboard`);
  `state` (was `historyPanelState`), `canShow`, `isOpen`, `toggle()` (was
  `toggleHistory`), `changed()`, `load(forVersion:)` (was `loadHistory`).
  `revertHistory(to:)` stays on `LibraryModel` (an edit through the editor or
  the video editor). `historyChanged()` stays as a one-line forwarder, so
  `AdjustmentEditor`, `VideoEditor`, `finishRestore` and the batch writes
  call it as before.
- **`presetLibrary` (`PresetLibraryModel`)**: `presets` (was
  `adjustmentPresets`), `importReport` (was `presetImportReport`),
  `managerPage` (was `presetManagerPage`), `pendingImports` and
  `importChain` (were `pendingPresetImports` and `presetImportChain`);
  `refresh()`, `collections`, `collectionNames`, `save`, `promptToSave`,
  `update`, `delete`, `renameCollection`, `deleteCollection`, `fileTypes`,
  `isImporting`, `chooseImport()`, `importPresets(_:showsSummary:)`,
  `summary(of:)`, `exportPresets`, `write(_:to:)`. Stay on `LibraryModel`:
  applying and previewing (`applyAdjustmentPreset` and the rest),
  `focusedAdjustments()` (now internal, so the model can read it),
  `canSaveAdjustmentPreset`, `presetImportSummary` and `presetSheetWaits`
  (the one-sheet rule in `LibraryModal`, as the proposal's 2.2 says; the
  matrix in 2.1 had counted `presetSheetWaits` among the six).
  `PresetText` stays in `PresetActions.swift`, which `PresetPackTableTests`
  reads for its keys.
- **`loupeDisplay` (`LoupeDisplayModel`)**, which needs no reference to the
  library: `zoom` (was `loupeZoom`), `hdrHeadroom`, `hdrStatus`,
  `hdrSpinner`, `histogramIsHDR`, `fitCount` (were `loupeHDRHeadroom` and so
  on), `comparisonHDRHeadroom`, `comparisonHDRStatus`,
  `comparisonHDRSpinner`, `comparisonHDRHistogram`, the gain-map memo (`noteGainMap`,
  `knowsGainMap`, `gainMapKnown`), `displayHeadrooms` and the debug
  overrides, `gainMapReport` (was `loupeGainMapReport`). New:
  `comparisonEnded()` (the three clears that were written out at four
  sites) and `forgetComparisonPane(_:)` (replacing the active pane). The
  `@ObservationIgnored` marks moved as they were.

Names: the proposal wrote `display.comparisonEnded()` as an illustration; the
property is `loupeDisplay`, beside `history` and `presetLibrary`, because
`display` alone reads like the screen. The proposal's non-goal "forwarding
properties keep every view's spelling" was written for the editor; for the
library panels the callers (views, menus, debug commands) read the new
model directly, with no forwarding properties, as `export.` and `merge.` do.
`LibraryMenuContext` keeps its own field `loupeZoom`. No defaults key,
debug-script command, string or catalog call changed.

### Behavior

The same, as far as the tests and the scripted checks show. The only new
paths are `library == nil` guards in `HistoryPanelModel` and
`PresetLibraryModel` (`state` is `.absent`,
`write(_:to:)` throws `CocoaError(.fileWriteUnknown)`, the other methods
return), which cannot happen: the library owns the models and sets
`library` in its `init`.

### Tests (L0, `Tests/PhotoAppTests/LibraryPanelTests.swift`)

Each suite has `.timeLimit(.minutes(10))`; each waits with `waitUntil` on
observed properties only.

| Suite | Test | Pins (L-T) |
|-------|------|------------|
| The History panel | `anEditIsListedAndARevertIsOneUndoStep` | L-T1: an edit bumps the revision; the load lists Contrast, Exposure; reverting to Exposure is one undo step, named as the menu names it, listed first; undo brings Contrast back |
| | `showAndHideHistory` | L-T1: outside the loupe the toggle does nothing; in the loupe it shows the inspector, expands, and asks for the keyboard; again collapses, keeps the inspector and drops the request |
| | `aListIsKeptForThePhotoItWasReadFor` | The list read for one photo is not shown for another; a failed read (the scratch catalog's `editHistory` table renamed away, so SQLite answers "no such table") leaves the list empty and failed, and the panel `.unavailable(.failed)`; a later read replaces it (C5) |
| The preset library | `importingAPresetFileListsItAndShowsTheSummary` | L-T2: listed, summary alert, no report, List page, no sheet |
| | `importingAPackOpensTheReport` | L-T2: a pack opens the Import Report page in the manager |
| | `aPackReportWaitsForTheExportSheet` | L-T2: with the Export sheet up, `presetSheetWaits` and no sheet |
| | `anImportWithoutSummaryShowsNothing` | The debug script's path |
| | `savingAndManagingPresets` | L-T2: save (trimmed name), update, rename and delete a collection, delete |
| | `applyingAPresetIsOneUndoStep` | L-T2: one step, "Apply Preset Warm" |
| The loupe's display state | `gainMapsAreKnownOnceNoted` | L-T3 |
| | `theComparisonsHDRStateEndsWithIt` | L-T3: Stop Comparing clears headroom, status and spinner (not the histogram flags); entering clears them, checked right after entering (C4); walking clears the replaced pane only |

Mutations, each applied to the moved code, run with `swift test --filter`,
then restored (`git status` clean after each):

| Step | Mutation | Result |
|------|----------|--------|
| L1 | `changed()` does nothing | 3 issues (`LibraryPanelTests` :26, :44; `FailedSaveTests` :563) |
| L1 | `toggle()` does not ask for the keyboard | 2 issues (:77, :78) |
| L1 | `load` keeps the old list | Fails (several issues). The first version of the test crashed here on `entries[1]`; it now uses `#require`, in the L1 commit |
| L2 | No Report page for a pack | 2 issues (:140, :161) |
| L2 | No `openPresetSheetWhenFree()` | 2 issues (:141, :158) |
| L2 | The import count never goes down | 1 issue (:125) |
| L2 | `save` ignores the collection | Fails, but only at the suite's 10-minute limit ("6 tests in 1 suite failed after 601.567 seconds with 7 issues"): the test's `waitUntil` waits for a list that never comes |
| L2 | Renaming a collection does not refresh | Fails the same way, at the limit ("601.556 seconds with 6 issues") |
| L3 | `comparisonEnded()` leaves the spinner | 2 issues (:296) |
| L3 | `forgetComparisonPane` keeps the status | 1 issue (:317) |
| L3 | `noteGainMap` stores nothing | 4 issues |
| L3 | `knowsGainMap` ignores what was noted | 1 issue (:261) |
| L3 | Stop Comparing no longer calls `comparisonEnded()` (`ComparisonActions`) | 3 issues (:294 to :296) |
| C4 | Entering no longer calls `comparisonEnded()` (`ComparisonActions.swift:62`) | Before the fix: passed (the review's finding). After: "69 tests in 11 suites failed after 3.788 seconds with 3 issues" (:317, :318, :319, the three `isEmpty` checks) |
| C5 | `load`'s catch stores `failed: false` | Before the fix: passed. After: "69 tests in 11 suites failed after 3.828 seconds with 2 issues" (:108 `list.failed`, :109 `state == .unavailable(.failed)`) |

Not covered by a test:

- The Report page opening once the Export sheet closes
  (`modalDidClose()`): it reads `NSApp`, which is nil in the test process,
  and crashes there (`LibraryModal.swift:104`). The waiting half is tested.
- `reconcileComparison`'s `.ended` path (the comparison ends because its
  photos left the list) calls the same `comparisonEnded()` that Stop
  Comparing does, which is tested.
- The gain-map memo's 50,000-file cap: `CatalogItem.contentHash` is a `let`,
  so a test can't make that many cheaply.
- Two L2 mutations fail only at the 10-minute limit (above).
- `showAndHideHistory` writes `inspector.showsHistory` and the inspector
  key into the test runner's defaults, as `FailedSaveTests` does with
  `groupPairs` (the L8 note under Not filed).

### Results (2026-12-16, at `e9e11f7`)

| Check | Result |
|-------|--------|
| L0 at `9bff589`, on the unsplit model | `LibraryPanelTests`: 11 tests in 3 suites passed; `PhotoAppTests` 69 tests in 11 suites passed, twice |
| `swift build --build-tests` | Build complete |
| `swift test` (full, bounded by `alarm 1500`) | "Test run with 2155 tests in 272 suites passed after 125.565 seconds with 1 known issue." and "Test run with 69 tests in 11 suites passed after 3.994 seconds."; exit 0, no hang |
| `PhotoAppTests`, idle, 5 runs | 69 tests in 11 suites passed each time (3.94 to 4.10 s) |
| `PhotoAppTests`, under load (28 CPU burners), 3 runs | Passed: 11.904, 12.286, 12.468 s |
| Xcode 26.3: `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3` | "Build complete! (20.38s)", exit 0 |
| `Scripts/build-app.sh` | "Build complete! (124.72 sec)", exit 0 |
| `Scripts/test-app.sh --bundle build/Gus.app` | "test-app: 7 passed, 0 failed (33 s)" |

Scripted check of the panels on the bundle (a copy with the identifier
`….apptest-p2`, a photobench library of 6 JPEGs, `--library-root` on every
launch, not activated): with the History panel open, two edits list as
"Debug contrast", "Debug exposure"; `history revert 1` lists "Revert to
“Debug exposure”" first and sets contrast back to 0; undo brings contrast 20
back and lists "Undo Revert to “Debug exposure”"; `preset save Bright`
lists "Bright [Tone]"; `hdr` prints the loupe's headroom. Exit 0.

### Code review, part 2 (`code-review.md`, "Part 2", 2026-12-16)

Both fixed in the tests only; no source change.

| # | Finding | Fix |
|---|---------|-----|
| C4 (Should fix) | "Entering clears what an earlier comparison left" could not fail: `compareAB()` wrote both panes' status after entering | `compareAB()` is split into `enterAB()` and `fillBothPanes()`. The test fills both panes, enters, and checks the three collections are empty before anything is written. Mutation in the table above: now 3 issues |
| C5 (Nit) | The comment claimed a failed read no test made | The test now makes the read fail for real: it renames the scratch catalog's `editHistory` table (`ALTER TABLE … RENAME`, through `catalog.database`, as `FailedSaveTests` writes raw rows), checks the list is empty and failed and the panel says `.unavailable(.failed)`, renames it back, and checks the next read replaces it. Mutation above: now 2 issues |

After the fixes: `LibraryPanelTests`' two changed suites "5 tests in 2
suites passed"; `PhotoAppTests` 4 runs, each "69 tests in 11 suites passed"
(3.778 to 3.847 s); Xcode 26.3 `swift build --build-tests --scratch-path
.build-xcode26.3`: "Build complete! (12.54s)", exit 0. No new warnings.

### QA, part 2 (`qa.md`, "Part 2", 2026-12-16)

**Q1. The debug script's `history` print could crash the app.** Fixed in
`DebugHistoryCommands.printState` (debug script only; same on `develop`).

- Cause, confirmed: `printState` asked the table for
  `view(atColumn: 0, row: index, makeIfNecessary: true)` for every entry
  of the **model**. The table takes new entries on its next update, so for
  a moment it can have fewer rows. AppKit raises for a row past
  `numberOfRows`. A standalone AppKit program (a 1-row table asked for row 2)
  ends with "uncaught exception 'NSTableViewException', reason: 'Row index 2
  out of row range (numberOfRows: 1)'". The unified log of QA's runs has the
  same exception with `-[NSTableRowData rowViewAtRow:createIfNeeded:]`, five
  times between 14:16 and 14:17. The exception unwinds through Swift, and the
  app dies later.
- Fix: the view is asked for only when `index < table.numberOfRows`.
- Output: the lines are unchanged when the table has every row. An entry
  the table has no row for yet prints `drawn -`, the token already used when
  there is no table or no cell. The state line's `entries N … rows M` shows
  the mismatch. I did not add a new token, so scripts that read the lines
  see nothing new.
- QA's race did not happen on this machine. The unfixed bundle ran QA's
  variant (hidden inspector, 2 edits, `history open`, a 3rd edit,
  `history wait; history`) 21 times without a crash: 4 with the 3rd edit
  awaited, 5 without, 6 more under load (28 CPU burners), and 6 more on a
  library with 2 DNGs, focused on photo 0. Each time the table kept up
  (`entries 3 … rows 3`). So the fallback branch is shown by the AppKit
  program instead: the guarded lookup prints `row 0 drawn row 0`, `row 1
  drawn -`, `row 2 drawn -`, exit 0.
- Fixed bundle, a copy with the identifier `….apptest-p2`, `--library-root`
  on a scratch library, never activated, preferences deleted before each
  run: QA's variant 6 of 6 exit 0, and the DNG variant 3 of 3 exit 0. Run 1's
  output is identical to the unfixed copy's, with times stripped.
- After the fix: `Scripts/build-app.sh` "Build complete! (118.24 sec)";
  `PhotoAppTests` 3 runs, each "69 tests in 11 suites passed" (3.881 to
  3.966 s); Xcode 26.3 test build "Build complete! (9.92s)", exit 0;
  `Scripts/test-app.sh --bundle build/Gus.app` "7 passed, 0 failed (33 s)".

The hidden-inspector History bug itself (below) is untouched.

### Found on the way (not fixed)

**The History list misses edits made while the inspector is hidden.** On a
fresh preferences domain (inspector hidden), the script `adjust exposure
0.5`, `adjust contrast 20` (each awaited to `writes`), then `history open`
(which shows the inspector and expands the panel) lists one entry, Exposure,
not two, and still one after a further 2 s. With the inspector already
shown, the same edits list two. Exactly the same on the `develop` bundle at
`7d4f224` (three runs each, identical output), so it predates this part.
Not looked at on screen (the scripted app is never active, and SwiftUI
updates a hidden inspector differently in that state, possibly); the root
cause is not found. The panel's `.task(id:)` on the focused version and
`history.revision` is where it reloads. Proposed as an issue below.

## Part 3: background work (L0 to L6)

Started 2026-12-16 on `feature/split-library-model-part3`, cut from
`origin/develop` at `a5b567ef` (#416 merged). Scope as ruled: L4, L5 and
L6, each a `let` on `LibraryModel`, plus the `test-app.sh` folder scenario.
The sidebar lists and preferences stay; so do the browser core, the write
chain and undo, comparison, batch edits, modals, remove and duplicate, and
Activity. `finishRestore` stays the one place that puts the window back.
The History bug from part 2 is #415 and is left alone.

### Commits

| Step | Commit | What |
|------|--------|------|
| L0 | `b7da621c` | `Tests/PhotoAppTests/LibraryBackgroundWorkTests.swift` (12 tests in 3 suites), L-T7 in `FailedSaveTests`, and `test-app.sh`'s `addfolder` scenario, all passing on the unsplit model |
| L4 | `5db6a350` | New `KeywordSuggestionModel.swift`; `SuggestionActions.swift` keeps only Suggest Keywords' menu action; the suggester is injected |
| L5 | `4ab666dd` | New `FolderImportModel.swift` with the `FolderImportLibrary` protocol |
| L6 | `2368abae` | New `SidecarSyncModel.swift`; `SidecarActions.swift` deleted; the pause and resume leave `LibraryOpsActions` |

`LibraryModel.swift` goes from 2071 to 1842 lines (2154 before part 2).

### What each model owns

- **`keywordSuggestions` (`KeywordSuggestionModel`)**: `suggester` (was
  `LibraryModel.suggester`, now passed to `LibraryModel.init`, Vision's by
  default), `revision` (was `suggestionRevision`), `progress` (was
  `suggestionProgress`), `started` (was `suggestionStarted`), the pending
  versions and the analysis task; `suggest(for:)` (was `suggestKeywords`),
  `accept(_:)`, `dismiss(_:)` (were `acceptSuggestion`, `dismissSuggestion`),
  their undo steps, `readAgain()` (what `finishRestore` calls). Undo steps are
  registered with the model as their target; it lives as long as the
  library, and nothing calls `removeAllActions(withTarget:)`. Stays on
  `LibraryModel`: `suggestKeywordsForTargets()` (Photo ▸ Suggest Keywords: it
  also shows the inspector's Keywords) and `scheduleActivityTick()` (now
  internal, which the moved jobs call).
- **`folderImport` (`FolderImportModel`)**: `progress`, `started`, `batch`,
  `isDropTargeted`, `warming`, `warmingStarted` (were `importProgress`,
  `importStarted`, `importBatch`, `isFolderDropTargeted`, `warming`,
  `warmingStarted`), the queue, task, generation, batch name, ignored-drop
  count, live-refresh time and warm task; `isImporting`, `isRunning` (was
  `isImportRunning`), `importFolder(_:)`, `importFolders(_:)`, `cancel()`
  (was `cancelImport`), `warmPreviews(projectIDs:)` (which copying imports
  use too). It reaches the window through `FolderImportLibrary`, the
  protocol the proposal named: `importer`, `catalog`, `previews`,
  `sidebarSelection`, `refreshVolumes`, `refreshProjects`, `refreshKeywords`,
  `reloadItems`, `report`, `previewRequest`, `scheduleActivityTick` and
  `folderImported(insertedVersionIDs:)`, which schedules the sidecar run and
  the keyword analysis in that order, as before. `ImportBatchPosition` moves
  with it. Stays: `newestStoppableJob` and `stop` read it.
- **`sidecarSync` (`SidecarSyncModel`)**: `writesSidecars` (same defaults key
  `sidecars.write`), `diskChangeCount`, `diskChangeRevision`,
  `isCheckingDisk` (now `private(set)`: nothing outside set them), the run
  task (was `sidecarSyncTask`), its pending flag, the in-run flag (was
  `sidecarSyncIsWriting`) and the check task; `schedule()` (was
  `scheduleSidecarSync`), `pause()` and `resume()` (were private in
  `LibraryOpsActions`), `checkForDiskChanges(delay:)`,
  `refreshDiskChanges()`, `resolveDiskChanges(_:with:)`. `persist` calls
  `sidecarSync.schedule()` after every write, as the proposal says. Stays:
  `sidecars` (the PhotoCore `SidecarSync` service), which `CardImportLibrary`
  requires of the library.

Callers (views, menus, debug commands, `MergeModel`) read the models
directly, as in part 2; Settings and the folder drop bind through a local
`@Bindable`. No defaults key, debug-script command, string, catalog call,
migration or golden changed.

### Behavior

The same, as far as the tests and the scripted checks show. New paths are
only unreachable `library == nil` guards in the three models (the library
makes them and sets `library` in its `init`). The undo target of suggestion
steps changed from the library to its suggestion model, with no effect: the
removal clears the whole undo stack, and nothing removes actions by target.

### Tests

Each new suite has `.timeLimit(.minutes(10))` and waits with `waitUntil` on
observed properties, `pollUntil` on unobserved ones (`isRunning`,
`itemsAreLoaded`, the stub's call count), or by awaiting the model's own
task (`sidecarSync.task`, `diskCheckTask`).

| Suite | Test | Pins |
|-------|------|------|
| Keyword suggestions | `analysisRunsForThePhotosAskedFor` | L-T4: Vision's analysis, as in the app: when it ends, progress is cleared and the photo asked for is analyzed, the other is not |
| | `analysisStoresWhatTheSuggesterSaysAndTakesLaterRequests` | (added with L4, which made the suggester injectable) what a held stub suggests is stored; a photo asked for during a run is analyzed as well |
| | `acceptingIsOneUndoStep` | L-T4: one step "Add Suggested Keyword"; the keyword on the selected photo only; the sidebar's keywords; undo and redo |
| | `dismissingIsOneUndoStep` | L-T4: one step "Hide Suggestion"; undo offers it again; redo hides it |
| | `aPairSharesAnAcceptedSuggestion` | Both files of a RAW+JPEG pair get the keyword |
| Folder import | `aFolderBecomesAProjectInPlace` | L-T5: one message, the project selected, progress cleared, the folder's files unchanged and nothing added beside them, the catalog's paths in the folder |
| | `twoFoldersAreOneBatch` | One message "2 folders. …", the first new project selected |
| | `whatIsNotAFolderIsIgnored` | L-T5: a file alone warns at once; with a folder, "Ignored 1 items that are not folders." |
| | `cancellingSaysSo` | L-T5: "Import cancelled.", no project |
| | `importedPhotosAreAnalyzed` | (added with L6's tests) the new photos are analyzed, with a stub suggester |
| Sidecar sync | `turnedOnItWritesTheCatalogsValues` | L-T6: off, no run; on, a run writes the change made while off; a later change is written |
| | `aRemovalResumesSidecarWritingWhenItEnds` | L-T6: after a removal queued behind a change, the change is written, and a later change is written |
| | `pausedItWritesNothingUntilResumed` | (C6) paused, a run started by a change writes nothing; resumed, the next run writes it |
| | `aRemovalPausesSidecarWritingWhileItRuns` | (C6, C7) while the removal's catalog write is held from inside (a temporary trigger on its delete), a run writes nothing, for the photo being removed or the other; after it, a run writes A and B has no sidecar |
| | `anOutsideEditIsCountedLeftAloneAndSettled` | L-T6: the check counts it; the next run leaves that file alone (the rule "never overwrite a sidecar another app changed", through the model); keeping the library's values settles it and writes them; Changed on Disk hands back to All Photos |
| A failed save … (`FailedSaveTests`) | `theRestoreAsksInfoSuggestionsAndHistoryToReadAgain` | L-T7: the outside-change count is read again too |
| `test-app.sh addfolder` | | A folder of 3 new photos added with the debug script's `addfolder`: a second project, 9 photos, 3 listed, the Activity message, the folder's files unchanged; a relaunch still lists 2 projects and 9 photos |

Mutations (applied to the moved code, run, then restored; `git status`
clean after each):

| # | Mutation | Result |
|---|----------|--------|
| K1 | `accept` registers no undo step | First run: failed only at the time limit ("81 tests in 14 suites failed after 601.575 seconds with 4 issues"): the test went on to `undo()` and waited for a change that never came. The registration checks before each undo became `#require`; rerun: "failed after 8.545 seconds with 1 issue" (`registrations == registrations + 1`) |
| K2 | `changed()` does not refresh the sidebar's keywords | 1 issue (`model.keywords … contains("beach")`) |
| K3 | Undoing a dismissal does not reopen it | 1 issue (`suggested == ["beach"]`) |
| K4 | A request made during a run is dropped | 2 issues (`calls == 2`, B's suggestion) |
| K5 | `readAgain()` does nothing | 1 issue (L-T7's `keywordSuggestions.revision > before`) |
| K6 | The analysis stores nothing | 2 issues (A's and B's suggestions) |
| K7 | `dismiss` registers no undo step | 1 issue, 8.566 s |
| F1 | The first new project is not selected | 2 issues; also `test-app.sh addfolder` on a bundle built with it: "FAILED expect items: expected '3', actual '9'" |
| F2 | Ignored items are not counted | 1 issue |
| F3 | No warning for a drop of non-folders | 2 issues |
| F4 | Stop does nothing | 2 issues ("Import cancelled.", no project) |
| F5 | The last new project is selected | 1 issue |
| F6 | Progress left set after the batch | 2 issues |
| F7 | A folder import asks for no analysis | 1 issue (the `#require` before the wait) |
| S1 | `resume()` leaves the queue paused | 1 issue (A's sidecar not there) |
| S2 | `pause()` does not pause the queue | First run: passed (not covered). After C6: "5 tests in 1 suite failed after 5.019 seconds with 5 issues" (both new tests) |
| R1 | The removal does not call `pause()` (`LibraryOpsActions.swift:256`) | After C6: "failed after 4.987 seconds with 4 issues", among them `!written()` and B's sidecar existing |
| R2 | The removal does not call `resume()` | After C6: "failed after 5.061 seconds with 3 issues" (both removal tests) |
| S3 | `schedule()` ignores the setting | 1 issue (`task == nil` while off) |
| S4 | No hand-back to All Photos | 1 issue |
| S5 | The check does not read the count | 2 issues |
| S6 | Settling does not read the count after | First run: failed only at the time limit ("3 tests in 1 suite failed after 601.569 seconds with 4 issues"): the test waited for the count to drop. It now waits for the reload that follows the count, after checking no other reload is under way; rerun: "failed after 4.922 seconds with 2 issues" |
| S9 | `persist` schedules no run | 2 issues (ratings 4 and 5 not written) |
| S10 | The restore does not read the outside-change count | 1 issue (L-T7) |
| S11 | A finished run keeps its task | 9 issues in 1.775 s. Without the guard added to the test helper `syncRuns`, this would loop on the main actor for good, past the time limit too |

Where a test can still only fail at the 10-minute limit: a change that stops
`KeywordSuggestionModel.changed()` from bumping `revision` (the suggestion
tests wait on it), and one that stops the folder batch posting its Activity
message (the folder tests wait for it). Both are what the tests wait on, and
nothing else marks the end of those jobs.

Not covered by a test:

- That `pause()` cancels a run still waiting out its delay rather than
  waiting for it: only a time bound could show it (code review C6 calls it
  optional). Also that `pause()` waits for a run in flight: the removal test
  keeps writing off so that the only runs are its own; PhotoCore's
  `pausedQueueRunStopsAfterItsFile` covers a run in flight ending after its
  file.
- A folder import with sidecars on (the scratch libraries pin sidecar
  writing off), the live refresh during a long import, late progress from
  an earlier folder, the failure messages, and the warming progress.
- A sidecar run's failure message, and the run and check a newly mounted
  volume starts.

### Results

All on this branch at `2368abae` plus the test and status changes committed
with this section, on macOS 27.3 (Darwin 27.3.0).

- Unchanged code (L0): the 12 new tests passed; `PhotoAppTests` "80 tests in
  14 suites passed" twice (8.559 s, 8.375 s); `test-app.sh addfolder` 5 of 5
  ok on the unsplit bundle (5.1 to 5.4 s).
- After each step: L4 "81 tests in 14 suites passed after 8.551 seconds"; L5
  "81 … after 8.879 seconds"; L6 "81 … after 8.527 seconds" (82 with
  `importedPhotosAreAnalyzed`).
- A test of my own hung while I reworked the settle wait: it waited for
  `items` to equal A alone, but `items` is not observed, so `waitUntil` never
  woke. I stopped my own helpers (PIDs 66195 and, left over, 66530); the test
  now polls `itemsAreLoaded` and then checks `items`.
- `swift build --build-tests`: "Build complete! (1.04 sec)", no warnings.
- Xcode 26.3 (`DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer
  swift build --build-tests --scratch-path .build-xcode26.3`): "Build
  complete! (22.79s)", exit 0.
- Full `swift test` (bounded to 1500 s), first run: **hung** in
  `PhotoCoreTests` after "RAW decode settings" (the last suite to report);
  the video export tests (`aLookReachesTheFramesOfAnEmptyEdit(hdr:)`,
  `theExportMatchesTheLoupe()` and the others of #376) were among the 974
  started and never ended, and the helper used no CPU for over a minute. I
  stopped my own helper (PID 67268); `PhotoAppTests` then ran: "82 tests in
  14 suites passed after 8.313 seconds"; exit 1. Rerun: "Test run with 2155
  tests in 272 suites passed after 126.850 seconds with 1 known issue" and
  "82 tests in 14 suites passed after 8.703 seconds", exit 0.
- `PhotoAppTests` idle, 5 runs: each "82 tests in 14 suites passed"
  (8.375 to 8.445 s). Under load (28 CPU-bound `perl` loops, stopped by PID
  after, none left): 3 runs, each passed (16.444, 17.324, 17.110 s).
- `Scripts/build-app.sh`: "Build complete! (124.13 sec)", exit 0.
- `Scripts/test-app.sh --bundle build/Gus.app`: "8 passed, 0 failed (39 s)".
  `addfolder` alone 5 more runs, each ok (5.4 to 5.5 s); under the same load,
  2 runs ok (6.3, 6.4 s).

### Code review, part 3 (`code-review.md`, "Part 3", 2026-12-16)

Tests and this file only; no source change.

- **C6 (Should fix): fixed.** The pause can be seen: a run started while the
  queue is paused writes nothing. My reason for leaving it open was wrong.
  - `pausedItWritesNothingUntilResumed` is the reviewer's outline. It fails
    under S2.
  - The removal's own call to `pause()` can be tested honestly too.
    `aRemovalPausesSidecarWritingWhileItRuns` holds the removal's catalog
    write from inside: a temporary SQL function, called by a temporary
    trigger on the removal's delete from `image`, waits for the test (the
    technique PhotoCore's `pausedQueueRunStopsAfterItsFile` uses). With the
    write held, the test starts a run on `SidecarSync` and polls until the
    run has ended or a sidecar appears. Paused, the run returns an empty
    report. Unpaused, it reads the queue as committed before the removal
    (A and B), writes their sidecars, then waits for the held write. Either
    way the poll ends, with no timing; the hold's 60 s bound only keeps a
    broken test from holding the writer for good.
  - It fails under R1 (the removal's `pause()` deleted), S2 and R2.
  - The suite comment now says what is checked.
- **C7 (Nit): fixed by moving the check.** In
  `aRemovalResumesSidecarWritingWhenItEnds`, B's sidecar can't appear, since
  B is never queued. Rating B behind the gate would not make the check able
  to fail either: the run that rating schedules waits 1.5 s, by which time
  the removal has ended and B's queue entry has gone with it. So the line
  and its comment clause are gone from that test. The new removal test rates
  B before the removal, and its `!fileExists(B.xmp)` fails under R1
  (line 516 in that run).
- After the fixes:
  - `swift build --build-tests`: "Build complete! (5.54 sec)", no warnings.
  - The sidecar suite: 5 runs, each "5 tests in 1 suite passed" (4.948 to
    5.011 s).
  - `PhotoAppTests` idle: 5 runs, each "84 tests in 14 suites passed" (8.486
    to 8.562 s). Under 28 CPU-bound loops (stopped by PID, none left): 4
    runs, each passed (16.999 to 17.672 s).
  - Xcode 26.3 test build: "Build complete! (9.35s)", exit 0. Its
    `LibraryBackgroundWorkTests.swift.o` (20:02:14) is newer than the file
    (19:58:30), so it compiled the current content.

### QA, part 3 (`qa.md`, "Part 3", 2026-12-16)

**Q2 (`Scripts/test-app.sh`, launches hanging on saved window state):
fixed in the script; no app source change.**

What I confirmed:

- **AppKit keeps the copy's saved window state across launches that don't
  quit cleanly.** A clean quit logs `discardAllPersistentStateAndClose` and
  leaves nothing. I left restorable state with a launch given
  `-NSQuitAlwaysKeepsWindows YES`. Three launches after it that ended with
  exit 1 each logged `hasPersistentStateToRestore=1` and restored the
  `library` window, and none discarded the state. The next clean quit did.
  The `checks` scenario's exit 1, 2 and 64 launches therefore pass state on
  to the next launch, as QA saw.
- **QA's hung launch (PID 84658, 20:48:36) is in the unified log.** Its
  `hasPersistentStateToRestore=1` was followed at once by "Restoring windows"
  ending, with no `restoreWindowWithIdentifier` call. A launch that restores
  normally logs `restoreWindowWithIdentifier … identifier=library` there.
  SwiftUI opens no default window while restoration is under way, so this
  one opened none.
- **The flag makes a launch ignore the state and leaves it untouched.** With
  restorable state for `me.sesser.gus.apptest`:
  - The script before the fix (`launch checks culling`): the first launch
    restored (1 of 6 launches with `=1`).
  - The fixed script: all 6 launches logged
    `hasPersistentStateToRestore=0` and passed.
  - A plain launch afterwards still found the state (`=1`). That matches
    QA's note that a flagged clean quit doesn't clear it.
  - AppKit says so itself: "ApplePersistenceIgnoreState: Existing state will
    not be touched. New state will be written to
    $TMPDIR/me.sesser.gus.apptest.savedState".

What I could not do:

- **Reproduce the stuck state.** None of these opened a window-less launch:
  - 48 restoring launches in the `checks` pattern (exit 1, 2, 64, then 0,
    twelve times);
  - restoring launches killed at 0.05, 0.15, 0.3, 0.5, 1 and 2 s;
  - unrestoring launches killed at 0.3 to 3 s.
  In my runs, launches never left state behind on their own. QA's runs did
  from 20:46 to 21:07 only, and launches before and after did not. What
  made the difference is not known.
- **Find the store on disk.** It is not under
  `~/Library/Saved Application State` (the folder doesn't exist on this Mac,
  even read outside the sandbox), nor anywhere else under `~/Library` or
  `/var/folders` by name.

The fix rests on QA's log of the hung launch and on the checks above: with
the flag, no launch takes the restoring path that hung, whatever state is
stored. Changes to `Scripts/test-app.sh`:

- Every launch passes `-ApplePersistenceIgnoreState YES`, before
  `--library-root`. The app's `LaunchOptions` skips both words, and AppKit
  reads the option with its value, as `.claude/rules/ui-checks.md` asks.
- `forget_window_state` runs at the start and in the exit trap. It removes
  `<id>.savedState` from `~/Library/Saved Application State` (older systems)
  and from `$TMPDIR` (where AppKit writes under the flag), for the script's
  own `.apptest` identifier only.
- No terminate-by-PID on a time-out: a flagged launch doesn't take the
  restoring path, so the old state can't hang the next one. A launch that
  hangs for another reason is still killed at the limit and fails.

Runs, as run, with no other build or test running:

- Before the `$TMPDIR` cleanup (flag only): 15 runs in a row, each "8
  passed, 0 failed (37 s)", exit 0.
- A launch killed mid-scenario: `culling`'s first launch (PID 95532) killed
  0.8 s after it appeared. The run: "7 passed, 1 failed (33 s)", `culling:
  exit 137 (want 0)`, every later scenario ok. Its 13 launches all logged
  `hasPersistentStateToRestore=0`.
- Then, with the final script: 15 runs in a row (21:40 to 21:50), each "8
  passed, 0 failed" (37 or 38 s), exit 0. All 210 launches logged
  `hasPersistentStateToRestore=0`.
- One mistake on the way: my first try at the kill matched my own shell
  (its command line held the pattern) and killed that subshell, not the
  app. The suite it had started ran on beside my next two runs; all three
  passed, and nothing was left running. Those runs are not counted above.

## Baseline

| What | Command | Result |
|------|---------|--------|
| Build with tests, `e68d1b0`, selected Xcode (Swift 6.4.4) | `swift build --build-tests` (throwaway worktree) | Clean. Two warnings that were already there, in `PhotoCoreTests` (`SmartAlbumTests.swift:165`, `VirtualCopiesTests.swift:170`) |
| App-layer tests | `swift test --filter PhotoAppTests` | 40 tests in 5 suites passed (about 2.4 s) |
| CI toolchain build | not run | Nothing is built on this branch yet. It is a Done criterion for the implementation, not for a proposal |

How the counts below were made: a script listed every stored instance property
of the two classes (computed properties left out). A second script took the
bodies of every `extension LibraryModel` (brace-matched, comments and string
literals stripped) and word-matched each property name in them. Outside readers
are `model.`/`library.` references in other files. The matrix is from that grep,
not from memory. Word matching over-counts common names a little (`items`,
`mode`, `history`); those rows were checked by hand.

- `AdjustmentEditor`: 135 stored properties, 55 observed and 80
  `@ObservationIgnored`. `finishSession()` (`AdjustmentEditor.swift:693-795`)
  touches about 85 of them by name.
- `LibraryModel`: 185 stored properties, 131 observed. 23 of them are `let`
  dependencies or sub-models. Its `extension LibraryModel` bodies are
  spread over 25 other files: `Model/*Actions.swift`, `LibraryModal`, `WindowTitle`,
  `MergeModel`, `VideoEditor`, `InspectorView` and `PhotoApplication`.

---

## 1. AdjustmentEditor

### 1.1 Inventory

`AdjustmentEditor` is `@MainActor @Observable`. Extensions can't hold stored
properties, so all 135 are in `AdjustmentEditor.swift`. "Visit" is the code's
own word for a photo's time in the editor ("on this visit to the photo",
`lensFrameAnswer`, `failedUpdates`, `cameraMatteWarned`).

**Outlive a visit, or are dependencies: stay on the editor (31)**

| Group | Properties | Why they outlive |
|-------|-----------|------------------|
| Dependencies | `library` (weak), `maskDetector`, `samplePixelsEngine` (lazy) | Injected or shared |
| Which photo | `state`, `item` | Set by `follow` after the session ends. `restoreSaved`'s failure path keeps `item` and sets `.unreadable` |
| Generations and monotonic counters | `frameRevision`, `loads`, `mapRefineGeneration`, `lensKernelsRevision` | **Must never go back to 0.** The loupe compares `frameRevision` with the revision it last showed (`LoupeView.showLiveFrame`). Tasks of the visit before compare `loads` and `mapRefineGeneration`. Reset, they could match a stale task or hide a new frame |
| Set by the loupe | `loupeViewport`, `allowsDrafts`, `hdrDisplayHeadroom`, `loupeIsZoomed`, `spotNudgeStep` | The loupe's own state, which it sets itself. Not reset today |
| Preferences and facts about the Mac | `showsMaskOverlay`, `spotTemplate` (stored in defaults), `brushTemplate`, `showsSpotOverlay`, `unavailableRequests`, `detectionResults`, `detectionResultLoads` | Kept by design ("the overlay's preference stays"; "Kept across photos: it is the Mac's"). The detection results are a cache keyed by digest |
| Requests across visits | `cropsWhenReady`, `isAskingLensFrame`, `lastInputDate` | Crop from the grid waits for its photo to load. The frame question is window-modal. A timestamp |
| Debug script | `cameraMatteOverride`, `debugFailsSamplePixels`, `debugRenderRequests`, `debugRefinementStarts`, `debugFullRenditionWaits`, `debugKeptMapFrames`, `frameTrace` | Kept until the script changes them |

**Per visit: move into the visit object (104)**

| Group | Properties |
|-------|-----------|
| The file | `sourceURL`, `isRaw`, `usesFallbackDecoder`, `whiteBalanceControls`, `sourceIsMonochrome`, `rawDefaults`, `hasGainMap`, `cameraRect`, `lensState`, `previewWasCached` (starts **true**), `arrivedWithFailedFallback`, `offlineAsksMachineLearning` |
| Values | `adjustments` (didSet), `committed`, `sessionHashes`, `isChanging`, `lensFrameAnswer`, `commitSkipsLensQuestion`, `showsOriginal` (didSet) |
| Rendering | `session` (`LiveRenderSession`), `regionRenderer`, `loadTask`, `loadAwaitingFirstFrame`, `renderTask`, `pendingRender`, `refinement`, `refineTask`, `prefill`, `prefillTask`, `regionPrepareTask`, `regionPrepareCancellation`, `frame`, `regionFrame`, `showsLive`, `histogram`, `hdrHistogram`, `hdrHistogramValues`, `maskFrameSize`, `isAwaitingSharpFrame`, `sharpWaitTask`, `lastFrameWasInteractive`, `wholeFrameIsInteractive`, `renderingInteractive`, `loupeAwaitsFullRendition` (didSet), `loupeLoadsFullRendition` (didSet) |
| Hover preview | `isPreviewing`, `previewValues`, `previewRestoresCache`, `hoverAlignmentTask` (`follow` resets the first two, `finishSession` none of them) |
| Crop | `cropSession`, `cropImage`, `cropImageTask` |
| Masks and detection | `selectedMaskID` (didSet), `isBrushing` (didSet), `isSamplingColor` (didSet), `paintingStroke`, `pendingDetection`, `detectionTask`, `unsavedRasters`, `failedUpdates`, `isFlashingOverlay`, `overlayFlashTask`, `overlayFlashSets` |
| Camera mattes | `cameraMatteSurvey`, `cameraMatteTask`, `cameraMatteWarned` |
| Spots | `isEditingSpots` (didSet), `selectedSpotID` (didSet), `spotNotice`, `spotPlacements`, `spotPlacementTask`, `spotSourceTask`, `spotNudge` |
| Maps | `sharpeningMap`, `mapKind`, `shownSharpeningMap`, `shownFringeMap`, `isRefiningSharpeningMap`, `mapRefiner`, `keptMapFrames`, `mapRefineTask`, `mapRefinement` |
| Fringes and alignment | `pickingFringeSlot` (didSet), `fringeSamplePixels`, `samplePixelsTask`, `samplePixelsKey`, `fringePickRefused`, `lastFringeSample`, `fringePickTask`, `lastFringePick`, `isRefiningPickPreview`, `fringeSwatches`, `swatchTask`, `isMeasuringAlignment`, `alignmentMeasureFailed`, `alignmentTask` |
| Auto and machine learning | `isMeasuring`, `autoMeasureTask`, `machineLearning`, `machineLearningNotApplied`, `isAwaitingMachineLearningFrame`, `awaitedMachineLearningValues`, `machineLearningSpinnerTask` |

### 1.2 Proposed visit state

A new `PhotoVisit` (`Model/PhotoVisit.swift`), `@MainActor @Observable final
class`, holds the 104 per-visit properties with the same initial values and
the same `@ObservationIgnored` marks. The editor holds `private(set) var visit
= PhotoVisit()` and replaces it whole when a visit ends.

- **Callers don't change.** 73 of the editor's stored properties are read
  from outside its files (views, `LibraryModel` extensions, the debug script).
  Those that move keep a forwarding computed property on the editor
  (`var adjustments: Adjustments { visit.adjustments }`), so no view and no
  debug command changes. Code inside the editor's files uses `visit.x`
  directly.
- **didSet logic stays on the editor.** The 10 per-visit properties with a
  `didSet` (marked above) become forwarding properties whose setter stores into
  the visit and then runs the same handler: `set { let old = visit.x; visit.x
  = newValue; xChanged(from: old) }`. Replacing the visit runs none of the
  handlers. That is the point of the change (see 1.3, R7 to R9).
- **Ending a visit** becomes `endVisit()`. In order:
  1. Do the saves a visit owes the photo it is on: the crop (already in
     `follow`) and a waiting run of spot nudges (R1).
  2. Carry what outlives the visit: end an overlay flash, which turns
     `showsMaskOverlay` off (R2), and bring the overlay back when the
     sharpening map had suspended it (R3).
  3. Delete the visit's cached renditions (`pruneRenditions`, R4), which reads
     `item`, `committed` and `sessionHashes`.
  4. Cancel everything the visit started: `visit.cancelAll()` cancels its
     about 22 tasks and `RenderCancellation` tokens, including the two not
     cancelled today (F2, F3).
  5. `visit = PhotoVisit()`.
- **Stale work** keeps its existing guards (`item?.versionID == versionID`,
  `session === self.session`). `visit === self.visit` becomes the one identity
  guard a task can use.
- **#399's restore.** `restoreSaved(.success)` goes through `catalogChanged`,
  which writes into the current visit (`committed`, `adjustments`): no change.
  `restoreSaved(.failure)` calls `endVisit()` and then sets `.unreadable`, as
  it calls `finishSession()` today. It also clears the hover preview now (F6;
  nothing visible changes, because `preview` and `endPreview` act only while
  the editor is `.ready`).
- **`unsavedRasters`** (#399 code review C1) is per visit: results a landed
  detection found and no saved stack holds yet. `apply`'s write closure removes
  the saved ones with `self?.unsavedRasters[...] = nil` after the write lands,
  possibly after the visit has ended. The closure has to capture the visit it
  was made in (`[visit = self.visit]`), not reach through `self`. Otherwise a
  late landing would remove digests from the next photo's visit. Digests are
  content hashes, so the harm is small, but the capture is the one correct
  form.
- **Observation and live drags.** The visit has to be a class, not a struct.
  `@Observable` tracks a stored property as a whole: with a struct, a change
  to any field invalidates every view that reads any field. During a drag,
  `adjustments`, `frameRevision`, `histogram` and `maskFrameSize` change on
  every frame. With a struct, every inspector caption that reads `isRaw`,
  `lensState`, `machineLearning` or `spotNotice` would re-evaluate on every
  frame. With an `@Observable` class, a view registers both `editor.visit`
  (the reference) and `visit.adjustments`, so per-property invalidation is
  kept. Replacing the visit invalidates every reader once, on a photo change,
  which already invalidates most of them today. The cost is one indirection
  per read.
- **VideoEditor** has its own visit state and its own `restoreSaved`. It is not
  in this issue (Not filed).

### 1.3 Resets that are not a plain return to the initial value

These are the risky ones. Replacing the visit would silently drop each side
effect, so each needs an explicit step in `endVisit()` or a decision.

| # | Reset in `finishSession()` | What it also does | In the split |
|---|----------------------------|-------------------|--------------|
| R1 | `isEditingSpots = false` | didSet: `commitSpotNudge()` saves a waiting run of option-arrow nudges to the photo being left, as one undo step ("Move Spot") | Explicit `commitSpotNudge()` first, while `state == .ready` and `item` is still the old photo |
| R2 | `endOverlayFlash()` | Turns `showsMaskOverlay` (which outlives) off | Explicit |
| R3 | `let restore = sharpeningMap.end()`, then `showsMaskOverlay = true; pendingRender = nil; showsLive = false` | Brings back the overlay the map suspended, then undoes the render the overlay's didSet asked for | Explicit: restore the overlay preference. The undo of the render goes away, because the new visit starts clean |
| R4 | `pruneRenditions()` | Deletes the cache entries of intermediate edits. Reads `item`, `committed` and `sessionHashes` before they are reset | Explicit, before the replacement |
| R5 | `cancelDetection(announcing: false)` and about 20 `task?.cancel()` calls | Replacing a reference cancels nothing | `visit.cancelAll()` |
| R6 | `adjustments = Adjustments()` (before `committed` is reset) | didSet: drops `selectedSpotID` (whose didSet calls `commitSpotNudge()`), and runs `loadDetectionResults()`, `reportUnreadableCameraMattes()` and `cancelUpdateIfCoveredChanged()` on an empty stack. **The order is load-bearing.** A nudge still waiting here would be saved as an identity stack over the photo being left, because `committed` still holds its values. That can't happen today, since R1 has already committed it, but nothing enforces it | Gone: no didSet runs on replacement |
| R7 | `selectedMaskID = nil` | didSet: with the mask overlay on, sets `showsLive = true` and calls `requestRender` **after `showsLive` was reset**. Also ends a flash, sets `isBrushing` false and cancels the prefill | Gone. That fixes F1 (a behavior change, see Q1) |
| R8 | `pickingFringeSlot = nil` | didSet: `syncSamplePixels()` (cancels the sample read and frees the pixels), `fringePickRefused = false`. With a filled slot armed: `showsLive = true` and `requestRender` after the reset | The sample-pixel task is cancelled by `cancelAll()`. The render goes (F1) |
| R9 | `showsOriginal = false` | didSet: `noteInput()`; during a drag (`adjustments != committed`), `requestRender` leaves `pendingRender` set | Gone. Harmless today: there is no render session, and the next request overwrites it |
| R10 | `loupeAwaitsFullRendition = false`, `loupeLoadsFullRendition = false` | didSet: `refreshSharpFrameWait()`, `scheduleRegionPrepare()` (no-op without a renderer) | Gone |
| R11 | `state` stays `.ready` all through `finishSession()` | It is why the didSets that check `state == .ready` (R7 to R9) run at all | Not applicable |
| R12 | `previewWasCached = true`; `fringeSwatches`, `machineLearning` and `machineLearningNotApplied` are assigned only when they differ | Plain values. `true` is the initial value. The "only when different" guards avoid an observation change | Plain |

### 1.4 What `finishSession()` forgets today

Called out separately, as the brief asks. Only F1 was reproduced. The others
are from reading the code.

| # | Field | Effect | Evidence |
|---|-------|--------|----------|
| **F1** | `showsLive`, `pendingRender` (and the `refinement` token), set again by R7 and R8 after their reset | Leave a photo with a **mask selected and the mask overlay on** (an ordinary masking workflow), or with a **filled Color Fringes slot's eyedropper armed**, and the next photo arrives with `showsLive == true` and no frame. It stays true when the next photo is ready, until its first frame lands. The loupe then switches to that live frame and back to its renditions (`LoupeView.showLiveFrame`), where it would otherwise have kept its cached rendition. **What is on screen was not checked** (I can't see the UI). | **Reproduced.** Scratch test in a throwaway worktree, not committed. Open A; `addMask(.radial)`; `showsMaskOverlay = true`; wait until settled; `follow(B)`; then `showsLive` is `true` while B is loading and still `true` once B is `.ready`. The same with `fillFringe(1, with: .purple)`, `armFringePicker(1)`. Control (mask selected, overlay off): `showsLive == false`. All checks are synchronous right after `follow`. No timing is involved, so the result is deterministic by construction |
| F2 | `hoverAlignmentTask` is not cancelled | A preset hover that measures alignment on the photo being left can land on the next photo's hover preview, with the old photo's measurement. Preview only: nothing is saved, and only if the person hovers a preset on the next photo before the measurement ends | Reading |
| F3 | `spotSourceTask` is not cancelled | Choose Source Automatically keeps rendering on the old render session. Its result is dropped (it checks the version). Wasted work only | Reading |
| F4 | `lastFrameWasInteractive`, `wholeFrameIsInteractive` are not reset. `renderingInteractive` is shared with the cancelled loop's `defer` | On the next photo: at most one extra full-quality render (`change(.committed)`'s re-render condition, and the whole-frame check of the 100% path) | Reading |
| F5 | `cropsWhenReady` never expires | Crop from the grid on a photo that then opens offline or unreadable (or another photo opens instead) leaves it set. A crop session starts unasked the next time that photo is ready | Reading, not reproduced |
| F6 | `restoreSaved`'s failure path does not clear `isPreviewing`, `previewValues` or `previewRestoresCache` (`follow` does) | No visible effect found. Preview needs `.ready` | Reading |

The split fixes F1 to F4 and F6 by construction. F5 is cross-visit by design
and stays as it is: changing it is a behavior change (Not filed).

---

## 2. LibraryModel

### 2.1 Who uses what (grep matrix, grouped)

"Extensions" means the `extension LibraryModel` bodies that name the property.
"Outside" is the number of other files (views, debug commands, other models)
that read it through the model.

| Area | Stored properties | Extensions that use them | Outside |
|------|-------------------|--------------------------|---------|
| **Browser core** | `items`, `indexByVersionID`, `itemsRevision`, `focusIndex`, `selection`, `selectionRevision`, `mode`, `sourceTotal`, `sidebarSelection`, `ratingRule`, `flagRule`, `searchText`, `sort`, `sourceSettings`, `isApplyingSourceSettings`, `groupPairs`, `reloadTask`, `reloadsStarted`, `reloadsEnded`, `searchTask`, `itemsObservers`, `onlineVolumeIDs`, `volumesByID`, `volumeObservers`, `searchFocusPending` | `items`: Batch, Comparison, Duplicate, LensCorrection, LibraryOps, VideoEditor. `selection`: Adjustment, Album, Batch, Comparison, Preset, WindowTitle. `mode`: 12 files. `sidebarSelection`: Album, Keyword, LibraryOps, Sidecar, WindowTitle | `mode` 16, `items` 17, `sidebarSelection` 9 |
| **Write spine** | `catalog`, `writes`, `undoManager`, `failedSaves`, `failedSaveRestores`, `undoClearObserver`, `restoreDidReadList`, `debugWriteFailures`, `libraryLock` | `catalog`: 14 extension files. `writes`: 7. `undoManager`: 8 | `catalog` 21, `undoManager` 10 |
| **Comparison** | `comparison`, `comparisonLeaving`, `comparisonEntersFrom`, `linksComparison`, `comparisonMemory` | ComparisonActions, plus the core's `apply`, `replaceItems`, `reconcileComparison`, `setFocus`, `closeLoupe` | 5 |
| Review | `review` (already a `ReviewSession` value) | ReviewActions | 0 |
| **Batch edits** | `copiedAdjustments`, `copySheet`, `copySheetRead`, `batchAutoProgress`, `batchAutoTitle`, `batchAutoToolbarTitle`, `batchAutoTask`, `batchAutoRun`, `lensQuestionTask`, `lensQuestionRun`, `lensReadProgress` | Adjustment, Batch, CopyAdjustments, LensCorrection (Preset's apply) | 1 to 4 each |
| **Modals** | `showsLookTableSheet`, `showsPresetSheet`, `showsExportSheet`, `showsCopySheet`, `showsPublishSheet`, `showsPublishResults`, `publishResultsRequest`, `showsMergeSheet`, `sidebarSheet`, `sidebarDeletion`, `keywordEntry`, `pendingRemoval`, `presetImportSummary` | LibraryModal for all of them, plus their own feature's file | 2 to 7 each |
| Library operations | `isRemoving`, `removalJob`, `isDuplicating`, `duplicateJob`, `draggedVersionIDs` | LibraryOps, Duplicate | 1 to 2 |
| Window and keyboard | `isWindowKey`, `browserHasKeyboard`, `sidebarHasKeyboard`, `windowObserver`, `showsSidebar`, `showsInspector`, `gridInspectorTab`, `loupeInspectorTab`, `revealsMaskingRow`, `revealsFringeRow` | Review, SharpeningMap, Spot, Suggestion, History, Comparison, LibraryModal | 1 to 6 |
| Sub-models and dependencies | `locations`, `importer`, `previews`, `suggester`, `sidecars`, `remoteKeyStore`, `cardImport`, `editor`, `lookTableLibrary`, `presetPreviews`, `export`, `merge`, `publish`, `playback`, `video`, `lookTables`, `audioFiles`, `maskRasters` | Many | Many |
| Activity | `activity`, `activityTick`, `warmingStarted`, `suggestionStarted` | (core `report`, called from 9 extension files and the sub-models) | ActivityToolbarItem, debug |
| Preferences (UserDefaults) | `thumbnailSize`, `autoAdvance`, `showFileInfo`, `showsHDR`, `showsFilmStrip`, `filmStripSize`, `opensImportOnCard`, `hiddenSidebarSections`, `pixelMagnifierLevel`, `presetsView` | PixelMagnifier, PhotoApplication | 1 to 5 each |
| **History panel** | `showsHistory`, `history`, `historyRevision`, `historyWantsKeyboard` | HistoryActions only | HistoryPanel, DebugHistoryCommands |
| **Presets library** | `adjustmentPresets`, `presetImportReport`, `presetManagerPage`, `presetSheetWaits`, `pendingPresetImports`, `presetImportChain` | PresetActions (and LibraryModal for `presetSheetWaits` and `presetManagerPage`) | 0 to 5 |
| **Loupe display** | `loupeZoom`, `loupeHDRHeadroom`, `loupeHDRStatus`, `loupeHDRSpinner`, `loupeHistogramIsHDR`, `comparisonHDRHeadroom`, `comparisonHDRStatus`, `comparisonHDRSpinner`, `comparisonHDRHistogram`, `gainMapFiles`, `displayHeadrooms`, `debugDisplayHeadroom`, `debugNoExtendedRange`, `debugFlatScreen`, `debugFailsGainMapHDR`, `loupeGainMapReport`, `loupeFitCount` | ComparisonActions (`comparisonHDR*`), InspectorView. The core's `reconcileComparison` clears `comparisonHDR*` | LoupeView, ComparisonView, ComparisonCaption, DebugScript (about 150 references in all) |
| **Keyword suggestions** | `suggestionRevision`, `suggestionProgress`, `pendingAnalysis`, `analysisTask` (+ `suggester`, `suggestionStarted`) | SuggestionActions only (uses `persist` 5 times, `undoManager` 6 times) | InspectorView, ActivityToolbarItem |
| **Folder import** | `importProgress`, `importStarted`, `importBatch`, `importTask`, `importQueue`, `ignoredDropCount`, `importGeneration`, `batchFolderName`, `lastLiveRefresh`, `isFolderDropTargeted`, `warming`, `warmTask` (+ `warmingStarted`) | Core only (`LibraryModel.swift:1903-2087`) | ActivityToolbarItem, MainView, DebugScript |
| **Sidecars and outside changes** | `writesSidecars`, `sidecarSyncTask`, `sidecarSyncPending`, `sidecarSyncIsWriting`, `diskCheckTask`, `diskChangeCount`, `diskChangeRevision`, `isCheckingDisk` | SidecarActions, LibraryOps (pauses the sync during a removal). The core's `persist` calls `scheduleSidecarSync()` after every write | InspectorView, SidebarView, Settings, MetadataSection |
| **Sidebar lists** | `projects`, `libraryCount`, `keywords`, `keywordRevision`, `albums`, `smartAlbums`, `captureMonths`, `lastImportRunID`, `sidebarCounts`, `sidebarRefreshTask`, `projectFolders`, `projectFoldersGeneration`, `sidebarRename`, `sidebarReveal` | Album, Keyword, SidebarRename, LibraryOps. The core's `scope(for:)` reads `smartAlbums` and `lastImportRunID`. `refreshSidebar` reloads the list and resets `sidebarSelection` | SidebarView, SmartAlbumEditor, menus, debug |

How the extension files depend on each other (cross-file member use, grep):
every extension file leans on the core (`LibraryModel.swift`) for 3 to 39
members. They hardly call one another: `BatchActions` and `AlbumActions` are
the only ones that others call, for small helpers. The coupling is through the
core's state (items, selection, mode, persist, undo, report), not between
features.

### 2.2 The cut

**New models (each a `let` on `LibraryModel`, `@MainActor @Observable final
class`, made in `init` like `export` and `merge`):**

| # | Model | Owns | Reaches the shared pieces through | Size |
|---|-------|------|-----------------------------------|------|
| L1 | `HistoryPanelModel` | The 4 history properties; `historyPanelState`, `toggleHistory`, `historyChanged`, `loadHistory` (from `HistoryActions.swift`) | `revertHistory` stays on `LibraryModel`, since it needs `mode`, the editor and the video editor. `historyChanged()` is called by `AdjustmentEditor.apply`, `VideoEditor` and `finishRestore`, through a forwarding method | about 5 files, about 110 lines |
| L2 | `PresetLibraryModel` (beside `LookTableLibraryModel`, its precedent) | The 6 preset-library properties, the list refresh, save, update, delete, rename and delete collection, import, export (`PresetActions.swift:161-345`) | Applying a preset (`applyAdjustmentPreset`, preview, video notes) **stays** on `LibraryModel`: it is a batch edit through the lens question, undo and the editor. `presetSheetWaits` stays with `LibraryModal`'s sheet rules and reads the model | about 8 files, about 300 lines |
| L3 | `LoupeDisplayModel` | The 17 loupe display properties; `gainMapKnown`, `noteGainMap`, `knowsGainMap` | No catalog writes and no undo. `reconcileComparison` calls `display.comparisonEnded()` | about 9 files, about 150 one-line edits (high churn, low risk) |
| L4 | `KeywordSuggestionModel` | The 6 suggestion properties, `suggestKeywords`, analysis, accept and dismiss (`SuggestionActions.swift`) | `library.persist`, `library.undoManager` (same chain, same manager; the undo target becomes this model, which lives as long as the library). The suggester is injected, which also makes it testable without Vision | about 5 files, about 130 lines |
| L5 | `FolderImportModel` | The 13 import and warming properties, `importFolders`, `cancelImport`, the batch run, `warmPreviews` (`LibraryModel.swift:1903-2087`) | A narrow protocol, `FolderImportLibrary` (as `CardImportLibrary` does for the import window), roughly: `refreshVolumes`, `refreshProjects`, `refreshKeywords`, `scheduleSidecarSync`, `suggestKeywords`, a way to select the new project, `reloadItems`, `report`, `previewRequest`. `newestStoppableJob` and `stop` read it | about 6 files, about 250 lines |
| L6 | `SidecarSyncModel` | The 8 sidecar properties, `scheduleSidecarSync`, `checkForDiskChanges`, `refreshDiskChanges`, `resolveDiskChanges`, the pause and resume a removal uses | `persist` keeps calling `sidecarSync.schedule()` after every write. It needs `onlineVolumeIDs` (read through the library), `reloadItems` and `scheduleSidebarRefresh` after resolving | about 8 files, about 150 lines. **Risk area (XMP sidecars)** |

**Not split, because they share too much:**

- **Browser core** (items, focus, selection, mode, source, filter, sort,
  search, reload, observers, volumes, `groupPairs`). Everything reads it, and
  `reloadItems`, `apply` and `replaceItems` are the one place a list is put in
  place.
- **The write spine** (`persist`, the failed-save restore, undo). It is the
  shared service. New models reach it through the library and never get a
  chain of their own. `finishRestore` stays the one orchestrator: it calls
  each model's `restoreAfterFailedSave()` (history reload, suggestion
  revision), as it calls `editor.restoreSaved` today.
- **Comparison.** It rewrites focus and selection in every list replacement
  (`apply`, `replaceItems`, `reconcileComparison`, `setFocus`, `closeLoupe`).
  Moving it out would mean calling back into the browser core in every one of
  those steps.
- **Batch edits** (Adjustment, Batch, CopyAdjustments, the lens frame
  question, applying presets). They share `actionTargets`, the editor, the
  batch-measure runs and undo. They could become one coordinator later, but
  not as part of this issue.
- **Modals.** `LibraryModal`'s one-sheet-at-a-time rule spans all the sheet
  flags.
- **Library operations** (remove, duplicate). They change the list, the
  selection and the comparison, clear undo, and pause sidecar sync.
- **Activity.** `report` is a service every area calls, and each job's
  progress belongs with its job (L5 takes the import's). A separate activity
  model would only collect other models' fields.
- **Sidebar lists** (L7) are separable on the read side, but `scope(for:)`,
  `refreshSidebar`'s reload and selection reset, `groupPairs` and
  `CardImportLibrary` (`projects`, `refreshProjects`) all reach into the
  browser core. Proposed as optional; see Q4.
- **Preferences** (L8, a `LibraryPreferences` taking a `UserDefaults`, like
  `PublishModel(defaults:)`). Mostly mechanical, though it would let model
  tests stop writing the test runner's defaults (`model.groupPairs = false` in
  `FailedSaveTests` and `CullingUndoTests`). Optional; see Q4.

After L1 to L6, `LibraryModel` loses about 54 stored properties and about 750
lines, and keeps about 130. That is honest: the goal is that each area's state
has one owner, not a small number. What remains is the browser, the spine and
the cross-cutting rules.

---

## 3. Order and size

Each step is behavior-preserving and on its own commit. Characterisation tests
come first in each pull request and pass on today's code before the move
commit. The reviewer can check that by running them at that commit.

| Step | Change | Files / lines moved | Guarded by |
|------|--------|---------------------|------------|
| **PR 1: editor (Hard)** | | | |
| E0 | Characterisation tests E-T1 to E-T12 (section 4) against today's code | Tests only, about 400 lines | Themselves |
| E1 | `PhotoVisit` with the per-visit properties **that have no didSet**; forwarding properties; `finishSession` resets only what is left on the editor plus `visit = PhotoVisit()` after the same explicit steps | `AdjustmentEditor.swift`, new `PhotoVisit.swift`, `MaskDetectionEditing`, `SpotEditing`, `CameraMatteEditing`, `LensCorrectionActions`: about 6 files, about 350 lines moved | `AdjustmentEditorTests`, `DetectionSaveTests`, `FailedSaveTests` (editor), E-T*, `test-app.sh editor` |
| E2 | The 10 didSet properties into the visit, with setter handlers; `endVisit()` with R1 to R5 explicit | Same files, about 200 lines | Same, plus E-T1, E-T3 to E-T6 |
| E3 | Delete the hand reset; `visit.cancelAll()`; a Mirror test that lists the editor's own stored properties against an allowlist of those that outlive a visit, so a new property must be placed on purpose | About 120 lines removed | E-T13 |
| **PR 2: library panels** | | | |
| L1 | `HistoryPanelModel` | about 110 lines | L-T1, `FailedSaveTests` restore |
| L2 | `PresetLibraryModel` | about 300 lines | L-T2 |
| L3 | `LoupeDisplayModel` | about 150 edits | L-T3, `test-app.sh` |
| **PR 3: library background work (Hard: sidecars, the persist chain)** | | | |
| L4 | `KeywordSuggestionModel` | about 130 lines | L-T4 |
| L5 | `FolderImportModel` | about 250 lines | L-T5, new `test-app.sh import` scenario |
| L6 | `SidecarSyncModel` | about 150 lines | L-T6, L-T7 |

**Recommendation: three pull requests,** in that order. The editor first,
because it removes the hand reset the issue is about, has the confirmed leak,
and touches none of the library areas. Then the low-risk library panels. Then
the background work, which touches a risk area (sidecars) and the persist
chain. One pull request for everything would be about 2,000 changed lines
across about 35 files, too much to review well in one go. One per area would
be seven passes through review, QA, sign-off and Ship for mostly mechanical
moves. The first two PRs say "Part of #404"; the last says "Closes #404".

**First step:** E0, the editor's characterisation tests. Before that, if the
owner agrees (Q1), the F1 fix as a bug of its own.

## 4. Safety net: tests to add before the move

What `PhotoAppTests` (40 tests) and the 7 `test-app.sh` scenarios (launch,
checks, culling, editor, refusal, export, failedsave) don't cover today:

**Editor (before E1)**

| Test | Pins |
|------|------|
| E-T1 | Leaving a photo with a waiting run of spot nudges saves it to that photo, one undo step "Move Spot"; the next photo is unchanged (R1) |
| E-T2 | Leaving during a drag (`.changing`, no release) saves nothing and registers no undo step; the next photo starts from its own stack |
| E-T3 | Leaving with the sharpening map over the mask overlay: on the next photo the map is off and `showsMaskOverlay` is on again (R3) |
| E-T4 | Leaving during an overlay flash leaves the overlay off (R2), with `DebugMaskDetector` and a `Gate` as `DetectionSaveTests` does |
| E-T5 | Leaving with the overlay on and a mask selected: `showsMaskOverlay` stays on and `showsLive` is false on the next photo. **Fails today (F1)** |
| E-T6 | Leaving with a filled fringe slot armed: picking off, `samplePixelsByteCount == 0`, `showsLive` false. **Fails today (F1)** |
| E-T7 | Leaving while Auto Tone measures: `isMeasuring` is false at once; once the chain is idle, neither photo changed and there is no undo step |
| E-T8 | Leaving while a detection runs (held by a `Gate`): nothing is added to the photo left, no raster row is stored, `unsavedRasters` is empty |
| E-T9 | Kept across photos: `unavailableRequests`, `spotTemplate`, `brushTemplate`, `showsSpotOverlay`, `cameraMatteOverride`; `frameRevision` never goes down across `follow` |
| E-T10 | `follow` of the same version (an updated item) keeps the visit: frame, `showsLive`, the selected mask |
| E-T11 | Edit A, open B, open A again before the chain is idle: A shows the saved value (the load reads through the chain) |
| E-T12 | `restoreSaved(.failure)` (`.unreadable`), then B, then A again: the editor edits B and A normally |
| E-T13 | (after E3) The Mirror allowlist |

**Library (before each move)**

| Test | Pins |
|------|------|
| L-T1 | An edit bumps `historyRevision` and `loadHistory` lists it; `toggleHistory`; a revert from History is one undo step |
| L-T2 | Importing a preset file lists it, sets the report and the Report page; with the Export sheet up it waits (`presetSheetWaits`); rename and delete a collection; applying a preset is one undo step |
| L-T3 | `noteGainMap` and `gainMapKnown`; a comparison that ends clears the comparison HDR state |
| L-T4 | Accepting a stored suggestion adds the keyword as one undo step and undo removes it; dismiss and its undo |
| L-T5 | `importFolders` of a scratch folder: a project appears and is selected, one Activity message, progress cleared; a non-folder drop gives the warning; cancelling says "Import cancelled." |
| L-T6 | With sidecars on, a rating change writes the sidecar after its write; turning sidecars on schedules a sync; a removal pauses and resumes it; an outside sidecar edit is counted |
| L-T7 | The failed-save restore reaches each moved model (extends `theRestoreAsksInfoSuggestionsAndHistoryToReadAgain`) |
| `test-app.sh import` | A folder added through the debug script shows its project, and a relaunch still lists it |

**A harness pitfall found while checking F1.** `waitUntil` wakes only on
observed properties. `AdjustmentEditor.isRenderSettled` reads mostly
`@ObservationIgnored` ones (`renderTask`, `pendingRender`,
`loadAwaitingFirstFrame`), so `await waitUntil { editor.isRenderSettled }`
hung until the suite's time limit in the scratch run. Tests should wait on an
observed property. And the split must keep the same set of
`@ObservationIgnored` properties, or waits that work today will change.

## 5. Risks and non-goals

Risk areas touched (`docs/WORKFLOW.md`): **the undo and `persist` chain**
(editor `apply`, suggestion and history undo, `finishRestore`'s fan-out);
**shared mutable state across tasks and off-main-actor work** (the editor's
about 22 tasks, their identity guards, the generation counters); **XMP
sidecars** (L6).

| Risk | Mitigation |
|------|------------|
| An explicit step from 1.3 is dropped and its side effect goes silently (the R1 nudge save above all) | E-T1 to E-T4 before E1; `endVisit()` follows the order of 1.2 |
| A generation counter or `frameRevision` moves into the visit and resets | They stay on the editor (1.1); E-T9 |
| A late write closure reaches the new visit (`unsavedRasters`) | It captures its own visit (1.2) |
| An `@ObservationIgnored` mark is lost or added in the move, which changes invalidation or makes a `waitUntil` hang | The marks move as they are; E1's review diff checks them |
| Struct-like coarse invalidation during drags | The visit is a class (1.2, Q2) |
| An undo registration's target becomes a sub-model | Sub-models are `let`s that live as long as the library. Nothing calls `removeAllActions(withTarget:)` (checked) |
| A model the failed-save restore no longer reaches | `finishRestore` calls each one; L-T7 |
| Menu state (`LibraryMenuState`) reads a moved property | Mechanical edits only; menu-driven `test-app.sh` scenarios |

Non-goals: no behavior change (F1 aside, see Q1), no renaming for its own sake
(forwarding properties keep every view's and debug command's spelling), no new
dependency, no change to persisted data, the catalog or user-defaults keys, no
change to the debug script's commands, and no change to `VideoEditor` or
`LibraryMenuState`.

## 6. Questions for the owner

- **Q1. F1: fix first, or fix with the split?** The split fixes it by
  construction, so the split is not strictly behavior-preserving. Options:
  (a) a small bug fix first, as its own issue and pull request: E-T5 and E-T6
  plus a few lines in `finishSession` (reset `showsLive` and `pendingRender`
  after the tool resets, or move those resets before them). (b) Accept the fix
  inside PR 1. **Recommendation: (a).** The fix is reviewed and signed off on
  its own, and the split's tests then pin the fixed behavior. Proposed issue
  below.
- **Q2. The visit as an `@Observable` class rather than a value type.** The
  issue says "a per-session state value". A struct would make every frame of a
  drag invalidate every view that reads any visit field (1.2).
  **Recommendation: a class, replaced whole.** It gives the same "nothing is
  reset by hand", with per-property observation kept.
- **Q3. Three pull requests (editor; library panels; library background work),
  or another split?** **Recommendation: three,** for the reasons in section 3.
  Each goes through the full review, QA, sign-off and Ship.
- **Q4. Scope of the library split.** L1 to L6 as proposed. L7 (sidebar lists)
  and L8 (preferences) are optional. **Recommendation: L1 to L6 in #404; leave
  L7 and L8 out.** L7 shares the source, scope and reload with the browser,
  and L8 is mostly churn. Either can be its own issue later if wanted.

## Proposed issue (for the owner to pick at sign-off)

**Part 2:**

- **Title:** The History list misses edits made while the inspector is
  hidden
- **Type:** Bug
- **Body:** With the inspector hidden, edit a photo in the loupe twice (the
  debug script: `adjust exposure 0.5`, `adjust contrast 20`, each to `await
  writes`), then View ▸ Show History (`history open`). The panel lists one
  entry (the first edit), not two, and still one 2 s later; with the
  inspector shown during the edits it lists both. Same on `develop` at
  `7d4f224` and on the part 2 branch, three runs each, so it predates #404's
  split. Seen only in scripted launches, which are never the active app; not
  yet checked by hand. Where it reloads: `HistoryPanel`'s `.task(id:)` on
  the focused version and `history.revision`. Details in
  `docs/features/split-library-model/status.md` (part 2, "Found on the
  way").
- **Why:** if it happens by hand, the History panel offers a revert list
  that is missing the latest edits, which is the list a person reverts from.

**Part 1:** filed and fixed as #409 (merged as `2c25e92`); kept here as written.

- **Title:** Leaving a photo with the mask overlay on keeps the editor in live
  mode on the next photo
- **Type:** Bug · Complexity proposal: Routine
- **Body:** `AdjustmentEditor.finishSession()` resets `showsLive` and then
  sets `selectedMaskID = nil` and `pickingFringeSlot = nil`. With the mask
  overlay on and a mask selected, or with a filled Color Fringes slot's
  eyedropper armed, their didSets set `showsLive = true` and queue a render
  after the reset. The next photo opens with `showsLive == true` and no frame,
  and stays so until its first frame. A scratch test reproduced it
  deterministically (`docs/features/split-library-model/status.md`, F1). The
  visible effect (the loupe swapping to a live frame and back on arrival) has
  not been checked on screen. Fix: reset after the tool resets; tests E-T5 and
  E-T6.
- **Why:** an ordinary masking workflow (overlay on, arrow to the next photo)
  hits it every time. Whether a person sees it is unconfirmed.

## Not filed

- F2, F3, F6 and most of F4: fixed by construction in the split; no
  separate issue.
- The rest of F4, and the same pattern elsewhere: a cancelled task that
  writes the editor after an `await` without checking it is still on the same
  photo (the render loop's `defer { renderingInteractive = false }` is the one
  found) now writes the new visit, as it wrote the reset field before. Its
  effect is at most one extra full-quality render. Capturing the visit in
  such tasks (`[visit]`, as `apply` now does) would close it; not done here,
  because it changes behavior and touches the render loop.
- F5, `cropsWhenReady` never expires: narrow; changing it is a behavior change.
- `VideoEditor` holds visit state of its own and the same `restoreSaved`
  pattern; it could take the same visit object later.
- `LibraryMenuState` (the audit's hand-mirrored 101-field snapshot) is not
  part of this issue.
- `LibraryModel` reads `UserDefaults.standard` directly, so model tests write
  the test runner's defaults (L8 would fix that). `HistoryPanelModel` keeps
  that pattern for `inspector.showsHistory`.
- (Part 2) `comparisonHDRHistogram` is not cleared when a comparison ends,
  as before the split. Harmless: the inspector shows it only with an HDR
  status while comparing, and that status is cleared.
- (Part 2) `waitUntil` has no shorter bound than the suite's limit, so a
  test waiting for a list that never comes (two L2 mutations) fails after 10
  minutes rather than at once. A per-wait timeout in the harness would help;
  a harness change, not part of this issue.
- (Part 2) The debug script's `history wait` and `preset save` sleep a fixed
  time instead of awaiting a condition; they predate this issue.
- (Part 3) `print messages` in a debug script is answered by the Copy
  Adjustments commands' handler (`DebugScript.swift`, the `case "print"
  where rest.first == "messages"` branch), which prints `[title] text`; the
  later `case "messages"` handler, which prints `information:` or
  `warning:` and the sheet that is up, is never reached for it. The new
  scenario matches what is printed. Harmless, and outside this issue.
- (Part 3) `debug-script`'s `checkdisk`, `suggest` and `waitimport` still
  wait by sleeping in a loop on the moved tasks; they predate this issue.

## README

Parts 1 and 2: no change. Part 1 adds `Sources/PhotoApp/Model/PhotoVisit.swift`,
part 2 adds `HistoryPanelModel.swift`, `PresetLibraryModel.swift` and
`LoupeDisplayModel.swift` beside it, and each adds a test file. Neither
changes a requirement, build command or the repository layout.

Part 3 adds `KeywordSuggestionModel.swift`, `FolderImportModel.swift` and
`SidecarSyncModel.swift` (and removes `SidecarActions.swift`), and adds an
eighth `Scripts/test-app.sh` scenario, `addfolder`. The count is stated in:

- `README.md` line 407: "seven scripted scenarios (launch, checks, culling,
  editor, refusal, export, failedsave)": now eight, adding `addfolder`.
- `docs/SCOPE.md` line 1923: "`Scripts/test-app.sh` has a seventh
  scenario": an eighth now, `addfolder`.
- `CLAUDE.md` says "six scenarios" (already stale); not edited here. The
  sentence proposed in the report.
- `Scripts/test-app.sh`'s own help lists the names; updated in L0.
