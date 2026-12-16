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
