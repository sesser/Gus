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

(Second pass: each finding with Fixed, Not fixed (and why) or Withdrawn, and the commit.)
