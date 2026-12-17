# Split state out of LibraryModel and AdjustmentEditor (part 1, the editor): code review

Owner: code-reviewer. Date: 2026-12-16. Step 4 of `docs/WORKFLOW.md`.
Reviewed: `feature/split-library-model`, `b31212b..4c377a2` (E0 `6f4c1e9`, E1
`749e1dc`, E2 `cd82d38`, E3 `2781212`, status `4c377a2`; `b31212b` is the merge
of `origin/develop`, which equals `develop` at `2d9ee0f`, so the merge itself
is not reviewed). Build and tests: `swift build --build-tests` clean;
`swift test --filter PhotoAppTests`: "Test run with 56 tests in 8 suites
passed after 3.256 seconds"; `EditorVisitTests|EditorLiveModeLeakTests` 30 of
30 runs passed; `Scripts/test-app.sh editor failedsave`: "2 passed, 0 failed".
The full `swift test` was not run (only `Sources/PhotoApp` changed; see
Checked and fine).

## Verdict

Ready for QA once C1 is fixed. I checked the claim that the split preserves
behavior property by property and found it holds, apart from the changes
`status.md` names. The one gap is in the tests: removing every task
cancellation from `PhotoVisit.cancelAll()` leaves all 56 app tests green, so
the task-cancelling half of R5 (and with it F2 and F3) is unguarded.

## Findings

