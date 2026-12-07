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

Second pass, 2026-12-06 (details under Second pass below).

| # | Result | Commit | How it was checked |
|---|---|---|---|
| C1 | **Fixed** | `8c82688` | The kept input moved out of the actor's state into `Mutex<Kept?>`; `renderFromKeptInput` and `mapFrame` are `nonisolated` and copy the snapshot out under the lock. A frame asked for during a fill finds nothing kept (the fill clears it before `willFill` and the decode) and returns the session's estimate without touching the actor. `framesDoNotWaitForAFill` fails without the fix: I reverted only the isolation in a scratch copy (`renderFromKeptInput` actor-isolated again, `await` at its callers). It failed after 30.25 s on `!waited` and on the frame's kind, as `status.md` says. With the fix it passed 20 of 20 runs of the suite, in 0.28–0.29 s each |
| C2 | **Fixed** | `8c82688` | The editor records `askedMapLongEdge` before the await. `KeptFrames.land` treats a kept frame of another size as an estimate: it is shown, a refinement is scheduled, and it neither stops the new zoom's refinement nor counts toward the budget. `zoomChangedWhileRendering` covers both directions |
| C3 | **Fixed** | `8c82688` (guide), `c274f83` (design.md §5) | The guide has no zoom qualifier, and design.md §5 says "at every zoom" |

## Second pass

