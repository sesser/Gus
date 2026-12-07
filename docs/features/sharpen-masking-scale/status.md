Issue: #72 · Complexity: Hard

# Sharpening Masking at reduced scale: implementation status

Owner: swift-macos-engineer. Bug fix (no PRD or `design.md`,
`docs/WORKFLOW.md` "Bug fixes"). Branch `bug/sharpen-masking-scale`, cut from
`develop` at `0a3d493`.

**Status: Done.** Built to the owner's ruling on DQ1 (option 2a, below).
No rendering changes: no pipeline bump, no golden update. Next: code-reviewer
(on opus: Hard, and the diff touches off-main-actor work), then qa-tester.
The map's frames during a drag change source but not their look or any
control, so a designer review is the main session's call (see Design record).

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

- **Never decodes.** `renderFromKeptInput` returns nil instead of rendering
  an input; only the refinement after a pause fills it, as before. Work runs
  on the refiner actor, off the main actor.
- **Falls back** to the estimate when: no input yet (the map was just shown,
  before its first refinement), another control changed (Exposure and so
  on), the input was purged (map hidden), or a kept frame went over the
  live frames' budget (`SharpeningMapLiveFrame.budget`,
  `LiveRenderSession.draftDropThreshold`, 0.1 s). The over-budget flag lasts
  until the zoom or the photo changes or the map is shown anew.
- **Cancellable**: the request's `RenderCancellation` is checked before the
  mask renders.
- A frame from the kept input is marked `Frame.isFullResolutionMap`. It is
  already what the refinement would show for its values and zoom, so the
  editor skips the refinement after it (and stops one under way); after an
  estimate frame the refinement is scheduled as before.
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
| 24 MP cost | `LargeSharpeningMapTests` (measured) | Kept-input drag frame at fit 0.034–0.036 s, whole 0.042–0.048 s (budget 0.1 s); mean at fit, Masking 30, 0.927 = refined 0.927 (live estimate 0.504) |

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

## Pipeline version and goldens

Unchanged: `PreviewCacheKey.currentPipelineVersion` is still 14, nothing
under `Tests/PhotoCoreTests/Goldens` changed (`git diff 0a3d493`), and
`UPDATE_GOLDENS` was never run. No rendering of any stack changed.

## Builds

- Baseline at `0a3d493`: `swift build` clean; full `swift test` 1941 tests in
  250 suites passed, 1 known issue (the existing one in "RAW decode settings").
- Latest: `swift build` clean, no warnings. Full `swift test`: 1946 tests in
  251 suites passed, 1 known issue (the same).
- `LARGE_RENDER_TESTS=1 swift test --filter LargeSharpeningMapTests`: passed
  (figures above).
- CI toolchain:
  `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3`:
  Build complete. Its one warning, `SmartAlbumTests.swift:165` (unused
  result), is in a file this branch does not touch.
- `Scripts/build-app.sh`: built.

## For a person

- At fit on a noisy photo (a high-ISO raw), with Amount above 0: show the
  sharpening map, wait for it to settle, drag Masking slowly and release.
  The map should not change on release. Drag Exposure, then Masking right
  after release: the first frames may be the estimate (darker in smooth
  areas) until the pause, which is expected.
- The same at 100% and 400%, and on the largest raw at hand (45 MP or more):
  the drag should stay as smooth as before; if kept frames were too slow,
  the map shows the estimate during drags at that zoom (still exact on
  release).

## Files

- `Sources/PhotoCore/Edits/SharpeningMapLiveFrame.swift` (new): the frame
  source and the budget rule.
- `Sources/PhotoCore/Edits/SharpeningMapRefiner.swift`: `renderFromKeptInput`;
  the key and the map frame shared with `render`.
- `Sources/PhotoCore/Edits/LiveRenderSession.swift`:
  `Frame.isFullResolutionMap`.
- `Sources/PhotoApp/Model/AdjustmentEditor.swift`: map frames through
  `SharpeningMapLiveFrame`; the over-budget flag; no refinement after a
  kept frame.
- `Sources/PhotoApp/Model/DebugScript.swift`: `print sharpenmap` shows the
  frame's source, the kept-frame count and the flag.
- `Tests/PhotoCoreTests/SharpeningMapDragTests.swift` (new);
  `SharpeningMapSessionTests.swift` (the large test measures kept frames).
- `docs/USER_GUIDE.md`: Sharpening Map topic.

## README

Nothing.