| # | Severity | Where | Finding | Failure | Rule |
|---|----------|-------|----------|---------|------|
| C1 | Should fix | `Tests/PhotoAppTests/EditorVisitTests.swift:133-173` (E-T7, E-T8); `Sources/PhotoApp/Model/PhotoVisit.swift:148-161` | No test checks that leaving a photo cancels the visit's **tasks**. Only the render tokens are checked, by `EditorLiveModeLeakTests`' two `inFlight.isCancelled` tests. E-T7 ("the measuring state goes at once") and E-T8 ("Leaving while a detection runs stops it") still pass when nothing is cancelled. A fresh visit makes `isMeasuring` false whatever happens to the task, and `DebugMaskDetector(mode: .hang)` never lands, cancelled or not. | Mutation run: in `cancelAll()` I replaced `for task in tasks { task?.cancel() }; samplePixelsTask?.cancel()` with `_ = tasks`. Result: "Test run with 56 tests in 8 suites passed". That cancellation is load-bearing now. `measure`'s task (`AdjustmentEditor.swift:2328-2338`) is guarded only by `guard !Task.isCancelled` before `isMeasuring = false; autoMeasureTask = nil`. Without the cancel, Auto Tone on A, then the next photo B, then Auto Tone on B, would have A's late result clear B's spinner and drop B's task handle, so leaving B could no longer cancel B's measurement. A regression like that would pass every test. Fix: in E-T8, take `let task = try #require(editor.detectionTask)` before `follow(b)` and `#expect(task.isCancelled)` after it. The same works for a non-private task, such as `editor.spotNudge?.task` in E-T1, `overlayFlashTask` in E-T4 or `cameraMatteTask`. About 5 lines | `docs/WORKFLOW.md` step 3 (tests for what the change does); status.md R5 |
| C2 | Nit | `Sources/PhotoApp/Model/AdjustmentEditor.swift:1089` | `library.persist { [weak self, visit] in … }` holds the visit **strongly** until the write runs, so the photo just left keeps its `LiveRenderSession` (decoded bases, stage caches), `LiveRegionRenderer`, `SharpeningMapRefiner`, `frame` and `cropImage` alive while the write waits on the chain. Before the split, `finishSession()` dropped them at once. `[weak self, weak visit]` with `visit?.unsavedRasters[…] = nil` means the same thing (a visit nothing else holds has nobody left to read its rasters) and releases the memory on time | `follow` calls `endCrop(save: true)` (which applies and so captures the visit) and then `endVisit()`, so every arrow key away from an edited crop keeps the old visit until that write lands. Usually that is milliseconds. Behind a held chain (E-T11's `Gate` is the test-side picture of it) each photo left with a queued save keeps its decoded master. Also: no test pins this capture. Reverting it to `self?.unsavedRasters` keeps all 56 tests green (mutation run). The status file already says why the harm of the reverse is small | Concurrency, memory (`CLAUDE.md` Architecture rules) |

## Questions

None for the designer or product manager. Complexity `Hard` is right: the diff
touches shared mutable state across tasks and the undo and `persist` chain.

## Checked and fine

- **Property-by-property against the old hand reset.** I listed the 104
  stored properties of `PhotoVisit` and searched the old
  `finishSession()` + `follow` (`b31212b`, `AdjustmentEditor.swift:552-562,
  693-803`) for each one. 77 are reset there by name, every one to its
  initial value (`previewWasCached = true`, `mapKind = .sharpeningMap` and
  `whiteBalanceControls = .relative` are the initial values; nothing was reset
  to a non-initial value). Of the 27 not named, 21 were reset by a helper the
  old code called, to the initial value: `sessionHashes` (`pruneRenditions`),
  the detection pair (`cancelDetection`), the flash trio (`endOverlayFlash`),
  `selectedSpotID`/`spotNotice`/`spotPlacements`/`spotNudge` (the
  `isEditingSpots`/`adjustments` didSets, `commitSpotNudge`), the map
  refinement four (`stopMapRefinement`), the sample-pixel trio and
  `fringePickRefused` (`pickingFringeSlot`'s didSet, `syncSamplePixels`), the
  machine learning wait trio (`stopAwaitingMachineLearning`). The other 6 are
  the changes `status.md` names: `lastFrameWasInteractive`,
  `wholeFrameIsInteractive`, `renderingInteractive` (F4), `previewRestoresCache`
  (F6), `hoverAlignmentTask` (F2), `spotSourceTask` (F3). Two small extras go
  the same way and are improvements: `spotNotice` and `fringePickRefused` were
  cleared only when Edit Spots or the eyedropper was on.
- **The 32-name allowlist (E-T13).** Each one either outlived a visit before
  (never reset) or is a counter, preference or loupe setting. None of them was
  reset by the old code, and none of the 104 per-visit properties was kept by
  it. The test fails on the unsplit editor (run at `6f4c1e9` sources: "2
  issues", `outlives.subtracting(stored)`), so it does guard placement.
- **didSet bodies (E2).** All 10 setters run the old body unchanged after
  `visit.x = newValue`. `isBrushing` and `isSamplingColor` keep their
  unguarded form.
- **Side effects on editor-level state** that the old reset reached through
  didSets: `showsMaskOverlay` (R2, R3: explicit), `lastInputDate` (R9: the
  `if showsOriginal, state == .ready` line matches the old `noteInput` path; R3
  still calls `noteInput` through `showsMaskOverlay`), `mapRefineGeneration`
  (explicit bump: it stops a cancelled refinement's untracked `spinner` task,
  `AdjustmentEditor.swift:990-995`, from setting `isRefiningSharpeningMap` on
  the next visit), and `debugRenderRequests` (fewer increments now; it is only
  printed by the debug script).
- **R1 ordering.** `commitSpotNudge()` → `change(.committed)` now calls
  `requestRender` with the session up. If no render is running, that creates
  a `renderTask`, which `cancelAll` cancels before it first runs.
  `while let next = pendingRender, !Task.isCancelled` then exits, and
  `session === self.session` is false, so it doesn't touch the new visit's
  `renderTask`. `lensFrameAnswer` is no longer cleared before that commit. A
  spot move never moves the corrected frame, so `asksLensFrameQuestion` is
  false either way.
- **Late writers.** A task, defer or closure that writes through `self` after
  leaving now writes the new visit, where before it wrote the reset field.
  Both land in the editor's current storage, so behavior is the same. The
  identity guards (`session === self.session`, `item?.versionID`,
  `mapRefineGeneration`, the region token) are unchanged. The undo
  registrations capture the editor and read the current visit when they run,
  as before.
- **#399's restore.** A failed `apply` throws before its raster removal, so
  `unsavedRasters` stay in the visit (as before). `restoreSaved(.success)` goes
  through `catalogChanged` on the current visit; `.failure` goes through
  `endVisit()`. E-T12 and `Scripts/test-app.sh failedsave` pass.
- **Observation.** No view reads `editor.visit` directly; every forwarder
  reads the observed `visit` reference and then the visit's own property. The
  `@ObservationIgnored` marks were compared one by one against `b31212b`; all
  104 match. Reads of ignored properties (`frame`, `renderTask`) now also
  register `visit`, so they are also invalidated on a photo change. That is
  harmless, and it makes `waitUntil` slightly less likely to hang.
- **#409.** `EditorLiveModeLeakTests.swift` is unchanged
  (`git diff b31212b..HEAD -- Tests/` touches only `EditorVisitTests.swift`).
  The tests still mean something: with `visit.cancelAll()` removed, both
  `leavingCancels…` tests fail.
- **Swift 6.** `PhotoVisit` is `@MainActor @Observable`. There is no
  `@unchecked Sendable` and no `nonisolated(unsafe)`. `SamplePixelsKey` went
  from `private` to internal, which `PhotoVisit` needs.
- **Mutations (each reverted, tree clean after).** Removing `commitSpotNudge()`
  fails E-T1 (3 issues). Removing `endOverlayFlash()` fails E-T4. Disabling the
  `restore.overlay` block fails E-T3. Removing `pruneRenditions()` fails E-T14.
  Removing `visit.cancelAll()` fails the two #409 token tests. Removing the
  `mapRefineGeneration` bump passes everything (untested, low risk, see
  above). Removing the task cancels passes everything (C1). Reverting the
  raster capture passes everything (C2).
- **E0 on the unsplit editor.** With `Sources/` from `6f4c1e9` (and
  `PhotoVisit.swift` removed), every `EditorVisitTests` test passed except
  E-T13 (expected). The characterisation tests do describe the old behavior.
- **Determinism.** I ran `EditorVisitTests|EditorLiveModeLeakTests` 30 times
  in a row, unloaded, with 30 passes. That rules out a 1-in-10 flake at about
  95%. The structural argument also holds: every wait is on a condition
  (`waitUntil`, `pollUntil`, `settle`, a `Gate`), with no sleeps. E-T7 is
  timing-dependent in what it exercises, as `status.md` says, but not in
  whether it passes.
- No golden, pipeline version, catalog, migration, string, branding,
  dependency, sidecar or network change. No `/security-review` needed.

## Not filed

- The render loop's `catch LiveRegionRenderer.Failure.notReady { if
  pendingRender == nil { pendingRender = next } }`
  (`AdjustmentEditor.swift:1800-1802`) is another late writer, like the
  `renderingInteractive` defer. When a cancelled loop hits it after leaving, it
  puts the left photo's values into the new visit's `pendingRender` until the
  next request overwrites it. It behaved the same before the split, and it is
  rare (region settings changed mid-render). Not filed for that reason.
- An overlay flash that is on when the photo is left: `endOverlayFlash()` →
  `requestRender` replaces `refinement` without cancelling it, so a render
  already in flight keeps its old token and runs to its end. This is wasted
  work only, it happened before the split too, and only for a flash.
- The forwarders have `get`/`set` and no `_modify`, so in-place mutations
  (`spotPlacements.append`, `sessionHashes.insert`,
  `unsavedRasters[d] = …`) copy the collection each time. The collections are
  small, so there is no measurable cost.
- A nudge still waiting when a save fails with an unreadable stack
  (`restoreSaved(.failure)` → `endVisit` → `commitSpotNudge`) tries a write
  the catalog refuses. That happened before the split too (through the
  `isEditingSpots` didSet), and it is narrow.

## Follow-up

| # | Result | Commit |
|---|--------|--------|
| C1 | Fixed. E-T8 now checks that the detection's task is cancelled. The new E-T15 checks every task and token of the visit (see Pass 2 for the shapes it does not catch, C3) | `1e7f672` |
| C2 | Fixed. The closure is now `[weak self, weak visit]` with `visit?.unsavedRasters[…] = nil`, and the new E-T16 pins both the visit's release and which visit's rasters its save clears | `1e7f672` |
| C3 | Fixed (pass 3). E-T15 now records an issue for any property whose type name holds `Task<` or `RenderCancellation` that no branch handles, and handles `spotNudge` and `pendingRender` by name | `709df48` |

## Pass 2

Date: 2026-12-16. Reviewed: `b843d3c..1849abc` (`1e7f672` code and tests,
`1849abc` status). Build and tests: `swift build --build-tests` clean; the
Xcode 26.3 test build (`--scratch-path .build-xcode26.3`): "Build complete!
(4.62s)"; `swift test --filter PhotoAppTests`: "Test run with 58 tests in 8
suites passed after 3.424 seconds".

**Verdict.** C1 and C2 are fixed, and I checked each with my own mutations.
The branch is ready for QA. C3 is a Nit on E-T15's coverage claim.

### Mutations (each reverted, tree clean after)

| Mutation | Result |
|----------|--------|
| `cancelAll()` cancels no task (`_ = tasks` in place of the task loop and `samplePixelsTask?.cancel()`; tokens still cancelled) | "Test run with 58 tests in 8 suites failed after 3.528 seconds with 22 issues": E-T15 21 issues (the 19 `Task<Void, Never>?` properties, the sample-pixel task, `nudge.isCancelled`), E-T8 `EditorVisitTests.swift:168:13: Expectation failed: detection.isCancelled` |
| `visit.cancelAll()` removed from `endVisit()` | "… failed after 3.545 seconds with 3 issues": E-T8 (`detection.isCancelled`) and the two #409 `inFlight.isCancelled` tests. E-T15 still passes, as it should: it calls `cancelAll()` itself |
| Strong capture again (`[weak self, visit]`, `visit.unsavedRasters[…] = nil`) | "… failed after 3.537 seconds with 1 issue": `EditorVisitTests.swift:461:13: Expectation failed: left == nil` |
| `self?.unsavedRasters[…] = nil` in the closure | "… failed after 3.550 seconds with 1 issue": `EditorVisitTests.swift:468:13: Expectation failed: editor.unsavedRasters[digest] != nil` |
| A new `@ObservationIgnored var extraTask: Task<Void, Never>?` on `PhotoVisit`, not cancelled | E-T15 fails: `task != nil`, `task?.isCancelled == true`, `checked == 24` |
| A new `extraTask: Task<Bool, Never>?` | E-T15 passes ("1 test in 1 suite passed") |
| A new `extraRun: (id: Int, task: Task<Void, Never>)?` | E-T15 passes |

### Findings

| # | Severity | Where | Finding | Failure | Rule |
|---|----------|-------|----------|---------|------|
| C3 | Nit | `Tests/PhotoAppTests/EditorVisitTests.swift:377-380` (E-T15's doc comment); `status.md` E-T15 row | Both say "a task or token added to the visit fails the test", but the reflective check only matches `Optional<Task<Void, Never>>`, `Optional<Task<FringeSamplePixels?, Never>>` and `Optional<RenderCancellation>`. The two tuple-held ones (`spotNudge`, `pendingRender`) are checked by name. | Shown by the last two mutations above: a new `Task<Bool, Never>?`, or a task in a tuple like `spotNudge`, that `cancelAll` does not cancel passes E-T15. Either narrow the comment to what the test catches, or make any child whose type name contains `Task<` or `RenderCancellation` that no branch handled fail the test | Test claims match what the test checks |

### The weak capture: does anything read the left photo's `unsavedRasters`?

No. `PhotoVisit` instances are held only by `AdjustmentEditor.visit`
(`AdjustmentEditor.swift:43`) and, now weakly, by `apply`'s write closure.
I searched `Sources/PhotoApp` for any other capture, local or property holding
a visit, and found none. Every reader of `unsavedRasters` goes through the
editor's forwarder to the current visit:

- `unsavedRasters(namedBy:)`, which `apply` reads at call time;
- `MaskDetectionEditing.swift:302`, the landing;
- the tests.

`LibraryModel`'s failed-save restore (`restoreAfterFailedSaves`,
`finishRestore`) never touches it. `restoreSaved` acts only on the current
visit, and a visit that has been left was never the current one again. So
once the editor drops a visit, nothing can reach its rasters, and skipping
their removal loses nothing. This also matches the behavior before the split:
`finishSession()` emptied `unsavedRasters` on leaving, so a save landing
afterwards had nothing of the left photo to clear.

The two failure cases behave as before:

- **The save fails while the photo is still open.** The closure throws before
  the removal, so the rasters stay in the live visit for a later write that
  names them. Unchanged.
- **The save fails after the photo was left.** The rasters went with the
  visit, as they went with the reset before the split.

### Determinism (E-T15, E-T16)

Neither test uses a sleep as a wait.

- **E-T15** is synchronous after setup. Its `Task.sleep(for: .seconds(3600))`
  calls are only the bodies of the tasks it cancels. It checks `isCancelled`,
  never that the tasks have finished. Under a mutation that leaves them
  running, they outlive the test harmlessly.
- **E-T16** waits on `waitUntil { editor.pendingDetection == nil }`, an
  observed property. `land` is synchronous on the main actor, so the save is
  queued, behind the `Gate`, by the time the wait wakes. It then uses the
  `Gate` and `settle()`. `left == nil` is checked synchronously right after
  `follow`, and the only other holder of the visit is the weak capture.

Runs of `EditorVisitTests|EditorLiveModeLeakTests` (18 tests):

- 30 of 30 passed unloaded ("Test run with 18 tests in 2 suites passed after
  1.486 seconds").
- 15 of 15 passed with 28 CPU-bound processes on 14 cores (3.157 to 3.525 s
  each).

45 clean runs rule out a flake rate of about 1 in 15 at roughly 95%. The
structural argument above covers the rest.

### Checked and fine (pass 2)

- The diff is exactly the capture change, the E-T8 assertion, E-T15, E-T16
  and `status.md`.
- E-T15's count of 24 is right: 19 `Task<Void, Never>?`, the sample-pixel
  task and 4 `RenderCancellation?`. The tuple-held `spotNudge.task` and
  `pendingRender.cancellation` are checked by name.
- `weak let` in E-T16 builds under the CI toolchain (Swift 6.2.4, Xcode 26.3).
- No other source change; no `/security-review` needed.

### Not filed (pass 2)

- E-T15's tasks sleep for an hour, so under a mutation that doesn't cancel them
  they stay alive until the test process exits. Harmless, and only under a
  mutation.

## Pass 3

Date: 2026-12-16. Reviewed: `58fd909..709df48` (test and `status.md` only;
no source change). Build and tests: `swift build --build-tests` clean;
`swift test --filter PhotoAppTests`: "Test run with 58 tests in 8 suites
passed after 3.417 seconds".

**Verdict.** C3 is fixed, and I checked it with my own mutations. No new
findings. The branch is ready for QA.

### Mutations of `PhotoVisit` (each reverted, tree clean after; E-T15 alone)

| Mutation | Result |
|----------|--------|
| A new `@ObservationIgnored var extraTask: Task<Bool, Never>?` | Fails: "recorded an issue at EditorVisitTests.swift:448:33: Issue recorded" (the catch-all) |
| A new `extraRun: (id: Int, task: Task<Void, Never>)?` | Fails, the same catch-all |
| A new `extraTasks: [Task<Void, Never>] = []` | Fails, the same catch-all |
| A new observed `var observedExtra: Task<Void, Never>?` (stored as `_observedExtra`) | Fails: `task != nil`, `task?.isCancelled == true`, `checked.count == 26` |
| `spotNudge?.task` dropped from `cancelAll` | Fails: `EditorVisitTests.swift:439:17: Expectation failed: task?.isCancelled == true` |
| `pendingRender?.cancellation` dropped from `cancelAll` | Fails: `EditorVisitTests.swift:443:17: Expectation failed: token?.isCancelled == true` |
| A nested `struct MutationHolder { var task: Task<Void, Never>? }` held as `holder`, with a running task | Passes, as the new comment and the `status.md` row say ("a task held inside another type whose name doesn't say so") |

### The type-name match

- **False positives.** It cannot misfire on an existing property. E-T15 passes
  at `709df48`, so no current property reaches the catch-all with `Task<` or
  `RenderCancellation` in its type name. The 26 handled ones are pinned by
  `checked.count == 26`: 19 `Task<Void, Never>?`, the sample-pixel task, 4
  `RenderCancellation?`, `spotNudge` and `pendingRender`.
- **Skipped properties.** It does not skip one today. The match uses
  `String(describing:)` of the dynamic type, which spells out generics,
  optionals, tuples and collections. It sees through typealiases, and the
  labels are un-prefixed, so observed properties match too (shown by the
  `_observedExtra` mutation).
- **The gap it leaves.** The only gap is the one documented: a task or token
  held inside another named type. I looked for one in the stored fields of
  the value types the visit holds (`PendingDetection`, `CropSession`,
  `CameraMatteSurvey`, `SharpeningMapState`, `SharpeningMapLiveFrame`,
  `FringeSamplePixels`, `SpotNotice`) and found none. The actors
  (`LiveRenderSession`, `LiveRegionRenderer`, `SharpeningMapRefiner`) hold
  none of the visit's tasks.
- **The comment and the `status.md` row** say what the test now does and what
  it leaves unseen. The 26 in the row matches the test.

### Stability

`EditorVisitTests|EditorLiveModeLeakTests` (18 tests):

- 10 of 10 passed unloaded ("Test run with 18 tests in 2 suites passed after
  1.471 seconds").
- 5 of 5 passed with 28 CPU-bound processes (3.195 to 3.485 s).

E-T15 is synchronous after setup, so the change adds no timing.

## Pass 4

Date: 2026-12-16. Reviewed by reading only, as asked: `f224776..bf17e31`
(`c371c33` QA record, `a8a14e1` sign-off record, `4da164f` merge of
`origin/develop` at `ae11068`, `bf17e31` the suite limit). No build or test
was run in this pass.

**Verdict.** No new findings. Since pass 3, the code changes are exactly what
`develop` brought plus the one token in `bf17e31`.

- **Diff against develop.** `git diff f224776..HEAD -- Sources Tests`,
  leaving out `EditorVisitTests.swift`, is byte-identical (ignoring the
  `index` lines) to `git diff 2c25e92..ae11068 -- Sources Tests`. That covers
  7 test files: the #410/#413 limits, `FailedSaveTests.swift` and
  `SidecarSyncTests.swift`. `2c25e92` is the `develop` commit the branch last
  merged (`b31212b`'s second parent) and an ancestor of `ae11068`. The only
  other code change is `bf17e31`'s
  `.timeLimit(.minutes(1))` → `.timeLimit(.minutes(10))` on the
  `EditorVisitTests` suite (`EditorVisitTests.swift:14`).
- **The merge.** `git show --remerge-diff 4da164f` is empty, so no conflict
  was resolved by hand. `git diff 4da164f^2 4da164f -- Sources Tests` touches
  only part 1's three files (`AdjustmentEditor.swift`, `PhotoVisit.swift`,
  `EditorVisitTests.swift`), which is the branch's own change on top of
  `develop`. Every commit in the range is signed (`G`), except `ae11068`,
  which is `develop`'s GitHub merge commit.
- **The ten-minute limit.**
  - **Correctness.** No test in the suite depends on the limit to pass or to
    fail on purpose. Its waits (`waitUntil`, `pollUntil`, `settle`,
    `awaitCompletion`) end only on their condition or on cancellation by the
    limit, and each records an issue when cancelled. Every awaited condition
    is one that comes true when the code works. E-T8's `.hang` detection,
    E-T15's hour-long sleeps and E-T16's `Gate` (opened in a `defer`) are
    never awaited past their checks.
  - **Downside.** A wait that never comes true now fails after up to 10
    minutes instead of 1. A `pollUntil` (E-T7, E-T10, and the #409 suite)
    spins with `Task.yield()` on the main actor all that time. That makes a
    regression slower and costlier to report, but the result is the same.
  - **Consistency.** This matches what the owner signed off for the other
    app suites in #410/#413 (`EditorLiveModeLeakTests` already carries 10
    minutes). Not a finding.

## Part 2: the library panels (L0 to L3)

Owner: code-reviewer. Date: 2026-12-16. Step 4 of `docs/WORKFLOW.md`.
Reviewed: `feature/split-library-model-part2`, `origin/develop..HEAD`
(`7d4f224..f419ebb`: L0 `9bff589`, L1 `bbb3095`, L2 `2902134`, L3 `e9e11f7`,
status `f419ebb`). Build and tests: `swift build --build-tests` clean;
`swift test --filter PhotoAppTests`: "Test run with 69 tests in 11 suites
passed after 3.749 seconds". The full `swift test` was not run.

### Verdict

Ready for QA once C4 is fixed. I read every changed call site against the
code it replaced, and the move preserves behavior. Each moved property keeps
its observation mark. Nothing moved runs inside `persist`, an undo step or
`finishRestore`, apart from the `historyChanged()` forwarder, which is
unchanged in place. The defaults key, debug-script commands and strings are
unchanged. The one real gap is a test check that cannot fail (C4).

### Findings

| # | Severity | Where | Finding | Failure | Rule |
|---|----------|-------|----------|---------|------|
| C4 | Should fix | `Tests/PhotoAppTests/LibraryPanelTests.swift:308-311` | "Entering clears what an earlier comparison left" can't fail. It sets `comparisonHDRStatus[.left] = .loading` and calls `compareAB()`. `compareAB()` enters the comparison and then itself writes a status for both sides, so `comparisonHDRStatus.count == 2` holds whether entering cleared anything or not. | Mutation: `loupeDisplay.comparisonEnded()` removed from `enterComparison` (`ComparisonActions.swift:62`). Result: "Test run with 69 tests in 11 suites passed after 3.748 seconds". A real regression there would leave the previous comparison's badge or spinner on a new pane until it renders. Fix: check `comparisonHDRStatus.isEmpty` (and the other two) right after `enterComparison()`, before the values are set; for example, split `compareAB()` into entering and setting. About 5 lines | Tests check what they say |
| C5 | Nit | `Tests/PhotoAppTests/LibraryPanelTests.swift:87-101` | The doc comment says "A failed read leaves the list not loaded and says so", but the test only reads A and then B. No read fails. | Mutation: `failed: true` → `failed: false` in `HistoryPanelModel.load`'s catch. Result: "Test run with 69 tests in 11 suites passed after 3.828 seconds". Either drop that sentence, or test the failed read if the harness can make one fail | Tests check what they say |

### Questions

None for the designer or product manager. Complexity `Hard` holds (the
failed-save restore's fan-out, `historyChanged()`), although the diff is
mostly mechanical.

### Checked and fine

- **Observation.** Every moved property keeps its mark, compared one by one
  with `origin/develop`:
  - History: `showsHistory`, `history`, `historyRevision` and
    `historyWantsKeyboard` were observed, and `isExpanded`, `list`,
    `revision` and `wantsKeyboard` are observed.
  - Presets: all five were observed, `presetImportChain` included, and so are
    the new five.
  - Loupe display: the observed ones stay observed (`loupeZoom`, the three
    `loupeHDR*` and `loupeHistogramIsHDR`, the four `comparisonHDR*`,
    `debugDisplayHeadroom`, `debugNoExtendedRange`). The ignored ones stay
    ignored (`gainMapFiles`, `displayHeadrooms`, `debugFlatScreen`,
    `debugFailsGainMapHDR`, `loupeGainMapReport`, `loupeFitCount`).

  The three models are `let`s, so reading one registers nothing on
  `LibraryModel` and needs nothing there: a `let` never changes. The derived
  values (`history.state`, `canShow`, `isOpen`) read the library's own
  observed properties through the ignored `weak var library`. `library` is
  set once in `init`, so they track `focusedItem`, `mode`, `editor.state`,
  `video.state` and `showsInspector` as before. No `withObservationTracking`
  in `Sources/PhotoApp` lists the moved names. No old name remains in
  `Sources`, `Tests` or `Scripts`, apart from `LibraryMenuState.loupeZoom`,
  which is that struct's own field.
- **Ordering and the write chain.** `historyChanged()` stays on
  `LibraryModel` as a forwarder (`HistoryActions.swift:18`). The editor's
  write closure, `VideoEditor` and `finishRestore`
  (`LibraryModel.swift:1779`) call it at the same points as before, and
  `FailedSaveTests`' restore test still checks the revision. Reverting from
  History, applying and previewing presets, `presetSheetWaits` and
  `presetImportSummary` did not move. Preset save, update, delete and rename
  were never on the write chain and still aren't.
  `LibraryModal.modalDidClose` sets `presetLibrary.managerPage = .report` at
  the same point.
- **Lifetimes.** All three models are `let`s made with the library.
  `history.library` and `presetLibrary.library` are `@ObservationIgnored weak`
  and set at the end of `LibraryModel.init`
  (`LibraryModel.swift:814-815`), as for `export` and `merge`.
  `LoupeDisplayModel` holds no back-reference. The models' tasks capture the
  model and either the library (`save`, `promptToSave`, as `self` did
  before) or the catalog. Nothing reads the models before `init` ends, so the
  `library == nil` guards can only fire after the library is gone, which
  doesn't happen while a window is open. They are unreachable in practice,
  as `status.md` says.
- **Comparison end.** The four sites (enter, Stop Comparing, ending without
  animation, `reconcileComparison`'s `.ended`) each wrote the same three
  clears in the same order (headroom, status, spinner) before, and none
  cleared the histogram. `comparisonEnded()` does exactly that, called at the
  same point in each. `walkComparison`'s three per-pane lines are exactly
  `forgetComparisonPane(_:)`.
- **Unchanged.**
  - The defaults key `inspector.showsHistory` is the same, read in the
    model's `init` without its `didSet`, as before.
  - Debug-script commands and their printed lines are unchanged; only the
    property paths behind them changed.
  - The localized strings moved file with the same literals.
  - `NotificationCenter` `.browserShouldTakeFocus` still posts with the
    library as its object.
  - The menus still call through the focused `model`.
- **The tests.**
  - The L0 tests pass on the unsplit model: `Sources` and `Tests` at
    `9bff589`, with the three new files removed, gave "Test run with 11 tests
    in 3 suites passed after 0.637 seconds". The tree was restored after.
  - At HEAD: 30 of 30 runs of the three suites passed unloaded (about
    0.62 s each), and 8 of 8 with 28 CPU-bound processes (about 1.8 s each).
    I stopped the burners by PID and none were left.
  - The waits are `waitUntil` on observed properties, `pollUntil` on undo
    registrations, and `settle()`. There are no sleeps.
  - The two mutations that fail only at the ten-minute limit come from
    `save`, `update`, `renameCollection` and `deleteCollection` being
    fire-and-forget `Task`s. The only completion signal is the list changing,
    so a broken refresh can only fail at the suite's limit. That needs a
    harness change (a per-wait bound), not a test fix. I did not re-run those
    two.
  - The `reconcileComparison` `.ended` site is untested, as `status.md` says.
    Mutation: removing its `comparisonEnded()` gives "69 tests … passed".

### The History bug (`status.md`, "Found on the way")

I can't see the cause from reading the code. What the code rules out:

- `Catalog.recordHistory` adds one row per saved write, in the write's own
  transaction, and does not merge rows.
- `historyChanged()` runs in each landed write's closure, so `revision` goes
  up once per write whether or not the inspector is shown.
- `HistoryPanelModel.load` reads `editHistory(forVersion:)` straight from the
  catalog, without filtering.

So with both writes awaited, a load that runs after them must list two
entries. The fault is in when `HistoryPanel`'s `.task(id: Reload(…))` runs.
The panel lives inside `.inspector(isPresented: $model.showsInspector)`
(`MainView.swift:17`, `InspectorView.swift:48`), and one entry means a load
ran after the first write but none after the second. That behavior is
SwiftUI's handling of a hidden inspector's content, which only an app run
can show. A question for that run: is the number seen the model's
(`entries N` in `history`'s line) or the table's (`rows N`)? If they differ,
the fault is in `HistoryTable.updateNSView` instead. It is the same on
`develop`, so it is not part of this diff.

### Not filed (part 2)

- `comparisonHDRHistogram` still isn't cleared when a comparison ends, as
  before the split (`status.md`'s note). That is unchanged behavior.
- `HistoryPanel.header` declares `@Bindable var history = model.history`
  inside a helper function. It builds and works, but nearby code binds
  through the view's own `@Bindable` model. This is style only, so it is not
  a finding.

### Follow-up

| # | Result | Commit |
|---|--------|--------|
| C4 | Fixed. The test now checks the panes are empty right after entering, before anything is written | `e74919a` |
| C5 | Fixed. The test now makes a real failed read and checks the list and the panel's state | `e74919a` |

## Part 2, second pass

Date: 2026-12-16. Reviewed: `b9983a1..e74919a` (`LibraryPanelTests.swift`
and `status.md` only; no source change). Build and tests:
`swift build --build-tests` clean; `swift test --filter PhotoAppTests`:
"Test run with 69 tests in 11 suites passed after 3.797 seconds".

**Verdict.** C4 and C5 are fixed, and I checked each with my own mutations.
No new findings. Part 2 is ready for QA.

| Mutation (each reverted, tree clean after) | Result |
|----------|--------|
| `loupeDisplay.comparisonEnded()` removed from `enterComparison` (`ComparisonActions.swift:62`) | "Test run with 69 tests in 11 suites failed after 3.811 seconds with 3 issues": `LibraryPanelTests.swift:317-319`, the three `isEmpty` checks in `expectCleared()`, from the check right after `enterAB()`. Before the fix this passed |
| `failed: true` → `failed: false` in `HistoryPanelModel.load`'s catch | "… failed after 3.825 seconds with 2 issues": `:108` `model.history.list.failed`, `:109` `model.history.state == .unavailable(.failed)`. Before the fix this passed |

### Checked and fine

- **C4.** The test fills both panes after `endComparison()` and then enters,
  so entering is the only thing left that can clear them. The check runs
  before `fillBothPanes()` writes the new panes' values.
- **C5: the failed read is genuine.** `ALTER TABLE editHistory RENAME TO
  editHistoryAway` makes `Catalog.editHistory(forVersion:)` fail with
  "no such table". The mutation result shows the catch path really ran. No
  trigger or view in `CatalogSchema.swift` refers to `editHistory`, so the
  rename and the rename back change nothing else.
- **C5: nothing is left behind.** The rename back runs in the same test
  (`#expect` doesn't throw, so it is always reached unless a `try` throws),
  and the next read lists the entry again. Each `ScratchLibrary.with` makes
  its own catalog under a fresh `PhotoAppTests-<UUID>` folder
  (`ScratchLibrary.swift:57-58`), so even a test that stopped midway could
  not affect another test.
- **`import GRDB` in PhotoAppTests.** `FailedSaveTests` already imports it.
  `catalog.database` is public.
- **The test now sets `model.mode = .loupe`.** It needs that for
  `history.state` to say `.entries(1)` and then `.unavailable(.failed)`.
- **Stability.** 20 of 20 runs of the three panel suites passed (about
  0.63 s each). The added checks are synchronous after the awaited loads, so
  they add no timing.

## Part 2, third pass

Date: 2026-12-16. Reviewed: `b514481..a08890f` (one commit, the fix for QA's
Q1: `DebugHistoryCommands.printState` plus `status.md`). Build and tests:
`swift build --build-tests` "Build complete! (0.77 sec)", exit 0, no
warnings; Xcode 26.3 `swift build --build-tests --scratch-path
.build-xcode26.3` "Build complete! (0.12s)", exit 0, no warnings (both
scratch folders already had `DebugHistoryCommands` compiled from this content
at 14:41). `PhotoAppTests`: "Test run with 69 tests in 11 suites passed after
3.874 seconds."

### Verdict

No new findings. The guard is right and enough to stop the crash, and
neither compiler reports a type-check problem in the file. Ready for
qa-tester to recheck Q1.

### Checked and fine

- **The guard is sufficient, from the code.** `HistoryTable.Coordinator` is
  the table's data source. Its `update(entries:)` (`HistoryPanel.swift:236-259`)
  sets `entries` and then, in the same call, either inserts and removes rows
  or calls `reloadData()`. So after any update, `numberOfRows` equals
  `coordinator.entries.count`, and that holds whenever `printState` runs,
  because both run on the main actor.
  - The only gap is the one QA found: the **model's** `history.list.entries`
    is ahead of the coordinator until SwiftUI's next `updateNSView`.
  - With `index < numberOfRows`, `view(atColumn:row:makeIfNecessary:)` is
    never asked for a row the table lacks. That rules out the
    `NSTableViewException`, and also keeps `entries[row]` in
    `tableView(_:viewFor:row:)` (`:270`) in bounds.
  - The check and the request are in one synchronous expression, so the row
    count can't change between them.
- **The other direction.** The model can also have *fewer* entries than the
  table, for example after a focus change. The loop then runs over fewer
  indices, all below `numberOfRows`, so this case was safe before the fix too.
- **`findTable`** matches only `HistoryTable.KeyTableView`, so the sidebar's
  outline view (an `NSTableView` subclass) can't be picked up. Column 0
  always exists.
- **Output format.** A row with no table row prints `drawn -`, the token that
  was already used for no table or no cell. The state line's `entries N … rows
  M` shows why. No script in `Scripts/` or `Tests/` reads the `history row`
  lines.
- **Engineer's evidence.** The race did not happen on this machine (0 of 21),
  so the engineer showed the exception path with a standalone AppKit program
  instead. That program, plus the code reading above, is enough evidence for
  a guard that only prevents an out-of-range call. QA should still recheck on
  the machine where it crashed (5 of 6 runs before the fix).
- **The SourceKit diagnostic at 44:25.** That position is the `\(table !=
  nil)` interpolation in the long `print` (lines 42-45). Commit `bbb3095`
  last changed lines 42-43; `a08890f` doesn't touch the statement. I ran each
  compiler's front end with `-typecheck -warn-long-expression-type-checking=10`
  on all of `Sources/PhotoApp`, using the modules already built.
  - The Xcode 26.3 toolchain and the default toolchain (Swift 6.4.4) both
    gave exit 0 and no errors.
  - Neither reported the print statement over 10 ms.
  - The slowest expression in the file was the `for … where` at `:17:36` (175
    ms on 26.3, 189 ms on 6.4.4), unchanged by this branch.
  - The slowest in the module were other debug-command files, about 0.5 to
    0.66 s each.
  - So the diagnostic comes from the editor's SourceKit session, not from
    the compilers. A likely cause is an editor that had not resolved the
    modules yet. That is a guess I could not check without running the
    editor.

### Not filed

- When the table is behind, `history row i` pairs the model's entry `i` (its
  label) with the table's cell `i`, which may be a different entry. The
  `rows` count on the state line shows when that happens. It is debug output
  only, it was there before this fix, and no script reads it.

## Part 3: background work (L0, L4 to L6)

Owner: code-reviewer. Date: 2026-12-16. Step 4 of `docs/WORKFLOW.md`.
Reviewed: `feature/split-library-model-part3`, `a5b567e..94dee75` (5 commits).
I read the diff against the code it replaced on `origin/develop`, not
against `status.md`.

Builds and tests:

- `swift build --build-tests`: "Build complete! (0.51 sec)", exit 0, no
  warnings.
- Xcode 26.3 (`DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer
  swift build --build-tests --scratch-path .build-xcode26.3`): "Build
  complete! (0.12s)", exit 0, no warnings.
- Both scratch folders' `FailedSaveTests` objects were newer than the file
  (19:02:36 and 19:40:46, against the file's 19:02:12), so both builds
  compiled its current content.
- `PhotoAppTests`: "Test run with 82 tests in 14 suites passed after 8.371
  seconds."

### Verdict

The move preserves behavior. Every moved function matches the one it
replaced, line for line, apart from the receiver. That covers the sidecar
schedule, pause and resume, the disk check and settling, the folder batch,
its progress and cancel, warming, the analysis, and accept and dismiss with
their undo steps. The call order in `persist`, `finishRestore`,
`didFinishCopyImport` and the folder batch is unchanged.

Two findings, both about tests:

- **C6.** S2, the stated gap, can be closed with a short, deterministic
  test. The reason given for leaving it open does not hold.
- **C7.** One assertion is vacuous.

Ready for QA once C6 is fixed or ruled on.

### Findings

| # | Severity | Where | Finding | Failure | Rule |
|---|----------|-------|---------|---------|------|
| C6 | Should fix | `Tests/PhotoAppTests/LibraryBackgroundWorkTests.swift:356-359` (suite comment); `status.md`, Part 3, Tests, "Not covered" | The pause is left untested. The reason given is "the pause is `SidecarSync`'s own state, which nothing outside it can see". It can be seen: a run started while the queue is paused writes nothing (`SidecarSync.swift:60-67`). So `pause()` and `resume()` can be tested on the model directly, without going through a removal | Today nothing in the app's tests fails when sidecar writing is not paused around a removal. Two mutations show it: deleting `library?.sidecars.pauseQueue()` (`SidecarSyncModel.swift:91`) is S2 and passes; deleting `await sidecarSync.pause()` from the removal (`LibraryOpsActions.swift:256`) passes all 82 `PhotoAppTests` ("82 tests in 14 suites passed after 8.411 seconds"). If the pause stops working, a sidecar can be written for a photo while it is being removed, which `SidecarSync.pauseQueue`'s doc says must not happen. I ran a scratch test, deleted afterwards (steps below): passed 5 of 5 (4.82 to 4.92 s); under S2 it failed with "Expectation failed: !FileManager.default.fileExists(atPath: sidecar.path)", 1 issue. It does not cover the removal's call to `pause()`, which only reading the code checks, as before the split. Also fix the suite comment and the status line | Tests: L-T6; risk area (sidecar writing) |
| C7 | Nit | `LibraryBackgroundWorkTests.swift:420`, and the comment at `:390-391` | `#expect(!FileManager.default.fileExists(atPath: b.path))` can't fail, so "the removed photo has no sidecar" checks nothing about the removal. B is never changed. Adding a photo fires no `sidecarQueue` trigger (`CatalogSchema.swift:328-357`: only rating, flag and label updates, keyword changes and descriptive fields do), and a run writes only queued images (`SidecarState.swift:81`). So B never gets a sidecar, with or without the removal | Rate B, behind the gate and before `confirmRemoval`, so that B has a queued change when the removal starts. The check then shows that the removal took B off the queue. Otherwise drop the line and the clause in the comment | Tests: no vacuous assertions |

The scratch test for C6 was in an untracked file, built, run, mutated and
then deleted; the tree is clean. In outline:

1. Turn writing on; `syncRuns`.
2. `await model.sidecarSync.pause()`.
3. Set A's rating to 3; `settle`; `#expect(task != nil)`; `syncRuns`.
4. `#expect(!fileExists(A.xmp))`.
5. `model.sidecarSync.resume()`; `syncRuns`.
6. `#expect(rating == 3)`.

A check that a run still waiting out its delay is cancelled (`if !isInRun {
task?.cancel() }`) would need a timing bound, such as `pause()` returning in
well under 1.5 s. That is optional; I am not asking for it.

### Questions

None for the designer or product manager.

### Checked and fine

- **Sidecar sync, against `SidecarActions.swift` and `LibraryOpsActions`
  on develop.**
  - `schedule()`, `checkForDiskChanges`, `refreshDiskChanges` and
    `resolveDiskChanges` are the same code.
  - `pause()` and `resume()` are the old private `pauseSidecarSync` and
    `resumeSidecarSync`, called at the same two points in `removeInOrder`.
  - `persist` still calls `schedule()` as the last statement of each queued
    write (`LibraryModel.swift:1590`). I checked this by mutation: removing
    the call gave 2 issues, `:385` and `:426`.
  - `writesSidecars` keeps the key `sidecars.write` and its default of
    `true`, read from `UserDefaults.standard` in the initializer, so no
    `didSet` runs at launch. Off still means `schedule()` returns at its
    first guard; S3 is the test for that. `resume()` and
    `didFinishCopyImport` go through the same guard. `MergeModel` checks the
    setting as before.
  - Nothing new can write a sidecar: no writer in `SidecarSync` changed, and
    no new caller of `schedule` or `processQueue` was added.
  - `anOutsideEditIsCountedLeftAloneAndSettled` checks, through the model,
    that a sidecar another app changed is left alone (`:467`).
  - On develop, nothing outside the model wrote `diskChangeCount`,
    `diskChangeRevision` or `isCheckingDisk`. `LibraryMenuState.isCheckingDisk`
    is that struct's own property. So `private(set)` is safe.
- **`syncRuns`.** A run's `Task` is a new value each time, so the same task
  coming back means a run kept its task. I checked this by mutation: deleting
  `task = nil` gave "failed after 1.827 seconds with 9 issues" and no hang.
- **Folder import, against develop's `importFolders` and the code it
  called.**
  - Queueing, the batch position, `didProgress`'s generation and
    `filesProcessed` guard, the cancel path, the message rules and the first
    project's selection are the same code.
  - Masters are referenced only: `Importer.importFolder` is the only call,
    and `aFolderBecomesAProjectInPlace` compares the folder's bytes before
    and after.
  - `finishFolder` keeps its order: volumes, projects, then
    `folderImported`. That runs `sidecarSync.schedule()` and then
    `keywordSuggestions.suggest`, the old order.
  - `didFinishCopyImport` keeps its order too, with `warmPreviews` and
    `suggest` reached through the models.
- **`FolderImportLibrary`.** Its members are the library members the old
  code used, and no more. `sidebarSelection { get set }` keeps its `didSet`
  through the class-bound existential. `report` and `reloadItems` match the
  library's signatures without their default arguments, so the call sites
  now pass `warning: false` and `focusVersionID: nil`, which were the
  defaults. It is a real seam, but nothing tests through it with a fake yet.
- **Keyword suggestions.**
  - The suggester defaults to `VisionKeywordSuggester()` in
    `LibraryModel.init`, and `LibraryModel.open` passes none, so the app
    keeps Vision's suggester.
  - Accept and dismiss keep their order: `persist`, then
    `afterPendingWrites`, then the undo registration. The undo handlers run
    their writes on `library.persist` as before.
  - The undo target claim holds. Nothing in `Sources` or `Tests` calls
    `removeAllActions(withTarget:)`. There are three plain
    `removeAllActions()` calls (`LibraryModel.swift:1754` and `:1763`,
    `LibraryOpsActions.swift:279`), and they clear every target. The new
    target is owned by the library and lives as long as it does.
  - Pairs: the catalog calls are unchanged, and `aPairSharesAnAcceptedSuggestion`
    covers them.
- **`finishRestore`.** It is still the one place that puts the window back.
  The only change is two calls swapped in place:
  `sidecarSync.refreshDiskChanges()` and `keywordSuggestions.readAgain()`.
- **Observation, lifetimes and tasks.**
  - Each moved property keeps its observed or `@ObservationIgnored` status.
  - The three models hold `library` weakly, and the library holds them as
    `let`s, so there is no cycle.
  - The tasks capture the model and a strong local `library`, as the old
    ones captured `LibraryModel`.
  - `@Bindable` locals in `BrowserView` and `SettingsView` bind the drop
    target and the setting.
- **The L-T7 addition.** It is not vacuous. Scratch libraries never call
  `start()`, so the 5-second disk check that would also bump
  `diskChangeRevision` never runs in the test.
- **Determinism.** The new suites and `FailedSaveTests` passed 10 of 10
  runs idle, each "32 tests in 5 suites passed" (6.08 to 6.18 s). Under load
  (14 CPU-bound `perl` loops, one per core, stopped by PID afterwards, none
  left) they passed 5 of 5 (7.02 to 7.26 s).
  - Structurally: every wait is on an observed property (`waitUntil`), a
    polled one (`pollUntil`) or an awaited task. The `revision` waits can't
    pass early, because `progress` is set in the same synchronous step as
    each intermediate bump and is cleared only at the end.
- **`test-app.sh addfolder`.**
  - Scratch only: `$work/more` and the scenario's own library.
  - Ordering: `addfolder` sets the task before the command returns, so
    `await import` can't pass early. The batch selects the project before
    `isRunning` clears, and `await grid` then waits for that reload.
  - A late live refresh can't put All Photos back: `reloadItems` cancels the
    reload before it, and the live refresh reloads only while All Photos is
    selected.
  - Sidecars are left out of the before-and-after comparison. The scenario
    adds about 5 s to the pre-push hook. I see no flake path.
- **SourceKit's `FailedSaveTests.swift:555:94` diagnostic.** Neither compiler
  reports it (the builds above). `model.history` is `HistoryPanelModel`,
  which has `revision` (`HistoryPanelModel.swift:25`). Before part 2,
  `LibraryModel.history` was an `EditHistoryList` (`2c25e92`,
  `LibraryModel.swift:519`), so the editor's index is stale.
- **Spot checks of the engineer's mutations.** S9 and S11 reproduced as
  reported (above).

### Not filed

- `FolderImportModel.runBatch`'s `guard let library else { return }`
  (`:111`) would leave the queue running, and the `repeat` loop at `:99-101`
  would then spin on the main actor. It can't be reached: the library
  creates the model, sets `library` in its `init`, and lives for the app's
  life. A batch holds the library strongly while it runs.
- The `README.md`, `docs/SCOPE.md` and `CLAUDE.md` scenario counts are noted
  under **README** in `status.md`. They are the product manager's at Ship.

## Part 3, second pass

Date: 2026-12-16. Reviewed: `c579758..4734cb3`, one commit, which touches
only `Tests/PhotoAppTests/LibraryBackgroundWorkTests.swift` and `status.md`.
No source changed.

Builds and tests:

- `swift build --build-tests`: "Build complete!", no warnings.
- Xcode 26.3 test build: "Build complete! (4.20s)", no warnings.
- `PhotoAppTests`: "Test run with 84 tests in 14 suites passed after 8.953
  seconds."

### Verdict

C6 and C7 are fixed and there are no new findings. The removal test's hold
is honest: it holds the removal's real catalog write and nothing else. It
does not depend on timing, it can't deadlock, and it fails under R1, S2 and
R2. Part 3 is ready for QA.

### Follow-up

| # | Status | Commit | Note |
|---|--------|--------|------|
| C6 | Fixed | `4734cb3` | Two tests: `pausedItWritesNothingUntilResumed` (the model's `pause()`/`resume()`) and `aRemovalPausesSidecarWritingWhileItRuns` (the removal's own pause). The suite comment and `status.md` no longer say the pause can't be seen |
| C7 | Fixed | `4734cb3` | The vacuous line and its comment clause are gone from `aRemovalResumesSidecarWritingWhenItEnds`. The new removal test rates B before the removal, and its `!fileExists(B.xmp)` (`:516`) fails under R1 and S2 (below) |

Mutations (each reverted, tree clean after; filter `SidecarSyncModelTests`):

| Mutation | Result |
|----------|--------|
| R1: `await sidecarSync.pause()` deleted (`LibraryOpsActions.swift:256`) | "failed after 5.070 seconds with 4 issues": `:503` `!written()`, `:505` `run.value == Report()`, `:514` `after.written == 1`, `:516` `!fileExists(b)`. The removal test failed in 0.308 s, with no wait on the hold's bound |
| S2: `library?.sidecars.pauseQueue()` deleted (`SidecarSyncModel.swift:91`) | "failed after 5.109 seconds with 5 issues": the same four, and `:447` in `pausedItWritesNothingUntilResumed` |
| R2: `sidecarSync.resume()` deleted (`LibraryOpsActions.swift:262`) | "failed after 5.088 seconds with 3 issues": `:514`, and "no such file" A.xmp in both removal tests |

### Checked and fine

- **The hold tests the removal's real path.**
  - The scratch catalog is a `DatabasePool` (`Catalog.open`, through
    `LibraryOpening`), which has a single writer connection. The function and
    the temporary trigger are added on that connection, so they fire inside
    the removal's own delete from `image`, in its own write.
  - The trigger only runs a `SELECT` of a function that returns NULL, so the
    removal changes nothing it would not have changed anyway.
  - `removeInOrder` calls `pause()` before `remove()`, in the same queued
    closure, so the hold is reached only after the pause. That ordering is
    exactly what the test asserts.
  - In WAL mode readers see the committed state. Unpaused, the test's run
    reads A and B as queued and writes a sidecar file before its first
    catalog write, which then waits on the held writer. So `written()`
    becomes true and the poll ends. R1 shows this: 0.308 s.
  - What the test doesn't cover: its run is started on `SidecarSync`
    directly, not by the model's task, so `pause()`'s cancel-and-wait branch
    is not exercised here. `status.md` says so.
- **No timing dependence.** Every wait ends on an event: `hold.entered`,
  then `ran || written()`, then `!isRemoving` (observed), then `settle`. A
  paused `processQueue` returns before touching the catalog
  (`SidecarSync.swift:95`).
- **No deadlock.**
  - The hold blocks GRDB's writer dispatch thread, not a Swift concurrency
    thread or the main actor.
  - Between the hold and its release, the main actor does no synchronous
    catalog write. It reads `onlineVolumeIDs` and `sidecars` from memory,
    creates the task and polls.
  - Scratch libraries never call `start()`, so no volume observer or disk
    check runs.
  - If something went wrong, the 60 s bound releases the writer and the test
    fails rather than hangs. If the removal ever stopped deleting from
    `image`, `pollUntil { hold.entered }` would run to the suite's 10-minute
    limit and fail; it could not pass by mistake.
- **Cleanup.**
  - `defer { hold.release() }` covers a throw after the hold. A second
    `signal()` is harmless, since there is only one wait.
  - `DROP TRIGGER` runs once the removal has ended. The function stays
    registered on that connection but is called only by the dropped trigger.
  - The catalog is the test's own and is removed with its folder, so nothing
    reaches another test.
- **C7's check can fail.** It failed under R1 and S2 (`:516`): B's sidecar
  was written for a photo being removed. That is the failure the pause
  exists to prevent.
- **Determinism (run count).**
  - The sidecar suite passed 15 of 15 runs idle, each "5 tests in 1 suite
    passed" (4.99 to 5.10 s).
  - Under load (28 CPU-bound `perl` loops, two per core, PIDs 72956-72983,
    stopped by PID, none left) it passed 10 of 10 (5.49 to 5.69 s), and
    `PhotoAppTests` passed once ("84 tests in 14 suites passed after 18.226
    seconds").
  - The removal test itself takes about 0.3 s.

## Part 3, third pass

Date: 2026-12-16. Reviewed: `54c4e7b..e2cbd36`, one commit: the
engineer's fix for QA's Q2. It changes only `Scripts/test-app.sh` and
`status.md`.

The engineer could not reproduce the window-less hang, so I judged the fix by
reading it. Runs:

- `zsh -n Scripts/test-app.sh`: exit 0.
- `Scripts/test-app.sh --bundle build/Gus.app`, bounded at 1200 s, with
  nothing else running: "test-app: 8 passed, 0 failed (37 s)", exit 0. The
  bundle dates from 20:12, after the last source change on the branch.
- After the run, neither `$TMPDIR/me.sesser.gus.apptest.savedState` nor
  `~/Library/Saved Application State/me.sesser.gus.apptest.savedState`
  existed, and no copy of the app was left running.

### Verdict

The fix is safe and right for what is known. One Nit: the script comment
states as fact a cause the evidence doesn't show. Ready for QA's recheck.

### Findings

| # | Severity | Where | Finding | Failure | Rule |
|---|----------|-------|---------|---------|------|
| C8 | Nit | `Scripts/test-app.sh:19-22` | The comment says "a launch that ends with exit 1, 2 or 64, or is killed, leaves that state behind". The engineer showed that existing state survives launches that exit 1 (made with `-NSQuitAlwaysKeepsWindows YES`), and also that "in my runs, launches never left state behind on their own", killed ones included. QA saw restoring launches after `checks`, but not what made the state. So the comment presents a cause as fact. The rest of the comment ("once a launch restored from it and opened no window, so every later launch … hung") matches QA's log | A later reader takes the cause as known. Suggested wording: "state can be left behind (QA saw launches restore it after the `checks` scenario; what leaves it is not known)" | Comments match the evidence |

### Checked and fine

- **The two `rm -rf` paths.**
  - `test_id` is set unconditionally at `:71` as
    `"$release_id.apptest"`. It can't be empty: at worst it is `.apptest`.
    It always ends in `.apptest`, so it can never be the release
    identifier (`me.sesser.gus`).
  - `--bundle` and `--keep` don't touch it.
  - Every exit before `:114` (option errors, the session skip, a failed
    build or photobench) happens before `trap cleanup EXIT` is set, so
    `cleanup` can't run before `test_id` exists. `INT` and `TERM` only get
    `exit 130` from `:115` on, too.
  - `forget_window_state` is called at `:111` (in the trap) and at `:123`,
    both after `:71`.
  - Both paths are quoted and end in `/$test_id.savedState`, a single named
    folder.
  - `${TMPDIR:-$(getconf DARWIN_USER_TEMP_DIR)}` is safe under `set -u`.
    If both are empty, the path is `/<id>.apptest.savedState` at the root:
    one named entry that doesn't exist and that the user can't write, never
    a parent folder.
  - The old `~/Library/Saved Application State` removal was already in
    `cleanup`; it has only moved into the function.
- **The app ignores the extra pair.**
  - `LaunchOptions.init(arguments:)` (`Sources/PhotoCore/Launch/LaunchOptions.swift`)
    walks every argument. `-ApplePersistenceIgnoreState` and `YES` each fall
    to `default: break`. Neither is one of the four keys, so neither can be
    taken as a key's value, and `--library-root <folder>` and
    `--debug-script <script>` are read as before.
  - That is the only argv reader in the app (`LaunchOptions.current`).
    `DebugScript` and `LibraryLaunchGuard` both take `LaunchOptions`.
  - Even if `libraryRoot` were lost, `LibraryLaunchGuard.decide` refuses a
    launch whose bundle identifier isn't the release one (the copy's is
    `….apptest`). So the new arguments can't make a launch open the real
    library.
  - The pair is a value-taking `-key value` option, as
    `.claude/rules/ui-checks.md` requires, so AppKit sees no stray document
    argument. The suite run above shows every scenario's window opened,
    `refusal`'s exits 75 and 65 included.
  - `start` (`:146`) is the only place the script runs `"$exe"`, so every
    launch gets the flag.
- **zsh and the hook.** `zsh -n` passes. The function uses only quoted
  expansions. `Scripts/hooks/pre-push:135` calls `Scripts/test-app.sh` with
  no arguments, and the script's options and exit statuses are unchanged.
- **What the fix rests on.**
  - QA's log of the hung launch, which restored and then opened no window.
  - The engineer's checks: with the flag, all 210 launches in 15 runs
    logged `hasPersistentStateToRestore=0`, and AppKit's own message says
    existing state is not touched and new state goes to `$TMPDIR`.
  - So a flagged launch never takes the restoring path that hung, whatever
    state is stored. Removing `$TMPDIR/<id>.savedState` is tidying: flagged
    launches don't read it.
  - Whether this ends the hang can only be shown if the stuck state comes
    back. `status.md` says as much.

## Part 3, fourth pass

Date: 2026-12-17. Reviewed: `ad64b08..00f46fd` (`7c7c6c3`, `cd0cab0`,
`349fac0`, `00f46fd`). I only read; no build or test was run, because a
full test run was in progress in this worktree.

- **Files changed:** `README.md`, `Scripts/test-app.sh`, `docs/SCOPE.md` and
  `qa.md`. Nothing under `Sources/` or `Tests/`, and not `Package.swift`.
- **Checks run:** `zsh -n Scripts/test-app.sh` exits 0, and
  `Scripts/test-app.sh --help` prints and exits before doing anything.

### Verdict

C8 is fixed. There are two new findings, both in text: C9, the script's
`--help` now stops mid-sentence, and C10, the new `docs/SCOPE.md` sentence
claims checks the scenario doesn't make. Both are a few lines to fix before
the pull request; neither touches code.

### Findings

| # | Severity | Where | Finding | Failure | Rule |
|---|----------|-------|---------|---------|------|
| C9 | Should fix | `Scripts/test-app.sh:41` (`sed -n '2,22p'`), with the header at `:2-27` | `--help` prints a fixed range of lines, 2 to 22. Before `e2cbd36` the header ended at line 22; the Q2 comment made it 4 lines longer and `7c7c6c3` one more. I missed this in the third pass | `Scripts/test-app.sh --help` now ends "…so every later launch of the copy hung the same way", cut off mid-sentence. It no longer shows `TEST_APP_LAUNCH_LIMIT`, `TEST_APP_PHOTOBENCH` or the skip without a window server. Develop's script (`54c4e7b`) prints through "window: the run is skipped, with status 0." Fix: `2,27p`, or a range that ends at the first line that isn't a comment, so it can't drift again | A regression in the script's own documentation |
| C10 | Should fix | `docs/SCOPE.md:1924-1926` | The new sentence says `addfolder` "checks the import, the sidecars and the keyword suggestions". The scenario (`Scripts/test-app.sh`, `scenario_addfolder`) checks none of the last two. It checks projects 1 → 2, library 6 → 9, 3 items listed, the Activity message, the folder's files unchanged, and the counts after a relaunch. It leaves sidecars *out* of the comparison and never looks at suggestions | `docs/SCOPE.md` claims the scripted suite covers sidecar writing and keyword suggestions for added folders; it does not. Suggested wording, after the script's own description: "adds a folder without copying; it becomes a project, its files untouched, and is kept after a relaunch". `docs/SCOPE.md` is the product manager's file, so the main session relays this | `docs/SCOPE.md` states what shipped features do |

### Checked and fine

- **C8: Fixed in `7c7c6c3`.** The comment now says the state "can be left
  behind (QA saw launches restore it after the `checks` scenario; what
  leaves it is not known)". That is exactly what QA's log and the engineer's
  runs show. The diff changes only lines that begin with `#`: 0 other `+`
  or `-` lines.
- **`README.md`.** "eight scripted scenarios (launch, checks, culling,
  editor, refusal, export, failedsave, addfolder)" matches `scenarios=` at
  `test-app.sh:57`, names and order. "About half a minute" still fits: the
  suite takes 37 s.
- **`qa.md`.** QA's own file; I checked it only for claims about code. It
  agrees with the script: the option on every launch, and the two removals.
- **CLAUDE.md rules.**
  - No brand values were added to code. The README and `docs/SCOPE.md` edits
    are the product manager's, made at Ship as `docs/WORKFLOW.md` assigns.
  - No goldens, migrations or dependencies were touched.

### Not filed

- `CLAUDE.md:67` still says "six scenarios" (now eight). It was already
  stale, and `CLAUDE.md` is the owner's file. `status.md` proposes the
  sentence under **README**.

## Part 3, fifth pass

Date: 2026-12-17. Reviewed: `ff921f2..96d54fb`, one commit that changes
`Scripts/test-app.sh` and `docs/SCOPE.md`. I only read; no build or test was
run, because a full test run was in progress.

Both are fixed, and there are no new findings.

### Follow-up

| # | Status | Commit | Note |
|---|--------|--------|------|
| C9 | Fixed | `96d54fb` | `--help` now runs `awk 'NR > 1 { if (!/^#/) exit; sub(/^# ?/, ""); print }'`. It prints from line 2 up to the first line that isn't a comment, so it can't drift as the header grows (details below) |
| C10 | Fixed | `96d54fb` | `docs/SCOPE.md:1924-1926` now says `addfolder` "adds a folder without copying: it becomes a project, its files untouched, and is kept after a relaunch". That is what `scenario_addfolder` checks: the new project, the folder's files unchanged, and the counts after a relaunch. It no longer claims sidecars or suggestions |

How I checked C9:

- `zsh -n` exits 0.
- `Scripts/test-app.sh --help` exits 0 and prints 25 lines. Its output is
  identical (`diff`) to the header at `:2-26` with `# ` removed, and it ends
  with "the app can't open its window: the run is skipped, with status 0."
- The system `awk` (version 20200816) handles `?` in the pattern.
- The re-wrapped header lines have the same words: the header text of
  `ff921f2` and of `96d54fb`, with `# ` removed and whitespace squeezed,
  compares equal (`cmp`).
- The only line changed that isn't a comment is the `-h|--help` line.
