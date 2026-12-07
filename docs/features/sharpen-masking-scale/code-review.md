# Sharpening Masking at reduced scale (#72): code review

Owner: code-reviewer. Date: 2026-12-06. Step 4 of `docs/WORKFLOW.md` (bug fix, first pass).
Reviewed: `bug/sharpen-masking-scale`, `0a3d493..0c1c717` (code in `38c36a6`; `b285605`, `b17a842` and
`0c1c717` are docs). Build and tests: `swift build` clean; full `swift test` 1946 tests in 251 suites
passed, 1 known issue (the existing one in "RAW decode settings");
`LARGE_RENDER_TESTS=1 swift test --filter LargeSharpeningMapTests` passed (kept-input frame at fit
0.032–0.036 s, whole 0.041–0.045 s; mean at fit, Masking 30, 0.927 = refined 0.927, estimate 0.504);
the CI toolchain build (`Xcode_26.3`, `--build-tests`) up to date and clean.

## Verdict

Not ready. The fix itself is right: a drag frame from the kept input is the refinement's own graph over
the same pixels, the key can't serve another stack's map, and nothing renders differently, so no pipeline
bump is needed. But putting the refiner actor in the live frame path makes every map frame wait for a
refinement that is filling its input (C1, measured: 0.011 s becomes 0.10–0.16 s on a 24 MP uncompressed
DNG, longer with no bound for slower decodes). That breaks the refiner's own design rule, the owner's
ruling ("the current estimate shows until the first full-resolution frame is ready") and design.md §16.
C2 is a narrower race that leaves a zoomed map at fit resolution.

## Findings

| # | Severity | Where | Finding | Failure | Rule |
|---|---|---|---|---|---|
| C1 | Blocker | `SharpeningMapLiveFrame.swift:35–37`; `SharpeningMapRefiner.swift:60–84, 92–101`; `AdjustmentEditor.swift:1674–1681` | Every sharpening-map live frame now awaits `refiner.renderFromKeptInput` before it can fall back to the estimate. The refiner is an actor and `render` is synchronous: it holds the actor for the whole decode and `materialize`. Its cancellation is checked only before the decode and after `materialize`, so `stopMapRefinement()` doesn't release it. A live frame asked for while a refinement fills its input waits until the fill ends, even when the answer is "no input for these values, use the estimate". The refiner's doc (lines 10–12: "a slow first refinement never holds up the live frames of a drag that starts meanwhile") no longer holds. The wait is outside `mapFrame`'s timer, so `keptMapFramesOverBudget` never sees it. | Map shown at fit on a raw. Drag Exposure and release, or pause a drag for more than 150 ms: the refinement starts a full-resolution decode. Grab Masking, or move again, within that time. The next map frame waits for the decode. Measured with a scratch test (not committed; 6000 × 4000 synthetic DNG, M4 Pro, debug build with PhotoCore at -O): the estimate alone took 0.011–0.013 s. The same frame asked for 5 ms after a refinement started (its token cancelled at once, as `noteChange` does) took **0.160, 0.097 and 0.096 s**, and came back an estimate (`isFullResolutionMap false`). The fill is 0.16 s on this uncompressed DNG (`LargeSharpeningMapTests`: "refined at fit 0.162 s (filled true)"). A compressed camera raw decodes more slowly (status.md: not measured), and a full-resolution decode with machine-learning noise reduction (`PreviewGenerator.decode` with `settings.machineLearning`) much more slowly, so the drag freezes for that long. Before this change the session drew those frames on its own actor during the fill. Possible fixes (the engineer's choice): let the editor decide on the main actor without asking the actor (for example, the refiner publishes the key it holds through a `Mutex`/`nonisolated` snapshot, or the editor records the pre-sharpening render hash of the last finished refinement), or make the kept-input path `nonisolated` over a lock-protected snapshot of `Input`. A test that starts `render` (filling), then times `SharpeningMapLiveFrame.render` for other values, can show it. | CLAUDE.md Concurrency (live work cancellable, not held up); status.md Ruling; design.md §5 and §16 ("A drag that starts while the first refinement is still running shows estimate frames… as before") |
| C2 | Should fix | `AdjustmentEditor.swift:1679` with `1717–1721` and `425–431` | A kept frame takes its size (`loupeIsZoomed ? nil : session.longEdge`) when it is asked for. A zoom change while it renders reschedules the refinement for the new zoom (`didSet`), but no render: `setLoupeViewport` renders nothing for a map (`canRenderRegion` is `.photo` only). The frame then lands at the old size, is marked `isFullResolutionMap`, and `stopMapRefinement()` cancels the new zoom's refinement. If that frame went over budget, it also sets `keptMapFramesOverBudget` for the new zoom, right after the `didSet` cleared it. | Map at fit, a Masking drag or a typed value. The last kept frame (2560 px, about 0.035 s) is in flight when the person zooms to 100% (Z, a double click, a pinch). It lands and cancels the zoomed refinement. The loupe at 100% shows the 2560 px map enlarged, marked as the full-resolution map, with no refinement and no spinner, until the next input. Before this change the frame was an estimate, which reschedules the refinement (`if pendingRender == nil { scheduleMapRefinement() }`), so the zoomed map became whole. The reverse (whole frame in flight, zoom to fit) leaves a whole-size map at fit, holding about 96 MB at 24 MP. Fix: record the zoom (or `longEdge`) the frame was asked for, and stop the refinement or set the flag only when it still matches; otherwise treat the frame like an estimate. | CLAUDE.md Concurrency (stale results); design.md §5 ("Input has paused… at any zoom") |
| C3 | Nit | `docs/USER_GUIDE.md:897–898` | "below 100% the estimate shows smooth, noisy areas as less sharpened": the map's estimate is the session's reduced decode at every zoom (`canRenderRegion` is `.photo` only, and the session renders the map at its fit `longEdge`). So at 100% and above it understates the same way, enlarged. design.md §5's new row says the same "(below 100%, …)"; see the Design question. | A reader at 400% who changes Exposure with the map shown sees the estimate understate, which the guide says happens only below 100%. | Guide matches behavior (`docs/WORKFLOW.md`, `docs/USER_GUIDE.md` is code) |