Owner: code-reviewer. Date: 2026-12-06. Reviewed: the commits after `6be121a`: `c274f83` (design),
`8c82688` (code, tests, guide), `d4cc792` and `e9b2e2b` (status), `fcbf621` (design review). HEAD is
`fcbf621`. Build and tests: `swift build` clean. Full `swift test`: 1949 tests in 251 suites passed in
121 s, with 1 known issue (the existing one in "RAW decode settings", #346).
`LARGE_RENDER_TESTS=1 swift test --filter LargeSharpeningMapTests` passed: kept frame at fit 0.032–0.034 s,
whole 0.041–0.045 s; mean at fit for Masking 30 is 0.927, the same as the refinement (estimate 0.504).
The CI toolchain build (`Xcode_26.3`, `--build-tests`) is up to date and clean. A fresh compile of the
changed PhotoCore files and `AdjustmentEditor.swift` gives no warnings.

### Verdict

Ready for qa-tester. C1, C2 and C3 are fixed, and the designer's F1 and F2 are built as review.md
confirms. The second pass found nothing new. One design-doc wording question for the designer (below)
doesn't block.

### Checked and fine

- **Mutex snapshot, Swift 6.** `Kept` (an `Input` plus a `SystemRAWDecoder.Memo`) is `Sendable` with no
  `@unchecked`. It holds `CIImage`, which is Sendable in the SDK (PhotoCore is in Swift 6 mode, and no
  file in it uses `@preconcurrency import`), a `RenderContext`, a `CGSize` and a `Sendable` enum. The
  `CIImage` is the materialized half-float image (`deferred: false`), so it is immutable pixels. The memo
  copied out has already been asked: every key is made through `decodeSettings`, which calls `reads()`,
  and the copy is published after that, so a nonisolated key check never reads the file. Lock scope: a
  struct copy (`withLock { $0 }`), or a key compare plus a copy in `render`. No render, decode or
  `materialize` runs under the lock. `Mutex` needs macOS 15, which is the minimum, and
  `Synchronization` is already used in PhotoCore.
- **Writers and readers.** Only actor-isolated code writes the snapshot: `render`'s clear and publish,
  and `purge`. `render` is synchronous, so writes never interleave. The only writer outside `render` is
  `purge`, which the editor never calls (it drops the refiner), so only tests use it. A reader that
  copied the input before a clear, purge or publish renders the input it copied, for values that match
  that input's key, so the frame is right for its own values. It holds that input only until it returns.
  `generator` and `colorSpace` are Sendable `let`s, and `RenderEngine.withContext` picks the least busy
  context under its own `Mutex` without blocking, so a kept frame and a fill's `materialize` share the
  engine safely.
- **Fill and publish order.** Clear, then `willFill`, then decode and `materialize`, then publish. A
  frame asked for during a fill gets the estimate. A failed decode leaves nothing kept, as before. A
  cancelled refinement still publishes the input it finished, as before and as documented.
- **Off the main actor.** `SharpeningMapLiveFrame.render` is a nonisolated `async` function, and the
  package enables no upcoming features (tools 6.0, no `NonisolatedNonsendingByDefault`). So it runs on
  the global executor, and the synchronous `renderFromKeptInput` inside it never runs on the main actor.
  The refiner's own doc line ("a slow first refinement never holds up the live frames") holds again.
- **Memory note (status.md).** The structural bound is two inputs at once: the editor has one map frame
  in flight at a time, plus the actor's one input. Two coexist only if a new fill finishes its decode and
  `materialize` before a kept frame that started before it returns. "In practice they don't" is a timing
  argument (0.15 s or more of decode against about 0.04 s per frame at 24 MP), not a guarantee, but the
  worst case is bounded and short (one frame's time). Accepted.
- **Fails without the fix, and passes without depending on time.** `framesDoNotWaitForAFill` depends on
  order, not time. The snapshot is cleared before `willFill`, so once `entered` yields, nothing is kept.
  The frames come back before `letGo`, and `timedOut` can only be set 30 s into the hold. A pass
  therefore needs the estimate render to finish in under 30 s (it takes 0.29 s here). Evidence:
  structural, plus 20 of 20 runs (that bounds a flake rate only above about 1 in 7, so the structural
  argument is what carries it). Without the fix it fails every time, because the frame waits for the
  actor. `hold()` blocks one cooperative thread with a semaphore. That is test-only, bounded, and the
  frames' path doesn't need that thread, so it can't deadlock on a 3-core runner either.
- **C2 in the editor.** `askedMapLongEdge` is taken right before the request, and `mapLongEdge` when the
  frame lands. `session.longEdge` is a `nonisolated let`, and the `session === self.session` guard comes
  first, so only a zoom change can make them differ. Zooming A → B → A within one frame lands as full
  resolution. That is correct: the frame is A's map, and stopping the refinement A's `didSet` scheduled
  is right. A stale frame is shown and refined after, like any estimate.
- **F1 in the editor.** `keptMapFrames` is reset by the zoom `didSet`, `finishSession` and
  `leaveSharpeningMap`, and nothing else. `land` counts only kept frames of the zoom shown, and stays
  tripped once three in a row go over budget. `usesKeptInput` is read when the frame is asked for.
  `keptMapFramesOverBudget` (debug script) is now computed from it. The flag still times only the mask
  render, so M4 stays a manual check, as both reviews say.
- **Tests from the review fixes.** `overBudgetRun` and `zoomChangedWhileRendering` run on a value type
  with fixed `seconds` (deterministic by construction). The test-only `willFill` init is `internal`, and
  production passes nil.
- **Still not touched:** pipeline version (14), goldens, migrations, edit-stack format, strings,
  branding, dependencies. No parser, subprocess, network code or file writing, so no `/security-review`.

### Questions

- **Design question (designer, design.md §5, row "A value is changing, in any other case", and the
  2026-12-06 revision row):** it still says the estimate shows "after a kept-input frame went over the
  live frames' 0.1 s budget". Since F1, the trigger is three kept frames in a row over budget, and only
  for the zoom shown (`SharpeningMapLiveFrame.overBudgetRun`). The code, the guide and status.md agree
  with each other. Only design.md's wording is out of date. This doesn't block.

## Third pass

Owner: code-reviewer. Date: 2026-12-06. Reviewed: `f4dd528` (test) and `cfa53a9` (status) only, after
CI on PR #358 failed `framesDoNotWaitForAFill` (run 47747408323). HEAD is `cfa53a9`. Build and tests:
`swift build --build-tests` clean, and the CI toolchain build (`Xcode_26.3`, `--build-tests`) too. Full
`swift test`: 1949 tests in 251 suites passed in 118 s, 1 known issue (#346's).

### Verdict

Not ready yet, but close. Production code is unchanged, and the rewrite fixes what failed on CI: the
estimate render is no longer inside any limit. One time limit still decides a run, though: the 600 s
backstop covers the test's resume after the fill enters (C4). That is the same kind of bound my second
pass accepted for the 30 s span, which then failed on CI. The fix is a few lines in the test.

### Findings

| # | Severity | Where | Finding | Failure | Rule |
|---|---|---|---|---|---|
| C4 | Should fix | `SharpeningMapDragTests.swift:159` with `:241`, `:246`; comment `:122`; status.md line 332 | The deadline starts when the fill enters, at `now + backstop`, not at `watch()`. Between them the test suspends at `await entered.next()`. Its continuation needs a slot on `BlockingWorkExecutor.shared`, which is three wide on CI and shared by every off-pool suite. So the backstop is a limit on that wait, and "nothing is decided by it" (`:122`) and "neither limit can decide a passing run" (status.md) don't hold for this window. | With the fix in place: the test's resume waits 600 s or more for a slot. `hold()` sets `.letGo`, and the fill decodes and keeps the new input. `watch()` then finds nothing held (its result is discarded), `renderFromKeptInput(dragged)` returns a frame, and `heldThroughout` is false and `new == nil` fails. Measured with a probe in a scratch copy (shared executor set to width 3 as on CI, 28 CPU hogs, strict pool, full suite): the gap was 13.6 s, about 44 times under the limit. The old 30 s span had about 100 times the margin locally (0.29 s) and still failed on CI, where this test took 521 s in all. Fix (test only): hold with no deadline until `watch()` (enter as `.held(until: .distantFuture)`) and after `endWatch()`. `defer { gate.letGo() }` already ends the hold on every exit, and nothing between `entered.next()` and `watch()` can throw. After that, the only limit left is the 30 s watch over synchronous code. Or keep the backstop but start it at `watch()`, and correct the comment and status.md. | `docs/WORKFLOW.md` Determinism claims |

### Checked and fine

- **Production unchanged.** `git diff e3dd043 HEAD` touches only `SharpeningMapDragTests.swift` and
  status.md.
- **The watch** (`:246`–`:249`) covers two synchronous, nonisolated calls. With the fix, each returns at
  the `kept.withLock` guard: `kept` was set to nil before `willFill`, and that is ordered before the
  test's resume by the `AsyncStream` yield. No suspension, executor or render sits inside it, so it is
  decided by order.
- **The frame check** is order too. `SharpeningMapLiveFrame.render` reads the kept input first, through
  a synchronous call, and there is no await between `endWatch()` and that read: the call into the
  nonisolated async function doesn't switch executors, and the package enables no upcoming features. So
  a slow estimate render, or the backstop expiring during it, can't change the result.
- **Executor and hangs.** The held fill blocks a thread of `FillGate.executor`, one GCD thread, used
  only by this test. It doesn't block the cooperative pool or a shared slot (status.md says a probe
  confirmed this; SE-0417: a default actor runs on its caller's preferred executor). It is held until
  `letGo()` right after the frame, or by `defer` on a throw. `wake` signals are counted, so no wakeup is
  lost, and leftover counts at deinit are safe (the value is never below its initial 0). No lock is held
  while it waits. Nothing else needs that executor, and the estimate render takes no lock the held fill
  holds (`willFill` runs before the decode and `materialize`), so there is no deadlock. Nothing leaks
  across the suite: one static, idle executor.
- **Fails without the fix.** Checked myself in a scratch copy of HEAD. Only `renderFromKeptInput` was
  made actor-isolated again, with `await` at its six call sites (the live frame, three in this file,
  two in `SharpeningMapSessionTests`; `cancelled` needs `await #expect`). It failed 3 of 3 runs, about
  30.2 s each, with the engineer's three issues: `heldThroughout`, `new == nil`, and the frame's kind.
  The failure is deterministic (the call waits for the held actor), so no run count is needed.
- **Determinism.** The rule allows a structural argument. It holds for the watch and the frame (above),
  not yet for the resume window (C4). Runs here, all passed: 100 in a row alone (during a concurrent
  build); 100 in a row with the strict pool and 14 CPU hogs beside a full-suite process; 3 with the suites
  that share the off-pool executor (strict pool); 2 full suites (one unloaded, one under the hogs); and
  the probe run above. With the engineer's 540, that is about 745 clean runs, which rules out a rate
  above about 1 in 250 on this Mac. It says nothing about CI's tail, which is what C4 is about.
- **Not touched:** pipeline version, goldens, migrations, strings, dependencies. No `/security-review`.

## Fourth pass

Owner: code-reviewer. Date: 2026-12-06. Reviewed: `c5d34fa` only (test and status.md), the fix for C4.
Build and tests: `swift build --build-tests` clean; full `swift test`: 1949 tests in 251 suites passed in
119.6 s, 1 known issue (#346's).

### Verdict

C4 is fixed. Production code is unchanged, and no time limit can now decide a passing run. The test
still fails without the C1 fix, and it fails rather than hangs. One failing case still hangs the suite,
though: the refiner returning without filling (C5). That predates `c5d34fa`, and a passing run doesn't
reach it. The fix is a few lines in the test. Ready for QA once C5 is fixed, or once the main session
files it as a follow-up.

### Findings

| # | Severity | Where | Finding | Failure | Rule |
|---|---|---|---|---|---|
| C5 | Should fix | `SharpeningMapDragTests.swift:246` (`await entered.next()`), with `SharpeningMapRefiner.swift:99`, `:107` | The test waits for the fill to enter with no way out. `entered` yields only from `hold()`, which runs only when `render` fills, and nothing finishes the stream. If `render(exposed)` returns without filling (or throws before `willFill`), the test waits forever. No limit applies, because `FillGate` sets one only once the fill is held. `defer { gate.letGo() }` doesn't help, since nothing throws. This predates `c5d34fa` (it is there since `f4dd528`). | A regression in which the kept input is reused when Exposure changes. Reproduced in a scratch copy with `SharpeningMapRefiner.swift:99` changed to `kept.withLock { $0?.input }` (key ignored): `swift test --filter framesDoNotWaitForAFill` printed nothing. The test process was still running after 4 min 19 s (the test normally takes about 1 s), with its main thread idle in `swift_task_asyncMainDrainQueue`, and I killed it. On CI that is a job running until its timeout, not a failure that names the test. Fix (test only): the refining task ends the stream once `render` returns or throws (for example `defer { gate.finishEntered() }` in the task, which calls `enteredContinuation.finish()`). The test then requires an element: `try #require(await entered.next() != nil, "the refinement did not fill")`. A fill that entered yielded before the finish, so a passing run is unchanged. | `docs/WORKFLOW.md` Determinism claims (a failing case must fail, not hang); the caller's check for this pass |

### Checked and fine

- **Production unchanged.** `git show --stat c5d34fa` lists only `Tests/PhotoCoreTests/SharpeningMapDragTests.swift`
  and status.md. Between `cfa53a9` (the third pass's HEAD) and `c5d34fa`, the only other change is this
  file's third pass.
- **No limit decides a passing run.** `hold()` enters as `.held(until: .distantFuture)` (`:165`).
  `DispatchTime.distantFuture` is never `<= .now()`, and `wait(timeout: .distantFuture)` waits until a
  signal, so the resume after `entered.next()` (`:246`) has no bound, however long a loaded runner takes
  to give it a slot. `watch()` (`:251`) sets `now + 30` and signals. The loop reads the state again, so a
  `watch()` that lands before the held thread first waits isn't lost. From `watch()` to `endWatch()`
  there are two synchronous nonisolated calls that return at the `kept.withLock` guard. `endWatch()`
  sets `now + 600` from then, and the frame's kept-input read comes before any suspension after it (as
  the third pass found), so the backstop decides nothing. The one limit that could fail a passing run is
  30 s of a running thread descheduled between two lock reads, which isn't executor or pool starvation.
- **`watch()` is now checked.** `#expect(gate.watch(), …)` fails if the fill was let go before the watch.
  With `.distantFuture`, only `letGo()` can do that, and it is called only at `:262` and in the `defer`.
  Dropping `@discardableResult` is right, since the result is now used.
- **No hang once the fill is held.** Nothing between `:246` and `:251` can throw (two value copies). Every
  throw after the fill is held (`renderFromKeptInput`, the live frame, `refining.value`) runs the `defer`
  at `:231`. Code whose calls wait for the actor is let go by the 30 s watch. A frame that waits for the
  actor is let go by the 600 s backstop. The test never waits on `FillGate.executor` itself, so nothing
  deadlocks.
- **Fails without the fix, and ends.** In a scratch copy of `c5d34fa`, I made only `renderFromKeptInput`
  actor-isolated again, with `await` at its six call sites (`cancelled` gets `await #expect`). It failed
  2 of 2 runs (30.259 s and 30.256 s) with the three expected issues: `heldThroughout` (`:255`),
  `new == nil` (`:257`), and the frame's kind (`:264`). The failure is deterministic: the call waits for
  the held actor. So two runs show it, and no run count is needed.
- **Determinism, with the fix.** The claim rests on the structural argument above. The runs back it, all
  passed: 60 repetitions unloaded (`--maximum-repetitions 60 --repeat-until fail`), 100 repetitions
  beside 12 CPU hogs, and the test inside the full suite once. Those 161 clean runs rule out a flake rate
  above about 1 in 54 on this Mac. With the engineer's 312 after C4, about 470 runs rule out a rate above
  about 1 in 160. The rate on CI's tail rests on the structural argument, not on these runs.
- **status.md** now describes the hold correctly ("Before `watch()` the hold has no limit"; the backstop
  runs from `endWatch()`). The test's doc comment says the same.
- **Not touched:** pipeline version, goldens, migrations, strings, dependencies. No `/security-review`.

### Follow-up

| # | Result | Commit |
|---|---|---|
| C4 | Fixed: the hold has no limit until `watch()`, the backstop starts at `endWatch()`, `watch()` is expected true, and the comment and status.md are corrected | `c5d34fa` |
| C5 | Fixed: the refining task finishes `entered` in a `defer`, and the test requires an element, so a refinement that never fills fails at once (see Fifth pass) | `792b966` |

## Fifth pass

Owner: code-reviewer. Date: 2026-12-06. Reviewed: `792b966` only, the fix for C5.
Build and tests: `swift build --build-tests` clean. Full `swift test`: 1949 tests in 251 suites passed in
122.1 s, with 1 known issue (#346's).

### Verdict

C5 is fixed, and the change is test-only. A refinement that never fills now fails the test within a
fraction of a second, where it used to hang. The test still fails without the C1 fix and passes
repeatedly with it. I found no new problems. Ready for QA.

### Findings

None.

### Checked and fine

- **Test-only.** `git show --stat 792b966` lists only `Tests/PhotoCoreTests/SharpeningMapDragTests.swift`
  and status.md. `SharpeningMapRefiner.swift` is unchanged since `c5d34fa`.
- **C5's hang now fails promptly.** I synced the scratch copy to `792b966` and changed only
  `SharpeningMapRefiner.swift:99` to `kept.withLock { $0?.input }` (the fourth pass's mutation: the key is
  ignored, so nothing fills). The test failed after 0.180 s (exit 1 after 1 s) on the `#require` at `:254`,
  with the message "the refinement ended without filling a new input". A second mutation threw before the
  fill: `throw PreviewGenerator.Failure.renderFailed` before `kept.withLock { $0 = nil }` whenever an input
  was kept. It failed after 0.168 s on the same `#require`. Both runs had a 300 s alarm, and neither came
  near it.
- **Why the fix is sound.** The `defer` runs when the task's closure ends, whether it returns or throws.
  `AsyncStream.makeStream()` buffers without a limit, so a `yield()` from `hold()` is delivered before the
  later `finish()`, and a passing run gets its element. `next()` can return nil only once the refining
  task has ended. That task can't end while `hold()` blocks inside it, so nil means no fill was held. The
  stream is finished only by that `defer`.
- **No other wait can last forever.** Each wait after the `#require`, in order:
  - The two `renderFromKeptInput` calls are synchronous and nonisolated. If a regression made them wait
    for the actor, the watch would let the fill go after 30 s.
  - If the live frame waited for the actor, the backstop would let it go after 600 s. That is bounded,
    and the fourth pass accepted it.
  - `refining.value` and the `after` frame both come after `letGo()`.
  - Every throw after the fill is held runs `defer { gate.letGo() }`.
  - A failed `#require` throws only after the refining task has ended, so nothing is left held.
  - The first `render(kept)` runs before `arm()`, and there `hold()` returns at once.

  The test never blocks on `FillGate.executor`. The only waits left that aren't the gate's are a decode
  or a render that never returns, and those are not specific to this test.
- **Fails without the fix.** In the same scratch copy, with the refiner restored, I made only
  `renderFromKeptInput` actor-isolated again, with `await` at its six callers (`cancelled` gets
  `await #expect`). The test failed 2 of 2 runs (30.255 s and 30.252 s), each with the three expected issues:
  `heldThroughout` (`:263`), `new == nil` (`:265`) and the frame's kind (`:272`). The failure is
  deterministic: the call waits for the held actor. So two runs show it.
- **Determinism, with the fix.** The test ran 50 of 50 repetitions clean, alone and unloaded
  (`--repeat-until fail --maximum-repetitions 50`, 8.1 s in all), and once more in the full suite. The
  claim rests on the fourth pass's structural argument, which `792b966` leaves intact: the change adds only
  a `finish()` after the task ends and a nil check. These 51 runs add to the fourth pass's 161 and the
  engineer's runs recorded in status.md.
- **status.md** describes the fix and its checks accurately.
- **Not touched:** pipeline version, goldens, migrations, strings, dependencies. No `/security-review`.
