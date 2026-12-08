Issue: #72 · Complexity: Hard

# Sharpening Masking at reduced scale: implementation status

Owner: swift-macos-engineer. Bug fix (no PRD or `design.md`,
`docs/WORKFLOW.md` "Bug fixes"). Branch `bug/sharpen-masking-scale`, cut from
`develop` at `0a3d493`.

**Status: Done.** Built to the owner's ruling on DQ1 (option 2a, below);
first-pass review findings C1, C2, C3 (code review) and F1, F2 (designer
review) fixed (see Review findings). No rendering changes: no pipeline bump,
no golden update. CI on PR #358 failed `framesDoNotWaitForAFill` on a
timing-dependent assertion; the test was rewritten to decide by order only
(see CI failure, PR #358); production code unchanged. Next: code-reviewer
second pass on that test change (on opus: Hard), then qa-tester (the test's
evidence changed, the behavior did not).

## Ruling

Owner, 2026-12-06, DQ1: **option 2a.** While the sharpening map is shown and
only Sharpening changes, map frames are drawn from the full-resolution image
the refiner already keeps; the current estimate shows until the first
full-resolution frame is ready. Not here: 2b (refining the photo below
100%), split out to #357, and option 1. RI-1 settled: #72 closes with 2a.

States: Not started · In progress · Done · Blocked · Deferred.

## Bug

### Steps to reproduce

Headless, at `0a3d493`:
`LARGE_RENDER_TESTS=1 swift test --filter "LargeSharpeningMapTests/refinementCostAndScale"`.
It writes a synthetic 6000 × 4000 Bayer DNG with noise 0.01 (no
adjustments; Amount 60, Radius 1) and prints the mean of the sharpening map
in the centre (a flat, noisy area) for the live frame at fit (2560 px) and
for the map refined from the full-resolution master.

In the app (owner's report, 2026-12-06): open a noisy photo in the loupe at
fit, show the sharpening map, drag Masking to about 30 and release.

### Expected

While Masking (or another Sharpening control) changes with the sharpening
map shown, at any zoom, the map agrees with the full-size result (what the
refinement on release shows, and what an export sharpens) closely enough
that release doesn't visibly jump. As ruled (2a): the estimate may show until
the first full-resolution frame is ready and while other controls change.
The photo below 100% understating an export's sharpened noise is #357.

### Actual

Run on this branch's base (M4 Pro, debug build), Masking 30: live map at
fit **0.504**, refined at fit **0.927**, refined whole 0.930. Masking 60:
0.007 / 0.080 / 0.079. The map turns visibly whiter on release (the
refinement after the 150 ms pause), and the photo at fit sharpens about half
the noise that a full-size export sharpens there.

### Root cause

The Masking weight (`AdjustmentRenderer.edgeMask`, through
`SharpeningNeighborhood` and `maskingMask`) is a ramp over the range
(maximum − minimum) of the perceptually encoded image in a neighborhood of
`max(1, sharpeningRadius(radius, scale))` *rendered* pixels, with a
threshold (`maskingThreshold`) that is the same at every scale. At a render
scale below 1 the image entering the step has already been resampled (the
RAW decoder's scaled demosaic, ImageIO's downsampling on decode, or
Lanczos), which averages noise away, so the ranges it measures in flat,
noisy areas are smaller and fall under the threshold. Two parts:

1. **The noise is gone, and how much went depends on the photo.** The power
   of full-resolution noise above the reduced image's Nyquist frequency is
   absent from the reduced image, and the share it had depends on the
   noise's spatial spectrum. Measured (Lanczos, the noise's standard
   deviation at scale s over its standard deviation at full size, perceptual):

   | Scale | 0.25 | 0.43 | 0.5 | 0.6 | 0.8 |
   |---|---|---|---|---|---|
   | White noise | 0.22 | 0.37 | 0.44 | 0.54 | 0.71 |
   | Correlated noise (3 × 3 binomial, demosaic-like) | 0.55 | 0.79 | 0.87 | 0.93 | 0.99 |

   The RAW decoder's scaled demosaic on the synthetic DNG removes more than
   Lanczos from its full decode does (see Option 1 below). So no correction
   computed from the reduced image alone can predict the full-size weight
   for all photos: a correction right for white noise over-corrects
   demosaiced noise by about 2× in range at fit.
2. **The neighborhood has a floor of one rendered pixel**, so at fit Radius
   stops widening the neighborhood: at scale 0.43, Radius 2 measures over
   the same one-pixel neighborhood as Radius 1, while full size measures
   over two pixels (correlated noise 0.02, Masking 30: full size 0.75, fit
   0.07).

Where it reaches (every caller of `AdjustmentRenderer.sharpen`, which takes
its mask from `maskingMask`, and of `sharpeningMask`):

| Path | Scale | Affected |
|---|---|---|
| Loupe live photo frames at fit (`LiveRenderSession`) | decode scale, about 0.53 for 24 MP at 2560 px; drafts ½, ¼ | yes |
| Sharpening map live frames (`LiveRenderSession`, content `.sharpeningMap`) | same | yes (the owner's report) |
| Map refinement (`SharpeningMapRefiner`) | 1, then reduced to fit | no: the reference |
| Loupe at 100% and above (`LiveRegionRenderer`) | 1 | no |
| Cached previews (2560 px) | decode scale | yes, when the scale is at least 0.2 |
| Thumbnails (512 px) | usually below 0.2, where `sharpen` skips | only for small masters |
| Export, adjustment sharpening | 1 | no: the reference |
| Export output sharpening (`ExportRenderer`, `scale: 1` on the resized image) | 1 on the output | no (it sharpens the output's own pixels) |
| Local sharpening (`downstream`'s mask loop) | render scale | yes, same `sharpen` |

### Fix (option 2a)

The loupe's map frames, which came from the session's reduced decode, now
come from `SharpeningMapLiveFrame.render` (PhotoCore,
`Edits/SharpeningMapLiveFrame.swift`): when the refiner keeps a
full-resolution input for the frame's values (its key is the decode
settings and the render hash without Sharpening and Grain, so exactly "only
Sharpening or Grain changed"), the frame is
`SharpeningMapRefiner.renderFromKeptInput`, the same mask graph the
refinement runs over the same kept pixels, at the refinement's size (the
session's frame size at fit, whole when zoomed). Otherwise it is the
session's estimate, as before.

- **Never decodes, never waits for a refinement.** `renderFromKeptInput`
  returns nil instead of rendering an input; only the refinement after a
  pause fills it, as before. It is `nonisolated` and reads the kept input
  from a `Mutex` snapshot, so a live frame never waits for the refiner actor
  (code review C1): while a refinement fills a new input there is none kept
  and the frame is the estimate, at once. It renders off the main actor
  (`SharpeningMapLiveFrame.render` is a nonisolated async function).
- **Falls back** to the estimate when: no input yet (the map was just shown,
  before its first refinement, or a refinement is filling one), another
  control changed (Exposure and so on), the input was purged (map hidden),
  or **three kept frames in a row** went over the live frames' budget
  (`SharpeningMapLiveFrame.budget`, `LiveRenderSession.draftDropThreshold`,
  0.1 s; `overBudgetRun`, designer review F1). Once tripped it lasts until
  the zoom or the photo changes or the map is shown anew; a refinement does
  not clear it (F1: that would flip a slow Mac to the estimate at the start
  of every drag).
- **Cancellable**: the request's `RenderCancellation` is checked before the
  mask renders.
- A frame from the kept input is marked `Frame.isFullResolutionMap`. It is
  already what the refinement would show for its values and zoom, so the
  editor skips the refinement after it (and stops one under way); after an
  estimate frame the refinement is scheduled as before. A kept frame asked
  for at another zoom than the loupe shows when it lands (the zoom changed
  while it rendered) is taken as an estimate: it is shown, refined after,
  does not stop the new zoom's refinement and does not count toward its
  budget (code review C2). The rule is `SharpeningMapLiveFrame.KeptFrames`
  (PhotoCore, tested); the editor only records the size it asked for.
- Every map frame request uses it: drags, key steps, typed values, hover
  previews of a preset that changes only Sharpening.
- Unchanged: export, previews, thumbnails, the refinement, the photo's own
  frames at every zoom (#357 covers the photo below 100%).

### Test that fails without the fix

`SharpeningMapDragTests.dragMatchesFullSize` (Masking 30 and 45): a
synthetic 1600 × 1200 Bayer DNG (`PhotoFixtures`, stripes 200 px wide with
photosite noise 0.01), session at 600 px (decode scale 0.47); the map is
shown, refined at Masking 10, then a drag frame at the new Masking is
compared with the map computed directly on the full-resolution decode and
reduced to 600 px. Tolerance: `allowedSteps(roundings: 1, upstream: 1,
masking:)`, the bound `refinedIsFullResolution` (AC7 of sharpen-mask-preview)
derived for one extra half-float rounding of the sharpening input, scaled by
the mask's ramp: 4 steps at Masking 30, 3 at 45; and mean under 0.5 steps.

Run at `b285605` with only the test and a stub of
`SharpeningMapLiveFrame.render` that returned the session's frame (today's
editor path): failed, both cases.

```
masking 30: worst 255, allowed 4, mean 22.85
masking 45: worst 255, allowed 3, mean 81.72
```

With the fix: both pass (the frame is the same graph over the same kept
pixels as the refinement, so within the derived bound).

## DQ1 measurements

Scratch experiments, not committed (`docs/WORKFLOW.md`): a 1200 × 1200
perceptual scene with a flat noisy third, soft stripes (contrast 0.08,
8 px transitions) and hard steps (0.3 / 0.7), white or 3 × 3-binomial
noise of σ 0.005, 0.01 and 0.02; for Radius 0.7, 1 and 2 and Masking 15,
30 and 50, the mask at full size reduced to scale s (Lanczos) against the
mask computed at s on the Lanczos-reduced scene. Then the same on the
6000 × 4000 synthetic DNG through `PreviewGenerator.decode` (the real
scaled decode, scale 0.533) at 2560 px.

**Today, flat area, full size → fit (0.43), selected rows:**

| Noise | Radius, Masking | Full size | Fit |
|---|---|---|---|
| white 0.01 | 1, 15 | 0.95 | 0.00 |
| white 0.02 | 1, 30 | 0.51 | 0.00 |
| correlated 0.01 | 1, 15 | 0.57 | 0.44 |
| correlated 0.02 | 2, 30 | 0.75 | 0.07 |

**Option 1 prototype, the mask measured at a fixed half resolution**
(reduce to 0.5 of full size, compute the mask there, enlarge back; at scales
below 0.5 computed at the render scale):

- Lanczos-reduced scenes, scales 0.5, 0.6, 0.8: fit matches full size
  within 0.04 in every flat-area mean, and the mean absolute difference over
  soft and hard edges is at most 0.05, for both noise kinds, every Radius and
  Masking. At 0.43 (below the measuring scale) the flat area still differs
  by up to 0.43 (white 0.02, Radius 2, Masking 15: 0.83 / 0.40).
- Full size changes a lot: white 0.01, Masking 15, flat area 0.95 → 0.00;
  correlated 0.02, Radius 2, Masking 30: 0.75 → 0.22. Masking would hold back
  much more noise at the same value in every export.
- On the synthetic DNG (real scaled decode at 0.533), Masking 30: full size
  0.515, fit 0.326 (today 0.930 / 0.499); Masking 45: 0.057 / 0.027 (today
  0.418 / 0.046). The scaled demosaic averages more than Lanczos from the
  full decode, so a half-resolution measure is still not invariant on raws;
  a lower measuring scale (0.33 measured on scenes: invariant from 0.33 up)
  would be needed, with a coarser mask at full size.

**Option 2 costs** (24 MP synthetic DNG, M4 Pro, debug build with PhotoCore
at -O, timed through reading the pixels back):

| Frame | Time |
|---|---|
| Live map frame at fit, today | 0.022 s |
| Map from the refiner's kept full-resolution input, at fit | 0.038–0.045 s |
| Same, whole (zoomed) | 0.044–0.055 s |
| First refinement (decode and input) | 0.19 s |
| Photo rendered from the full-resolution master, reduced to fit | 0.25 s first, then 0.097 s |

The kept input is pixels × 8 bytes (192 MB at 24 MP), already held while the
map is shown. The DNG is uncompressed; a compressed camera raw decodes more
slowly (not measured).

## Review findings (first pass, 2026-12-06)

All five fixed in `8c82688` (code, tests and guide).

| # | From | Finding | Fix | Test |
|---|---|---|---|---|
| C1 | code-review.md (Blocker) | Live map frames awaited the refiner actor, which a refinement holds for its whole full-resolution decode: a drag after another control froze for the fill (0.1–0.16 s on a 24 MP DNG, unbounded for slower decodes) | The kept input moved from the actor's state into `Mutex<Kept?>` (the input plus the decoder memo its key was made with, already asked, so a copy never reads the file). The actor's refinements are its only writers (and `purge`); `renderFromKeptInput` and `mapFrame` are `nonisolated` and only copy the snapshot out under the lock. A fill clears the snapshot before decoding (as before: never two inputs held by the refiner) and publishes the new one when materialized. Chosen over an editor-side key because the snapshot stays the one source of truth: an input a cancelled refinement finished is still found, and the editor never has to recompute decode settings | `SharpeningMapDragTests.framesDoNotWaitForAFill` |
| C2 | code-review.md | A kept frame landing after a zoom change was taken as the new zoom's map: it stopped the new zoom's refinement (leaving a fit-size map at 100%, or a whole map at fit) and could set the over-budget flag the zoom change had just cleared | The editor records the size each map frame was asked for; `KeptFrames.land(_:askedLongEdge:currentLongEdge:)` takes a kept frame of another size as an estimate (shown, refined after, not counted). The zoom's `didSet` still resets the record and reschedules the refinement | `zoomChangedWhileRendering` (fit → zoomed and zoomed → fit) |
| C3 | code-review.md (nit) | The guide said the estimate understates "below 100%"; the map's estimate is the reduced decode at every zoom | Qualifier dropped (with F2). design.md §5's own qualifier is the designer's (being fixed separately; not edited here) | Read; Help Books built |
| F1 | review.md | One over-budget kept frame sent the map back to the estimate for the rest of the zoom | Trips after `overBudgetRun` (3) kept frames in a row over budget; an in-budget kept frame starts the run again; estimates neither break nor extend it; once tripped it stays until the zoom or photo changes or the map is shown anew (a late in-budget frame does not undo it). Not cleared by refinements, as the review asked. The flag still times the mask render only (the reviewer's note): the layer commit is not in it, so M4 stays a person's check | `overBudgetRun` |
| F2 | review.md | Guide: drop "(or Grain's)"; add that the estimate may show during Sharpening changes on a very large photo or a busy Mac | Both done, in the guide's terms ("Sharpening's controls", "estimate" defined in the sentence before) | Read; Help Books built |

Memory note on C1: a kept frame in flight copies the snapshot, so it holds
the previous input until it returns (about 0.04 s at 24 MP). A refinement
that starts filling meanwhile frees the refiner's own reference first, so
two inputs coexist only if the new decode materializes within that frame's
time; the decode alone takes longer (0.15 s here), so in practice they don't.

### C1: the test fails without the fix

`framesDoNotWaitForAFill` holds a refinement inside its fill with a test hook
(`SharpeningMapRefiner`'s internal `willFill`, called on the actor after the
old input is let go and before the decode), asks for a drag frame and a kept
frame for the old values, and only then lets the fill go. The assertion is
one of order: frames that wait for the fill could come back only after the
gate's 30 s limit let it go, which the test detects (`timedOut`). The limit
only keeps the unfixed code from hanging; with the fix the frames never touch
the actor, so passing depends on no timing (the estimate render would have to
take 30 s to fail it).

Run with the hook and the test, but `renderFromKeptInput` still
actor-isolated (the code at `6be121a`, with `await` on the call): failed
twice, both after 30.24 s:

```
Expectation failed: !waited
Expectation failed: !frame.isFullResolutionMap && frame.content == .sharpeningMap
Test "A live map frame asked for during a refinement's fill does not wait for it (code review C1)" failed after 30.239 seconds with 2 issues.
```

(The second: the frame waited for the fill, which by then held an input
for its values.) With the fix: passes in about 0.3 s. Determinism: the
structural argument above; also 20 of 20 runs of the whole suite passed.
**Superseded:** that argument did not hold on CI; the test was rewritten
(see CI failure, PR #358, below).

C2 and F1 are decided by `KeptFrames`, a value type with no shared state,
timing or ordering dependence (the frames' `seconds` are fixed in the
tests), so those tests are deterministic by construction. Without the fix
there was no such rule (one slow frame set the flag; a frame of any size
stopped the refinement), so the tests did not exist to fail; the editor's
use of the rule is checked by reading and by the debug-script run below.

## CI failure, PR #358 (2026-12-07)

Run 47747408323 (macOS 26 runner, Xcode 26.3): one failure,
`SharpeningMapDragTests.framesDoNotWaitForAFill`, after 521 s, on
`#expect(!waited)` only. The frame was the estimate and `old == nil`, so the
fix held: had the frame waited for the fill, it would have been drawn from
the new input (as in the unfixed run above).

**Cause: the test, not the code.** `waited` was the gate's `timedOut`: true
when 30 s passed between the fill entering the gate and the test letting it
go. That span included the test resuming after the fill entered and the
whole estimate render (`LiveRenderSession.render`, a reduced decode and the
map). On the runner (three cores, the whole suite in parallel, ordinary tests
taking 50–140 s) that render alone can pass 30 s. The status note above
("the estimate render would have to take 30 s to fail it") named exactly
this, and called it implausible; on that runner it is not. The hold made it
worse: here the held fill ran on a `tests.blocking-work` thread (the test's
task executor preference reaches the refiner, a default actor, even through
the plain `Task {}`), so for the whole frame it occupied one of
`BlockingWorkExecutor.shared`'s slots (as wide as the active cores, three on
CI), which the estimate render and the other off-pool suites (Goldens, Lens,
Sharpening map, full-size decode) share. It was not a cooperative-pool
thread, as first supposed.

**Fix (test only; production code unchanged).** `FillGate` was rewritten so
that no wall-clock limit decides a passing run:

- Watch: the test brackets the two kept-input reads,
  `renderFromKeptInput(kept)` and `renderFromKeptInput(dragged)`, with
  `gate.watch()` and `gate.endWatch()`; `endWatch()` is true when the fill
  was still held, so neither read waited for it. Both reads must be nil.
  The watch starts in the test, after it has resumed, not when the fill
  enters, and nothing between `watch()` and `endWatch()` can suspend: the
  calls are synchronous and nonisolated (the compiler checks this; with the
  method actor-isolated they need `await`). With the fix they cost a lock
  and a nil check on the test's own thread, so the 30 s watch limit can
  expire only if the system stops that thread for 30 s between two
  statements; no executor, pool or render is involved. Code that waits for
  the actor cannot return until the limit lets the fill go, which
  `endWatch()` reports.
- The drag frame (`SharpeningMapLiveFrame.render`, as the editor calls it)
  comes after the watch, while the fill stays held, and must be the
  estimate. That is decided by order too: the frame reads what is kept as
  its first step, before the test lets the fill go; a frame that waited for
  the fill could only be drawn from the new input. A slow estimate render
  changes nothing. After `endWatch()` the hold has a 600 s backstop, only
  so that a frame that waited for the actor fails instead of hanging; even
  if it expired during a slow estimate render, the frame's read would
  already have happened, so it decides nothing. Before `watch()` the hold
  has no limit (code review C4, below).
- The held fill now runs on a one-thread executor of its own
  (`FillGate.executor`, a `BlockingWorkExecutor(width: 1)`, via
  `Task(executorPreference:)`), so it takes no thread from the cooperative
  pool or from the shared off-pool executor. Checked with a probe in the
  hook (queue label, removed after).
- `defer { gate.letGo() }`, so a thrown `#require` never leaves the fill
  held.

**Fails without the fix.** Scratch copy of this branch with only
`renderFromKeptInput` made actor-isolated again (`nonisolated` removed;
`await` added at its call sites in `SharpeningMapLiveFrame` and the tests),
the new test unchanged otherwise: failed 2 of 2 runs, after 30.29 s and
30.25 s, with 3 issues each:

```
Expectation failed: heldThroughout
Expectation failed: new == nil
Expectation failed: !frame.isFullResolutionMap && frame.content == .sharpeningMap
```

**C4 (code review, third pass): the backstop started when the fill
entered.** So it also bounded the test's resume after `await
entered.next()`, which waits for a slot of `BlockingWorkExecutor.shared`
(three wide on CI): a 600 s wait there would have let the fill go and failed
`heldThroughout` and `new == nil` with the fix in place (the reviewer
measured 13.6 s under load here). Fixed: the hold now enters with no
deadline (`.held(until: .distantFuture)`); `watch()` sets the 30 s watch;
`endWatch()` sets the 600 s backstop from then. The test's `defer {
gate.letGo() }` ends the hold on every exit, and nothing between
`entered.next()` and `watch()` can throw. `watch()`'s result is now
expected true. The one limit that could fail a run with the fix is the
30 s watch over synchronous code.

**With the fix, determinism.** The structural argument above (no limit
before the watch; the watch covers only synchronous code; the frame's check
is program order; the backstop starts after it and cannot decide a passing
run). Runs before C4:

| Condition (M4 Pro, 14 cores) | Runs | Result |
|---|---|---|
| Alone, unloaded (`--maximum-repetitions 200 --repeat-until fail`) | 200 | 200 passed |
| Alone, with 14 CPU hogs (`yes`, one per core), `LIBDISPATCH_COOPERATIVE_POOL_STRICT=1`, beside a second process running the full suite | 300 | 300 passed |
| In one process with the five off-pool suites that share `BlockingWorkExecutor.shared` (Goldens, Lens, Sharpening map, full-size decode, this suite), same hogs, strict pool | 30 | 30 passed |
| Inside the full suite in parallel, same hogs, strict pool (`--maximum-repetitions 10`) | 10 | 10 passed; the last took 767 s, past the old 30 s span many times over |
| **Total** | **540** | **540 passed** |

540 clean runs rule out a flake rate above about 1 in 180 at roughly 95%
(3 / 540); the structural argument is the claim, the runs back it. The
loaded full-suite run (2205 s against 121 s unloaded) failed two tests
outside this branch, both on wall-clock bounds, and nothing else:
`MachineLearningNoiseReductionTests` AC6 (`availability(for: learned)`) and
`PublishJobTests` AC23 (`endedAt < stoppedAt + bound`). Neither failed
unloaded or on CI; proposed as a follow-up in the report, not fixed here.

After C4 (same conditions, the final test): failed without the fix 2 of 2
(30.28 s and 30.27 s, the same three issues); with it, 312 of 312 passed:
200 alone unloaded, 100 alone beside a full-suite process with 14 hogs and
the strict pool, 10 with the five off-pool suites in one process, and 2
inside the full suite under that load (which again failed only the
unrelated `MachineLearningNoiseReductionTests` AC6). Unloaded full
`swift test`: 1949 tests in 251 suites passed (119.1 s), 1 known issue.
Xcode 26.3 `swift build --build-tests --scratch-path .build-xcode26.3`:
Build complete (10.7 s), no warnings or errors.

**C5 (code review, fourth pass): the wait for the fill to enter had no way
out.** `entered` yielded only from `hold()`, and nothing finished it, so a
refinement that returned or threw without filling (a regression that reused
the kept input when Exposure changed, say) left the test waiting forever.
Fixed: the refining task ends the stream when `render` returns or throws
(`defer { gate.finishEntering() }`), and the test requires an element
(`try #require(await entered.next() != nil, …)`). A fill that entered
yielded before the finish, so a passing run is unchanged. The other waits
are bounded: the hold is let go by `defer` on every exit, a frame that
waits for the actor meets the backstop, and `refining.value` comes after
`letGo()`. Checked:

- The reviewer's mutation (`SharpeningMapRefiner.render` reusing the kept
  input whatever its key): failed 2 of 2 after 0.16 s on the `#require`,
  where it had hung for over 4 minutes.
- Unfixed code (`renderFromKeptInput` actor-isolated): still fails 2 of 2,
  30.25 s, the same three issues.
- With the fix: 100 of 100 alone; with 14 hogs and the strict pool, 50 of
  50 alone and 5 of 5 with the five off-pool suites in one process.
  Unloaded full `swift test`: 1949 tests in 251 suites passed (124.1 s),
  1 known issue. Xcode 26.3 CI build: Build complete (10.7 s), no warnings.

## Design questions

None open. DQ1 was ruled (above); its record follows.

### DQ1 (ruled: 2a): How should the loupe at reduced scale match the full-size Masking weight?

What I hit: the weight cannot be made scale-invariant while the full-size
measure stays as it is, because what it measures (noise above the reduced
image's Nyquist frequency) is not in the reduced image, in amounts that vary
by photo (Root cause, part 1). So the fix either changes the measure, which
changes exports, or gives the loupe full-resolution data, which costs time.

1. **Measure Masking at a fixed resolution, everywhere** (look change).
   Masking reads the image reduced to a fixed fraction of full size (or a
   pre-smoothed image of fixed full-size footprint) at every render scale at
   or above it, so fit and export agree by construction there.
   - Cost: cheap (the mask is computed on fewer pixels at full size). A
     rendering change of every existing stack with Masking above 0, export
     included: Masking holds back far more noise at the same value (above),
     so the slider's useful range moves; `maskingThreshold` would likely need
     retuning, which cannot keep any one photo's result. Pipeline bump,
     goldens. Not invariant below the measuring scale (drafts, 45 MP masters
     at fit), and on raws it needs a measuring scale near 0.33, which makes
     the full-size mask coarser (computed on a grid a third as fine; at
     0.33, white noise 0.02, Masking 15, the flat area goes 1.00 → 0.15 at
     full size).
2. **Give the loupe full-resolution data** (cost; no rendering change).
   - 2a. While the map is shown and only Sharpening changes (a Masking or
     Radius drag), render map frames from the refiner's kept
     full-resolution input instead of the reduced decode. The map then
     shows the full-size result during the drag at any zoom, so release
     doesn't jump. About 0.04–0.055 s per frame at 24 MP (under the 0.1 s
     draft threshold) against 0.022 s; the live estimate shows until the
     input exists (0.19 s first). No pipeline bump, no golden change, export
     untouched.
   - 2b. Also refine the photo at fit when input pauses: replace the reduced
     frame with one rendered from the full-resolution master and reduced to
     fit (0.1 s, 0.25 s first), as the map does today. The settled fit view
     then matches the export; while dragging with the map off it stays the
     estimate. Cached previews and thumbnails keep the reduced estimate
     (rendering them from full-size decodes would cost a full decode per
     preview), so the grid and a fresh loupe still understate until the
     refine.
3. **Correct the reduced measure statistically** (cheap, export unchanged).
   Boost the noise part of the range by an assumed attenuation. Measured
   above, the attenuation at 0.43 is 0.37 for white noise and 0.79 for
   demosaic-like noise, so any one correction is wrong by about 2× in range
   for one kind of photo: it would trade understating for overstating. Not
   recommended.

**Recommendation: 2a**, which fixes what the owner saw with no change to any
rendering, and **2b** if the designer wants the settled fit photo to match
the export too (a new loupe state: a photo refine after the pause, its
timing and spinner, and the histogram rule for refined frames, which
`design.md` of sharpen-mask-preview does not cover). Option 1 only if the
owner accepts that every existing export with Masking changes.

## Design record

`docs/features/sharpen-mask-preview/design.md` §5, row "A value is
changing", says the map then shows "the live estimate, at the same cadence
and draft scale as the photo's live frames today". The owner's ruling
replaces the estimate with the full-resolution map while only Sharpening
changes and the input is kept. What the row protects is kept: frames follow
the hand at the live frames' cadence (each within their 0.1 s budget, else
the estimate), no indicator during the change, and the estimate is still
what shows before the first refinement and for other controls. The row's
wording is the designer's to update; I did not change `design.md`.

## Requirements issues

- **RI-1 (settled 2026-12-06: #72 closes with 2a; the photo is #357).** The issue's Notes say
  "Any fix is a rendering change that needs a pipeline bump". Under Option 2
  nothing renders differently and no bump is needed; cached previews and
  thumbnails keep understating Masking at reduced scale (the PRD Q5 finding
  of sharpen-mask-preview stays true for them). If 2a alone is ruled, the
  photo at fit keeps understating the sharpened noise of an export, which is
  the issue's Problem sentence; the issue would then be closed by 2a for the
  map and a follow-up kept for the photo, or held open for 2b.

## Tests

| Check | Test | Result |
|---|---|---|
| Bug: drag frame at fit equals the full-size map reduced | `SharpeningMapDragTests.dragMatchesFullSize` (30, 45) | Pass; failed without the fix (above) |
| Falls back without input, after another control, when turned off, after purge; never decodes or replaces the input | `fallsBackToTheEstimate` | Pass |
| Zoomed: whole frame, identical to the refinement's | `zoomedIsWhole` (worst 0) | Pass |
| Cancellation | `cancelled` | Pass |
| Budget rule | `budget` | Pass |
| C1: a frame asked for during a fill does not wait for it | `framesDoNotWaitForAFill` (rewritten after CI, decided by order only) | Pass, 540 of 540 runs incl. under load; failed without the fix (CI failure, PR #358) |
| F1: three in a row trip the fallback, until a reset | `overBudgetRun` | Pass |
| C2: a kept frame of the zoom before is an estimate, not counted | `zoomChangedWhileRendering` (2 cases) | Pass |
| 24 MP cost | `LargeSharpeningMapTests` (measured) | Kept-input drag frame at fit 0.034–0.036 s, whole 0.042–0.048 s (budget 0.1 s); mean at fit, Masking 30, 0.927 = refined 0.927 (live estimate 0.504). After the review fixes: at fit 0.033–0.034 s, whole 0.040–0.045 s; means unchanged |

Determinism: the drag tests compare one render of a fixed graph over fixed
pixels with another (structural: no shared state between suites, no timing
in any assertion; the budget test uses fixed `seconds`).

### Debug-script check (bundle)

Copy of `build/Gus.app` with bundle identifier `me.sesser.gus.debugtest`,
scratch library from `photobench import` of a noisy 6000 × 4000 synthetic
DNG (noise 0.01, stripes), every launch with `--library-root`. Script:
map on, then `adjust scrub masking 10 30 8 40 hold`, `adjust masking 30`,
`adjust scrub exposure 0 0.3 4 40 hold`, `adjust exposure 0.3`, a Masking
scrub, `zoom`, another Masking scrub, `print sharpenmap` after each:

- After the first refinement: frame "full resolution", 0 kept frames.
- Masking scrub at fit: 6 kept frames, frame "full resolution"; after the
  commit 8, still "full resolution", `refining false`.
- Exposure scrub: frame "estimate"; after the pause, "full resolution"
  (refined).
- Zoomed, Masking scrub: kept frames 13 → 17, "full resolution".
- `overBudget false` throughout (release build, M4 Pro).

After the review fixes (bundle from this change, copy with bundle identifier
`me.sesser.gus.debugtest`, scratch library from `photobench generate --dng 1
--dng-size 6000x4000` and `photobench import`, `--library-root` on the
launch): map on (Amount 60) → "full resolution", 0 kept frames; Masking
scrub 10 → 30 → 7 kept frames, "full resolution", `refining false`; Exposure
scrub → "estimate"; after the pause → "full resolution"; zoom → 10 kept
frames, "full resolution"; zoomed Masking scrub → 16–18, "full resolution";
zoom out and a Masking scrub → 25, "full resolution"; `overBudget false`
throughout. The C2 race itself (a zoom inside one frame's 0.04 s) cannot be
timed from a script; its rule is the unit test.

## Pipeline version and goldens

Unchanged: `PreviewCacheKey.currentPipelineVersion` is still 14, nothing
under `Tests/PhotoCoreTests/Goldens` changed (`git diff 0a3d493`), and
`UPDATE_GOLDENS` was never run. No rendering of any stack changed.

## Builds

- Baseline at `0a3d493`: `swift build` clean; full `swift test` 1941 tests in
  250 suites passed, 1 known issue (the existing one in "RAW decode settings").
- First pass (`38c36a6`): `swift build` clean; full `swift test` 1946 tests
  in 251 suites passed, 1 known issue (the same).
- Latest (review fixes): `swift build` clean, no warnings in the files this
  branch touches. Full `swift test`: **1949 tests in 251 suites passed**, 1
  known issue (the same, "RAW decode settings", #346's `failsUntilFixed`).
- `LARGE_RENDER_TESTS=1 swift test --filter LargeSharpeningMapTests`: passed
  (figures above).
- CI toolchain:
  `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3`:
  Build complete (44 s). Its two warnings, `SmartAlbumTests.swift:165`
  (unused result) and `VirtualCopiesTests.swift:170` (redundant `#require`),
  are in files this branch does not touch.
- `Scripts/build-app.sh all`: both apps built, both Help Books made from the
  revised guide (`sharpening-map.html` carries the new sentence).
- After the CI fix (test change only): `swift build --build-tests` clean, no
  warnings in the file changed. Full `swift test`: **1949 tests in 251
  suites passed** after 121.5 s, 1 known issue (the same).
  `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3`:
  Build complete (21.3 s), no warnings or errors printed. No bundle rebuild:
  nothing under `Sources/`, `Scripts/` or the guide changed.

## For a person

- At fit on a noisy photo (a high-ISO raw), with Amount above 0: show the
  sharpening map, wait for it to settle, drag Masking slowly and release.
  The map should not change on release. Drag Exposure, then Masking right
  after release: the first frames may be the estimate (darker in smooth
  areas) until the pause, which is expected.
- The same at 100% and 400%, and on the largest raw at hand (45 MP or more):
  the drag should stay as smooth as before; if three kept frames in a row
  were too slow, the map shows the estimate during drags at that zoom (still
  exact on release). The budget times the mask render only, not the layer's
  commit of a whole-size frame (96 MB at 24 MP), so smoothness when zoomed
  is a person's check (designer M4).
- Drag Exposure, release, and grab Masking at once, on a compressed raw of
  24 MP or more: the drag must not stall while the refinement decodes (C1).

## Files

- `Sources/PhotoCore/Edits/SharpeningMapLiveFrame.swift` (new): the frame
  source, the budget rule and `KeptFrames` (the run of three, the zoom
  check).
- `Sources/PhotoCore/Edits/SharpeningMapRefiner.swift`: `renderFromKeptInput`
  (nonisolated over a `Mutex` snapshot of the kept input); the key and the
  map frame shared with `render`; the test hook `willFill`.
- `Sources/PhotoCore/Edits/LiveRenderSession.swift`:
  `Frame.isFullResolutionMap`.
- `Sources/PhotoApp/Model/AdjustmentEditor.swift`: map frames through
  `SharpeningMapLiveFrame`; `KeptFrames` and the size each frame was asked
  for; no refinement after a kept frame of the zoom shown.
- `Sources/PhotoApp/Model/DebugScript.swift`: `print sharpenmap` shows the
  frame's source, the kept-frame count and the flag.
- `Tests/PhotoCoreTests/SharpeningMapDragTests.swift` (new);
  `SharpeningMapSessionTests.swift` (the large test measures kept frames).
- `docs/USER_GUIDE.md`: Sharpening Map topic.

## README

Nothing.