## Questions

- **Design question (designer, design.md §5):** the new row "A value is changing, in any other case" says
  the estimate differs from the full-size map "below 100%". For the map, the estimate is the reduced
  decode at every zoom (C3), so the qualifier should go, or say "at every zoom". Same for the guide (C3).
- **For the designer's F1 (sticky over-budget flag), not a new finding:** I agree with the review.
  `seconds` is the in-actor time only, so with C1 fixed the flag still measures only the mask. Note
  that, at zoom, each kept frame is a whole-size BGRA image (96 MB at 24 MP, about 180 MB at 45 MP)
  handed to the layer at drag cadence. Before, that happened once per pause. The budget doesn't measure
  the commit and texture upload, so the "drag stays smooth at 100% and 400% on a 45 MP raw" check in
  status.md's For a person list (the designer's M4) is the only check of that cost. Keep it there for QA.

## Checked and fine

- **Kept input key.** `key(for:)` (decode settings plus the render hash of the values with `sharpen` and
  `grain` reset) is the same key `render` has used since sharpen-mask-preview. `sharpeningInput` reads
  only `values.effective` minus the sharpening step (crop, upstream, local masks, `beforeSharpening`),
  which the hash covers. Grain comes after sharpening and the map doesn't read it, and `mapFrame` reads
  only `adjustments.sharpen`. A change to a mask's Sharpness or to any other control changes the hash, so
  the frame falls back (`fallsBackToTheEstimate`). The key can't serve a map for other non-Sharpening
  values.
- **Kept frame equals the refinement.** One `mapFrame` serves both; `zoomedIsWhole` shows worst 0.
- **Stale frames after a hide or purge.** `mapRefiner` is read when the frame is asked for. A frame
  landing after the map was hidden is dropped (`rendered.content != currentContent`). The old refiner
  and its input live only until that call returns. A re-show during the call shows a correct frame for
  its values, and the next request, from the new refiner, schedules the refinement.
- **Never left on an estimate** (apart from C2): an estimate frame with nothing pending still schedules
  the refinement. A kept frame followed by pending values renders those next. Refinements check
  `mapRefineGeneration`, which `stopMapRefinement` advances.
- **Over-budget flag resets:** zoom change (`didSet`), `finishSession`, `leaveSharpeningMap` (hide, end,
  overlay on). Its rule and its test are fine; whether it should be sticky is the designer's F1.
- **Isolation.** `SharpeningMapLiveFrame.render` is nonisolated and passes only Sendable values (`Adjustments`,
  `RenderCancellation`, actors), and `Frame` stays Sendable. Map frames had no overlay, and the session
  ignores the headroom for maps, so dropping `overlayMask` and `hdrHeadroom` changes nothing. The
  `requestedHeadroom` it leaves nil is read only on the photo's region path.
- **`maskFrameSize`** now comes from the full decode on kept frames. Only its proportions are used
  (`maskPoint`, the mask view, which the map hides), and the next photo frame sets it again.
- **Memory:** the kept input (pixels × 8 bytes) is the existing one, held only while the map is shown.
  Kept frames add no allocation beyond their output image (see Questions for the zoomed size).
- **No rendering change:** `currentPipelineVersion` is still 14, nothing under `Goldens` changed,
  `UPDATE_GOLDENS` was not run, and export, previews, thumbnails and photo frames take the old paths.
- **Tolerance derived, not tuned:** `allowedSteps(roundings: 1, upstream:, masking:)` is AC7's
  (`refinedIsFullResolution`) bound for one extra half-float rounding, and the comparison is the same
  (kept half-float input against a direct full-resolution render). `mean < 0.5` is AC7's too.
- **Fails without the fix:** checked myself. In a scratch copy with `SharpeningMapLiveFrame.render`
  returning the session's frame, `dragMatchesFullSize` failed in both cases (Masking 30: worst 255,
  allowed 4, mean 22.85; 45: worst 255, allowed 3, mean 81.72), the engineer's figures exactly.
- **Determinism:** structural argument accepted (each test has its own `RenderEngine(contextCount: 1)`
  and temporary DNG with a fixed seed, and no assertion depends on timing). It also passed 10 of 10
  runs of `SharpeningMapDragTests` plus two in the full and filtered runs. That bounds a flake rate
  only above about 1 in 4, so the structural argument is the evidence.
- **Debug script:** `print sharpenmap` only prints; no new command changes photos, so no undo group.
- **Rules not touched:** no migration, edit-stack format, `AdjustmentParameters`, sidecars, pairs,
  originals, strings (no new UI string), branding or dependency.
- **Not covered by unit tests:** the editor's wiring (flag, `stopMapRefinement` after a kept frame).
  PhotoApp has no test target; the engineer's debug-script run and QA cover it.

## Follow-up

(Second pass: each finding with Fixed, Not fixed (and why) or Withdrawn, and the commit.)
