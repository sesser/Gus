# Auto Tone: code review

Owner: code-reviewer. Date: 2026-12-04. Step 4 of `docs/WORKFLOW.md`.
Reviewed: `feature/auto-tone`, 7d5ab34..2de56d7 (cdc27d6, added since, is the design review's
`review.md` only). Build and tests: `swift build` clean; `swift test --filter
"AutoTone|Auto Tone|Auto adjustments|AdjustmentsTests|HDRChoice|LibRawDecoderTests|RAWDecodeGraph|SavedEditsRead|Localization|Branding|HelpBook|InAppHelp|GoldenTests"`:
210 tests in 24 suites passed. The failures below come from throwaway tests run in a scratch worktree
(since removed). Nothing was committed and nothing under `Sources/` or `Tests/` was edited.

## Verdict

Not ready. The structure is sound: plain slider values, no change to any renderer file, no golden or
pipeline change, the same off-main-actor and undo paths, and strings and the guide in order. But R1
(a Must, and the reason for the feature) fails on two kinds of input the tests don't cover, both
reproduced with the real `AdjustmentRenderer` (C1, C2). Some scenes also get Highlights and Whites
values that aren't whole numbers (C3).

## Findings

| # | Severity | Where | Finding | Failure | Rule |
| --- | --- | --- | --- | --- | --- |
| C1 | Blocker | `Sources/PhotoCore/Edits/AutoTone.swift:173` (`guards`), used by `clips` at 175–182 | The clip check looks only at the brightest 2 % of the protected pixels **by brightest channel**. The model's own premise is that recovery (negative Highlights) and Shadows act by **luminance**. So a saturated patch slightly darker by channel than a neutral highlight is never checked. Highlights pull the neutral highlight down, and the saturated patch gets almost no recovery. | Scene: 90 % at 0.001; 8 % neutral at 0.02; 1.5 % blue (0, 0, 0.7); 0.5 % neutral at 0.75. `measure` gives Exposure +1.55, Highlights −50, Whites −50. Through the model, the neutral patch ends at 0.970 and the blue patch at 1.71: 1.5 % of the image newly clipped, against R1's 0.5 pp tolerance. **Real renderer**: the same scene as an image, rendered by `AdjustmentRenderer` with Auto's values, goes from 0 to 793 of 49 152 pixels at or above 0.98 (1.6 %). A red sign (0.8, 0, 0) under a 0.85 neutral patch ends at 1.48. It needs only a neutral patch of at least 2 % of the protected pixels (0.3 % of the image here) brighter by channel than the coloured one: a lamp or a white figure beside a coloured light or sign, which is the engine bay's composition. Fix direction: evaluate `clips` over every protected pixel that could reach the line, for example all pixels whose peak × 2^(largest Exposure) × (largest Shadows gain at its luminance) reaches `clipLine`, which is an exact bound. Or evaluate the whole pool. Add the scene above as a model test and as a renderer test. | PRD R1, R2, ruling 10, AC1, AC12 |
| C2 | Should fix | `AutoTone.swift:93–102` (`neutralized` keeps Contrast and the tone curve) and `rendered` at 276–283 | The measuring render already has Contrast and the point curves applied. The model then applies Exposure (linear) and a tone table **without** Contrast on top of it. The renderer applies Exposure **before** a single table that holds Whites, Blacks, Contrast and the curve (`AdjustmentRenderer.globalSteps`; `ToneTable.tone`: whites and blacks, then contrast). The two only agree when Contrast is 0 and the curve is identity. The doc comment ("Contrast … then counts as it will once the group is on") says they always agree. | Contrast −50, image: 0.03 background with a 30 × 30 patch at 0.6 (1.8 %). The measuring render shows the patch at 0.464. Auto gives Exposure +0.85, Blacks −58, and the model says the patch ends at 0.837. **The real renderer puts it at 1.08**: 0 to 900 pixels clipped (1.8 %). Negative Contrast steepens the tone table near white, so a tone pushed over by Exposure before it clips sooner than the model predicts. Positive Contrast errs the other way (too cautious). A tone curve does the same. Fix direction: measure with Contrast 0 and the curve identity as well, and model them in `rendered` with the full `ToneTable` (contrast and curve), which is the renderer's own table. Then the model is the renderer's order. Add a renderer test with Contrast −50. For what stays nonlinear between Exposure and the end (Dehaze, Clarity, a look-up table, Color Mixer), see Q2. | PRD R1, R9 (measure the rest as it is), "the model must match the renderer" |
| C3 | Should fix | `AutoTone.swift:192–195` and `218–221` | Highlights and Whites are written as `-recovery * 100` with `recovery = amount / 100`. For 8 amounts (7, 14, 28, 29, 55, 56, 57, 58) that isn't the integer, because (n/100)·100 ≠ n in floating point. | Scratch run, real code: a scene of 20 000 neutral pixels spread from 0.025 to 0.1 plus 2 000 at 0.80 (or 0.81) gives `highlights: -28.999999999999996, whites: -28.999999999999996`. The red-sign scene in C1 gives `-55.00000000000001`. `ParameterBuilder` stores the number as it is, so the render hash differs from the same values set with the slider, which rounds to whole steps (`AdjustControls.swift:309`): AC5 fails on these scenes. The AC5 test passes only because its dark scene lands on an amount that comes out exact. Fix: pass the integer amount through (`highlights: -amount`), or round in `values`. Add a test that loops over scenes covering several amounts. | PRD R7, AC5 |
| C4 | Should fix | `Tests/PhotoCoreTests/AutoToneTests.swift:530–548` (`rawsByEitherDecoder`) | AC9's test can't fail. `abs(exposure) <= 4` is guaranteed by `measure`'s clamp. On this Mac the system decoder reads both DNGs, so the only comparison (`if !SystemRAWDecoder.reads(url)`) never runs. The "LibRaw" half measures `LibRawDecoder.decode(...).image(...)` directly, not through `AutoAdjuster.tone`, the path the app takes. The edited `LibRawFallbackPipelineTests` line 596 has the same `(-4...4)` tautology. | Replace `measure` with one that returns `exposure: 99` and the AC9 test still passes. Fix direction: use a raw the system doesn't read here (the small X-Trans DNG `GPUDemosaicDecodeTests.systemReadsSmallXTrans` probes, gated the same way). Run `AutoAdjuster.tone` on it and assert something the scene decides, for example that the result isn't `.neutral` and that Exposure lies within a stated band of the measurement of the same picture's decode. | PRD AC9 (R12) |
| C5 | Nit | `AutoTone.swift:22–24` against `apply(to:)` at 81–88 and both callers | The doc says that with too little to measure "there is no measurement and nothing is set". But `measure` returns `.neutral`, and both the Adjust tab and the grid then `apply` it. That **sets** Exposure, Highlights, Shadows, Whites and Blacks to 0, turns Light on and records an "Auto Tone" undo step. | A photo almost entirely blown (≥ 99.5 % of pixels with a channel ≥ 0.98 at Exposure 0) with a hand-set Exposure −2: Auto Tone resets it to 0 and the photo is blown again. The old Auto gave such a photo a negative Exposure. Either correct the comment, or have `measure` say "nothing measured" (an optional) and leave the stack alone. The second is a behavior choice, see Q1. | Comment accuracy; PRD R2 |

## Questions

- **Q1 (product manager).** When Auto Tone finds nothing to measure (almost all black, or almost all
  clipped), should it leave the photo's values alone, or reset the five Light values to 0 as it does now
  (C5)? Ruling 5 allows overwriting hand-set values when Auto measured something. It doesn't say what
  happens when it measured nothing.
- **Q2 (product manager).** R1 is a Must, and R9 says Auto measures with every other adjustment as it is.
  Dehaze, Clarity, a look-up table, the Color Mixer and Color Grading sit between Exposure and the end of
  the pipeline and are nonlinear, so on a photo that has them the model can only approximate. Contrast and
  the point curve can be modeled exactly (C2). Should R1 be stated for photos without those adjustments,
  with the rest recorded as a known limit in `docs/SCOPE.md`?

## Checked and fine

- **No rendering change.** No file under `Edits/` other than `AutoTone.swift` (new), `AutoAdjust.swift`
  (measurement only) and a comment in `BatchEdit.swift` changed. No renderer, `ToneTable`,
  `LocalToneCurve`, `PreviewCacheKey` or golden is in the diff. `GoldenTests` pass. No pipeline bump is
  needed, and none was made.
- **Model against the renderer, neutral and saturated pixels, Contrast 0.** Exposure is a linear scale
  (`CIExposureAdjust`). The local gain comes from `LocalToneCurve.gain`, read on Rec. 2020 luminance (the
  same 0.2627/0.6780/0.0593 as `luminanceGuide`) and multiplied into every channel. The tone table is
  applied per channel in the sRGB-encoded Rec. 2020 space (`perceptualSpace`), whites and blacks first,
  positive highlights only above 0, so applying it to the brightest channel is exact (monotone and the
  same for every channel when the curve is identity). The model reads the pixel's own luminance where the
  renderer reads a smoothed one; the engineer documents this, and `rendererAgreesWithTheModel` bounds it.
  Shadows is linear in the slider (`stops` = shadows · 3 · tanh(…)), so `needed / perSlider` is exact.
  Luminance ≤ brightest channel holds for any pixel (the weights sum to 1), so `included` is a subset of
  `pool`.
- **I reproduced the measurement independently** (a port of `measure` and `rendered`): AC12's blue 0.7
  scene gives Exposure +1.0, Highlights and Whites −95, blue at 0.9775, as `status.md` reports.
- **Idempotence (R9).** `neutralized` resets exactly the five values, turns Light on and keeps every other
  module. `apply` writes the same five and turns Light on, so a second measurement sees the same render.
  `idempotent` checks this on a real file, including the stored-stack round trip and Light turned off.
  Exposure's rounding (`(ev / 0.05).rounded() * 0.05`) has the same representation as the slider's
  (`(value / step).rounded() * step`). Negative zero (`-0.0`) is not stored (`ParameterBuilder` compares
  equal to the default).
- **R13 / ruling 12.** `medianChange` uses the median of `included` (unclipped, not near-black, before
  Exposure), and `rendered` applies Exposure itself. Blacks is never positive (`proposedBlacks` ≤ 0).
- **Batch path (`BatchActions.autoTone`).** The structure is unchanged: it reads saved stacks after the
  pending writes (`savedEditStacks`), measures in `Task.detached`, checks `Task.isCancelled` and
  `batchAutoRun.owns(run)` between photos, writes nothing on Stop, and makes one `changeAdjustments` call
  (one undo step on the write chain) with only the type of the payload changed. **Adjust tab
  (`AdjustmentEditor.autoTone`)** goes through the existing `measure`: detached work, a version check
  before writing, then one `change(..., .committed)`.
- **Swift 6.** `AutoTone` and `Sample` are `Sendable` value types, and the closures passed across actors
  capture only them. No `@unchecked Sendable` or `nonisolated(unsafe)` was added. The measurement is pure
  and runs off the main actor.
- **Tests that test something.** AC1–AC4, AC11 and AC12 are judged through the model, and two renderer
  tests (`rendererAgreesWithTheModel`, `rendererKeepsBlue`) tie the model to `AdjustmentRenderer`. AC12
  has a real-renderer test, and the engineer showed that it fails on the luminance-only code (a failing
  run of the unfixed code, as `docs/WORKFLOW.md` asks). AC2 rebuilds the old math from the scene. AC7
  measures a real file.
- **Determinism.** I accept the engineer's structural argument: the scene tests are pure functions of
  fixed-seed data with no clock or shared state; the file tests are serialized, each file is written once,
  and Core Image renders on one machine; nothing waits. My own scratch failures are deterministic for the
  same reason (pure functions). The renderer ones exceed the tolerance by a factor of 3 or more.
- **AC6** has no app-level test target (only `PhotoCoreTests` exists). The catalog test checks the
  catalog's undo, not `AdjustmentEditor`'s registration. The bundle check in `status.md` is the real
  evidence. qa-tester should repeat it with the debug script's `auto` command, not `click`: #345, `click`
  isn't undo-grouped.
- **Strings.** `Auto Exposure` was renamed to `Auto Tone` and `Measuring exposure %lld of %lld` to
  `Measuring tone %lld of %lld`. The hint was added and the old tooltip removed; nothing else used it.
  `Auto` stays for white balance and the lens. No product name appears. `LocalizationTests` and
  `BrandingTests` pass. `Auto Exposure` remains only as history labels in two unrelated tests
  (`LibraryRemovalTests`, `StoredLookTests`) and in `docs/SCOPE.md`, which is for Ship.
- **Guide.** The new `### Auto Tone` topic is under `## Editing`, inside the `library-only` region that
  runs from line 247 to 1836, and needs no marker of its own. `HelpBook` and `InAppHelp` pass.
- **UI wiring.** The menu reads `model?` from focused values as before. Toolbar `id: "auto"` is kept. The
  inspector button is an `AppKitButton` with `.disabled(editor.isMeasuring)`. The designer reviews the
  look.
- **Risk-area items not touched:** no migration, edit-stack format, operation, `AdjustmentParameters`,
  sidecar, pair write, master write, parser, subprocess, file writing or network.

## Follow-up

### Second pass (2026-12-04)

Reviewed: f2f3d38 (2de56d7..f2f3d38, after this file's first pass at 415bc22 and the design review at
cdc27d6). The PRD now has rulings 13 (R14, AC13) and 14 (R1 and R2 guaranteed only without Dehaze, Clarity,
look-up tables, Color Mixer, Color Grading). Build and tests: `swift build` clean; `swift test --filter
"AutoTone|Auto Tone|AutoAdjust|Auto adjustments|AdjustmentsTests|HDRChoice|LibRawDecoderTests|LibRawFallback|RAWDecodeGraph|GPUDemosaicDecode|LibraryRemoval|StoredLook|Localization|Branding|HelpBook|InAppHelp|GoldenTests"`:
266 tests in 27 suites passed. Both AC9 tests ran (neither was skipped). The scratch repros ran in a
throwaway worktree under the scratchpad, which has since been removed. They are kept at
`/private/tmp/claude-501/s/821542688326/scratchpad/ReviewPass2Repros.swift`. Nothing under `Sources/` or
`Tests/` was edited.

**Verdict, second pass.** C1 to C5 are fixed as asked. But R1 still fails through the real renderer, by
up to 4.9 pp, on a dark scene with many small lights (C6, Blocker). The cause is the gap between the
pixel's own luminance and the smoothed one, which the first pass accepted too readily. The new 0.97 line
was meant to cover that gap and does not. Saturation and Vibrance also break R1, and ruling 14 does not
list them (C7). Not ready for QA until C6 is fixed and C7 is ruled on.

| # | Status | Commit | Note |
| --- | --- | --- | --- |
| C1 | Fixed (model) | f2f3d38 | `clips` now evaluates every protected pixel that could reach the line. The binary search is exact: `LocalToneCurve.stops` is non-increasing in luminance for Shadows ≥ 0 and recovery ≥ 0 (both softplus terms fall as `s` rises), and Auto never sets negative Shadows. So the pool's lowest luminance gives the most lift any pixel can get. `rendered` rises with the peak, because every table step is monotone (Blacks' slope is ≥ 1, Whites' ≥ 0.4, and contrast and monotone splines also rise). Pixels before `first` therefore cannot reach `protectLine`, nor `clipLine`. Model repro: the blue-beside-lamp scene now gives Exposure +0.35, H/W −100, Shadows 61, blue 0.964, share 0. The red sign gives 0.969. **Renderer repro:** newly clipped pixels drop from 793 to 200 (0.41 %). All 200 are the blue patch's edge ring (up to 1.197), which the model puts at 0.964. That is C6, not this finding. **Readback orientation: the engineer is right.** `33 * 256 + 33` in my first-pass test read 0.001 (the frame), and `(192 − 1 − 33) * 256 + 33` reads the blue (0.0415, 0.700). Only a value I printed was wrong. The 793 in C1 counted the whole image and stands, and the C2 patch index (row 95 of a block spanning 80 to 110) lands inside the patch both ways. **The 0.97 line**: it agrees with every bound, since all of them are upper bounds. AC2's Exposure is at most log2(0.97/0.5) = 0.956, which floors to 0.95 (≤ 0.996). AC12's blue ends ≤ 0.97 (≤ 0.98). AC1's share can only fall, and A2 lets the engineer tighten. `averageSceneStaysClose` (R11) still passes. A pixel already between the two lines is held under 0.98, so the line does not darken it. But it is justified by one measured point (0.9796 against 0.9801, a 0.05 % gap). The gap it is named for, smoothed against own luminance, reaches +25 % at edges (C6), so the doc comment claims more than the margin delivers. Size it from the residual left after C6 is fixed (≤ 2.7 % in my probe). |
| C2 | Fixed | f2f3d38 | `neutralized` measures with Contrast 0 and a flat curve, and `rendered` applies `ToneTable.tone` (Whites, Blacks, Contrast) and then `Finish.apply` (the composite, then each channel's curve), in the renderer's order (`globalSteps` → `ToneTable.rgbTable`). The per-channel maximum is a true upper bound: every curve step is monotone and each channel ≤ peak, so `curve_c(composite(tone(x_c))) ≤ curve_c(composite(tone(peak)))`. It is exact for the composite alone. `Finish(adjustments)` takes the stored Contrast (Light is turned on by `apply`) and `effective.toneCurve` (off means identity), which is right. Repro: at Contrast −50 the patch now ends at 0.936. In the first pass it was 1.08. The remaining 224 clipped pixels are the patch's edge ring (C6). That leaves `rendererWithContrastAndCurve` passing by 21 pixels under the 245 allowed. R9 still holds, and the idempotence test was rightly changed to expect Contrast **not** to change the values (they now differ only through the model). |
| C3 | Fixed | f2f3d38 | The integer amount is passed through (`values(exposure:amount:)`), with `0` not `-0.0`. My scratch repro now gives −29, −30 … −40 and −100, all whole. `wholeSteps` covers at least 5 amounts and compares render hashes. `(amount − 1e-9).rounded(.up)` after 24 bisection steps (resolution 6 × 10⁻⁶) can round up one step past an exact integer threshold, which is the safe direction. |
| C4 | Fixed | f2f3d38 | Mutation check: with `AutoAdjuster.tone` forced to Exposure 99, **both** AC9 tests fail. `rawsByEitherDecoder` fails at its `!SystemRAWDecoder.reads` comparison, so on this Mac the system does not read one of the two DNGs. `rawOnlyLibRawDecodes` fails on Exposure and on the white-balance check. `rawOnlyLibRawDecodes` ran (not skipped), and it goes through `AutoAdjuster.tone`, so it reaches LibRaw by the app's path. The `LibRawDecoderTests` tautology is gone. |
| C5 / R14 | Fixed | f2f3d38 | `measure` returns nil for too little to measure, and so does `AutoAdjuster.tone`, also when `PixelSample` fails. Adjust tab: the `measure` helper's closure returns nil, `try?` flattens it, and `guard let result` returns before `change`, so the stack is unchanged and no undo is registered. Grid: a nil photo is never put in `measured`, and `guard !measured.isEmpty` returns before `changeAdjustments`, so with none measured there is no undo step, and otherwise one step covers only the measured photos. The `defer` still clears progress. `mode == .loupe` goes to the editor path. Every caller (`DebugAdjustCommands`, `AdjustView`, the toolbar, the menu, the context menu) goes through these two. `nothingToMeasure` and `nothingToMeasureInFiles` cover the PhotoCore side. The undo-manager half of AC13 has no app test target, and the loupe path was checked in the bundle (status.md). The grid path is in the "For a person" list, which is right. The doc comment now says what the code does. |
| Q1, Q2 | Ruled | PRD | Rulings 13 and 14. Q2's list was mine, and it was incomplete: see C7 and Q3. |
| Guide | Fine | f2f3d38 | The new sentence matches the code: "almost all" means fewer than 0.5 % of pixels between near-black and clipped. There is no undo step for such a photo, and in a selection the others still change. It sits inside the library-only region. `HelpBook` and `InAppHelp` pass. See C9 for the sentence before it. |
| Cost | Fine | f2f3d38 | Nothing is quadratic. Each `clips` call is one binary search (log n renders) plus at most one pass over `pool[first...]`, and it stops early once `count > allowed`. `measure` calls `clips` at most about 75 times (24 + 24 + 24 bisection steps plus a few), after one sort. Worst case measured: 65 536 samples with a deliberately loose bound (one pixel of luminance 0.0003, so `first` is about 0 and every false call scans the whole pool), H/W −100 with the Shadows search, took 0.13 s with no curves and 0.15 s with Contrast and per-channel curves. A dark 256 × 192 scene took 0.04 s. That is on top of the 256 px render, per photo and off the main actor, which is acceptable for a batch. `Finish.apply` allocates an array on every call (`channels.map`). That is minor and could be three optionals. |

New findings:

| # | Severity | Where | Finding | Failure | Rule |
| --- | --- | --- | --- | --- | --- |
| C6 | Blocker | `AutoTone.swift:341–348` (`rendered`: `local.gain(luminance: pixel.luminance * scale)`), `AutoAdjust.swift:176–179` | The model reads each pixel's **own** luminance for the local gain (Shadows, negative Highlights). The renderer reads `smoothedLuminance`, an edge-preserving upsample of a 256 px copy. Near the edge of a small bright feature over a dark area, the smoothed luminance is much lower than the feature's own. So there is more Shadows lift and less recovery than modelled, and the edge ring clips. The 0.97 line covers 1 %, but the gap here is up to 25 %. I accepted this in the first pass on the strength of `rendererAgreesWithTheModel`, which uses one large block. Missed there. | Through `AdjustmentRenderer`, 256 × 192, background 0.002 with a 0.03 band (256 × 60) and a grid of square lights (size s, spaced 3s) in the dark part. Neutral 0.6, 8 px (6.5 % of the image): Auto gives +1.25, H/W −29. **0 → 600 pixels clipped (1.22 %), and the model says 0.** Neutral 0.6, 5 px: 0 → 1632 (3.3 %). Blue (0, 0, 0.7), 8 px: +0.45, H/W −100, Shadows 54, peak 1.21, **0 → 2400 (4.9 %)**. Red (0.8, 0.1, 0.05), 8 px: 0 → 2400 (4.9 %). Blue, 12 px: 0 → 1680 (3.4 %). R1 allows 0.5 pp. Night scenes, string lights, signs and speculars on chrome are this genre, and so is the engine bay. Existing tests: `rendererBlueBesideALamp` passes with 200 of 245 allowed, and `rendererWithContrastAndCurve` with 224 of 245. Both pass on the tolerance, with edge pixels the model does not predict, which is a thin margin for CI's GPU. **Fix direction (checked):** read the renderer's own `AdjustmentRenderer.smoothedLuminance` of the measuring render (decoded: the guide is L^0.25, so take ^4) beside the samples, and give `rendered` that value × 2^Exposure for the gain. In the three 8 px scenes that model predicts the renderer's clipped count **exactly** (600/600, 2400/2400, 2400/2400). Its worst per-pixel error is 0.1 %, 1.1 % and 2.7 %, against 3.1 %, 25 % and 7.2 % with the pixel's own luminance. The binary search bound then uses the lowest smoothed luminance in the pool. Add the small-lights scene as a renderer test, and tighten the two tests above to assert the model's count rather than the tolerance. | PRD R1 (Must), AC1, AC12 |
| C7 | Should fix (needs Q3's ruling) | `AutoTone.neutralized` / `rendered`, against `AdjustmentRenderer.globalSteps` 150–175 | The model covers Exposure, the local gain and the tone table. Everything the renderer applies **after** the table is in the measuring render, applied to the unexposed picture, and the model then exposes and tones the result. That order is wrong for anything that is not a scale. Ruling 14 excuses Color Mixer and Color Grading, but not **Saturation**, **Vibrance** or **Black & White**, which sit in the same place. After `globalSteps` come masks (whose range masks select on the exposed picture), vignette and sharpening, by the same argument. I did not reproduce those. | Through the renderer: a 40 × 40 patch (3.3 %) over a dark scene with a 0.03 area. **Saturation +50**, red (0.45, 0.05, 0.02): the measuring render shows 0.609, the model holds it at 0.966, and the renderer puts it at **0.995: 0 → 1600 clipped (3.3 %)**. Saturation +100, blue (0, 0, 0.45): 1.043, 0 → 1600. Saturation +100, green: 0 → 304. **Vibrance +100**, red: 0.988, 0 → 1600, and for orange the same. Saturation 0 on the same scenes: 0 to 1 pixel. The reason: saturation scales the brightest channel's distance from the luminance after the table has compressed it, and `T` is concave near white, so `s·T(k·x) > T(k·s·x)`. Fix direction: either the PM extends ruling 14's list (Q3) and SCOPE says so, or Saturation (linear, in the working space) is neutralized in the measuring render and modelled, which needs RGB in `Sample`. Vibrance is a Core Image filter whose curve the model cannot follow exactly. | PRD R1, ruling 14 |
| C8 | Nit | `docs/USER_GUIDE.md:588–590` | "so a bright part that was not blown out does not become so" is an unconditional promise. Ruling 14 (and C7) make it best-effort with some adjustments. The guide does not have to list the modules, but "usually" or a clause such as "unless other adjustments (Dehaze, Clarity, a look) brighten it again" would keep it true. The designer checks terms. | A user with Dehaze +60 presses Auto Tone and gets a clipped highlight the guide said would not happen. | Guide accuracy |
| C9 | Nit | `docs/features/auto-tone/status.md` (The measurement; AC12 row; Open question 7, limit 2) | Stale after round 3. "held where the 99.5th percentile would pass 0.98", "ends at or under 0.98" (now 0.97), "blue channel ends at 0.9775" (now ≤ 0.97), the "fewer than 0.5 % … no measurement" sentence twice, and limit 2's "about 0.15 EV, edge pixels only", which C6 contradicts. | A reader takes the old lines and numbers as current. | `status.md` accuracy |

Questions (second pass):

- **Q3 (product manager).** Ruling 14 lists Dehaze, Clarity, look-up tables, Color Mixer and Color
  Grading. Saturation and Vibrance (C7, reproduced: 3.3 % newly clipped at +50), Black & White, masks
  (local adjustments, which also select on the picture Auto changes), vignette and sharpening also act
  after the tone table, so R1 is best-effort with them too. Extend the list (or state R1's guarantee
  positively: "for photos whose adjustments are only white balance, Lens, crop, the Light group and the tone
  curve"), or ask the engineer to model Saturation? Modelling Vibrance and masks exactly is not practical.
- **Note on the curve bound (no finding).** `Finish` and the binary search assume curves that rise. The
  renderer forces each channel to be monotone with a running maximum (`ToneTable.rgbTable`), and
  `ToneCurve.normalized` does not sort y, so a curve drawn to fall at the top would be undershot by the model.
  Not reproduced. It is an inverted curve, outside any normal use.

Determinism: the new tests are pure functions of fixed data, or single Core Image renders on one machine
with no clock, no shared state and no waits. I accept the structural argument. My scratch results are
deterministic for the same reason, and they exceed the tolerance by factors of 2.4 to 10 (C6) and 6.5 (C7).
The two renderer tests named in C6 pass by 45 and 21 pixels: deterministic here, but a GPU-dependent margin.

Risk area: none newly touched by f2f3d38. It changes no catalog, edit-stack format, renderer, goldens,
pipeline version, parser, subprocess, file writing or network. The undo path changed only by not recording
an empty step.

### Third pass (2026-12-04)

Reviewed: ce4e4cc (b2db7ad..ce4e4cc, the engineer's round 4 after ruling 15: R15, AC14; ruling 14 superseded).
Build and tests: `swift build` clean; `swift test --filter
"AutoTone|Auto Tone|AutoAdjust|Auto adjustments|AdjustmentsTests|HDRChoice|LibRawDecoderTests|LibRawFallback|RAWDecodeGraph|GPUDemosaicDecode|PreviewGenerator|Localization|Branding|HelpBook|InAppHelp|GoldenTests"`:
243 tests in 26 suites passed, none skipped. Repros ran in a throwaway worktree under the scratchpad (since
removed), through the real renderer and, for files, through `PreviewGenerator`. They are kept at
`/private/tmp/claude-501/s/821542688326/scratchpad/ReviewPass3Repros.swift`, `ReviewPass3Raw.swift` and
`ReviewPass3Raw2.swift`. Nothing under `Sources/` or `Tests/` was edited here.

**Verdict, third pass.** C6 to C9 are fixed. The check works as designed on every image I gave it through the
render seam, and the AC14 tests are real: with `verified` forced to return the model's values, 12 of their
cases fail. But on a camera raw the check renders a different picture from the one the app shows and exports.
A raw's decode depends on the Light values (Highlights or Exposure below 0 turn on the decoder's extended
range), and the shared decode is always the baseline's. On a dark raw with a bright patch, the feature's own
case, the check passes values that clip 2.7 times R1's tolerance in the real render (C10, Blocker). Not ready
for QA.

| # | Status | Commit | Note |
| --- | --- | --- | --- |
| C6 | Fixed | ce4e4cc | `Sample.local` is the renderer's `smoothedLuminance` of the measuring render, decoded (`^(1/encodingPower)` = ^4), and `rendered` reads it for the gain. The binary search's bound uses the pool's lowest `local`, which is still exact (`stops` falls as luminance rises, Shadows ≥ 0, recovery ≥ 0). If the sizes differ, the pixel's own luminance stands in silently, but both readbacks come from the same extent, so they cannot differ. **Repro** (the full `AutoAdjuster.tone`, counted independently): the lights grids now give 0, 0, 0, 0 and 84 newly clipped pixels, the model alone with no back-off needed. In the second pass they gave 600 to 2400. The blue lamp gives 12 and the red sign 9. `protectLine` 0.965 is now sized from a measured residual (1.26 % over, `rendererResidual` asserts the margin). That is what C6 asked. |
| C7 | Fixed (by R15) | ce4e4cc | My Saturation and Vibrance scenes: Saturation +100 blue goes from 1600 to 12, red from 1600 to 6, Vibrance +100 red from 1600 to 0. The rest of my set passes on the model alone. I added scenes that no test covers: Dehaze 80 goes from 600 to 0, Clarity 100 from 600 to 0, Sharpening 150 on 3 px lights from 2912 to 0, a lifting RGB curve gives 0, and Vignette +100 gives 152. Each back-off moved only Exposure, Highlights and Whites. All of this is through the render seam (no decode); see C10 for files. |
| C8 | Fixed | ce4e4cc | The guide says "tries to hold", names the small copy and the small allowance, and says a tiny bright detail can still blow out. That matches R15 and its known limit. It stays inside the library-only region, and `HelpBook` and `InAppHelp` pass. "With all your other adjustments applied" becomes true once C10 is fixed. |
| C9 | Fixed | ce4e4cc | The stale 0.98 and 0.97 lines, the 0.9775 and limit 2 are corrected or marked as round 3's. |
| Q3 | Ruled | PRD | Ruling 15 (R15, AC14). |

Checked and fine, third pass:

- **Baseline and newly-clipped count (R1, R2, R15).** `baseline` = `neutralized` with the photo's Contrast and
  curve restored. That is the photo with the five values Auto writes at 0 and Light on, as `apply` leaves it, and
  everything else as stored. The curve's own group state is kept, and `Finish` reads `effective.toneCurve`, so
  the two agree. Newly clipped = clipped after and not before, per pixel. That is stricter than R1's
  share-against-share comparison, because a pixel that is brought back cannot offset one that clips.
  `allowedNewlyClipped` floors 0.5 % of the pixels (245 of 49 152). The shortcut (`before` = the measuring render
  when `baseline == neutralized`) holds because that is the same stack. The result is independent of the Light
  values the photo has now, which R9 needs. See Q4 for what "before Auto" means.
- **The search.** `verified` returns the proposal only after a render passed. `passing` is set only by a
  candidate that passed, and `strongest` only when it passed. `.neutral` is returned without a render, but its
  stack is `baseline` itself (`apply` of zeros onto a stack whose five values are already zero), so it newly
  clips nothing by definition. The count is monotone in the fraction for everything Auto moves (lower Exposure,
  more recovery, lower Whites). If GPU noise breaks that, the cost is optimality, not correctness. There are at
  most 8 renders, the values are whole numbers and Exposure is on its step with no −0 (`backOffValues`).
- **R9 after a back-off.** Repro: Saturation +100 on blue, with Contrast 0, −30 and +40 and a blue-channel
  curve. Pressing a second time gives the same values. So does a third press with Exposure +2.5, Shadows −40 and
  the Light group off. `idempotentAfterPullingBack` covers the first two.
- **`sharedDecode` against `rendering`.** `rendering` is unchanged (the diff only adds code). `SharedDecode.image`
  is `renderer.apply` followed by `scaledToFit`, over the same `Self.decode` with the same
  `decodeLongEdge`/`draft`, which is `rendering`'s order. Repro: readbacks are bit-identical (max difference 0)
  to `generator.image` for a JPEG, two LibRaw-read DNGs, the X-Trans DNG and a system-read DNG. That holds for
  every stack whose decode settings equal the baseline's, including a radial mask and a white balance. It does
  not hold when they differ (C10). **RAWDecodeGraph rule:** the decode still comes from
  `RAWDecodeGraph.output(of:)` (via `decodeRAW`). Rendering one decode several times reuses that decode's own
  prepared graph, which is the same picture and table. The smear the rule guards against is one decode's graph
  reused for **another** decode, and that cannot happen here. `RAWDecodeGraphTests` pass.
- **Cancellation, Adjust tab.** `measure` refuses re-entry (`!isMeasuring`). The photo-change reset cancels
  `autoMeasureTask` and clears `isMeasuring`. The cancelled task returns before touching either, so it cannot
  clear a newer measurement's state. `withTaskCancellationHandler` passes the cancel to the detached work, which
  throws `CancellationError` at its next check, and `try?` turns that into nil. A result that arrives after the
  photo changed is dropped twice: by `Task.isCancelled` and by `item?.versionID == versionID`. A stale result
  cannot reach another photo.
- **Cancellation, grid.** Stop cancels the batch task, and the handler cancels the photo being measured. The
  loop-top guard and the post-loop `guard !Task.isCancelled` both return before `changeAdjustments`, so nothing
  is written, even when the cancel lands during the last photo's last render, after which `tone` returns without
  a further check. There is still one `changeAdjustments` call, so one undo step on the write chain. The `defer`
  clears progress only for the run that owns it.
- **Swift 6.** `SharedDecode` (non-Sendable `Decoded`) lives inside one synchronous call in the detached task.
  The `render` closure is non-escaping. The detached closures capture `Sendable` values only (`EditStack`,
  `URL`, `AutoAdjuster`, `Adjustments`), and the cancel handler captures a `Task`. No `@unchecked Sendable` or
  `nonisolated(unsafe)` was added. No image work runs on the main actor.
- **Tests are not tautologies.** Mutation: `verified` forced to return the proposal. `smallLights` (5 cases),
  `smallLightsWithVibrance`, `saturationAndVibrance` (5 failing cases) and `maskedBrightening` fail: 12 cases, 24 issues in
  all. `rightModelIsUntouched` passes, as it should. Each scene is counted by the test from its own two renders,
  not by `verified`. The cancellation tests cancel from inside the task (`withUnsafeCurrentTask`), so they don't
  depend on timing. `cancellationBetweenRenders` relies on the model failing its first check on that scene
  (1600 pixels), and it does.
- **Determinism.** I accept the structural argument: the scene tests are pure functions of fixed images with
  single renders on one GPU, no clock, no shared state and no waits. My C10 repro is the same: a fixed mosaic,
  single renders, and an excess of 2.7× the tolerance.

New findings, third pass:

| # | Severity | Where | Finding | Failure | Rule |
| --- | --- | --- | --- | --- | --- |
| C10 | Blocker | `Sources/PhotoCore/Preview/PreviewGenerator.swift:77–99` (`SharedDecode`, `sharedDecode`), `Sources/PhotoCore/Edits/AutoAdjust.swift:179` (decoded with the baseline's stack), against `AdjustmentRenderer.swift:1028–1030` | A raw's decode settings depend on the Light values: `rawDecodeSettings` sets `extendedDynamicRange = 1` when `tone.highlights < 0 || exposure.ev < 0`. The shared decode is made with the baseline's settings (Highlights 0, Exposure 0, so no extended range) and every candidate is rendered over it. But Auto's values almost always have negative Highlights (H/W share the recovery), so the loupe and export decode that photo with extended range. That decode renders bright tones up to 1.36× brighter here than the standard decode. The check therefore verifies a picture the app never shows. `SharedDecode`'s doc ("each as `rendering` would render it … must differ only in what neither depends on") is untrue for exactly the stacks it is used for. None of the AC14 tests can see this, because the render seam (`render: (EditStack) -> CIImage`) bypasses decoding. | Repro (`ReviewPass3Raw2`): a system-read DNG (1536 × 1152, the grey-ramp mosaic × 0.04, so a dark scene, with two patches at a raw level of 0.75 covering 1.5 %). `AutoAdjuster.tone(source:)` gives Exposure +1.35, Highlights and Whites −55, Shadows 64. The check, on the shared decode, counts 126 newly clipped (passes). **The real path** (`generator.image` per stack, so each is decoded as `rendering` decodes it) counts **667 of 49 152 (1.36 %)** against the 245 allowed. With a full-size non-draft decode, sampled to 256, it is 643. At a level of 0.85: 88 against **623**. At 0.45 and 0.6 the real path is also higher (178, 171) but under the tolerance. Even a bright raw where Auto sets only Exposure −0.05 goes from 0 (check) to 23 (real). JPEGs and LibRaw-only raws are unaffected: LibRaw applies only the white balance from the settings, and ImageIO none. **Fix direction:** decode once per distinct `renderer.decodeSettings(for:)`. For example, `SharedDecode` keeps its decode keyed by the settings it was made with and decodes again, then caches, when a stack's settings differ. That is at most two decodes: the baseline's and the extended range all of Auto's negative-Highlights candidates share. Correct the doc comment. Add a test through a **file**: a system-read DNG like the one above, `AutoAdjuster.tone(source:)`, and the newly clipped count taken from `generator.image` per stack (the real path), not from the shared decode. It fails on ce4e4cc. | PRD R1, R15 (Must), AC14; the owner's case is a camera raw (AC10) |

Questions, third pass:

- **Q4 (product manager).** R1 says "no larger than **before Auto**". The branch reads that as the photo with the
  five values Auto writes at 0, Light on and everything else as it is (`baseline`), not as the photo the person
  had on screen. R9 needs that: the answer must not depend on the Light values the photo has now. R2 and AC1's
  clipped sky agree. One consequence: on a photo whose highlights the person brought back by hand (a sky pulled
  under white with Exposure −1), those pixels count as already clipped (R2), and Auto may blow them out again.
  Confirm, and have SCOPE say "before Auto: with the Light values at 0" at Ship.
- **Q5 (product manager).** When even the strongest back-off fails the check (Exposure −4, Highlights and Whites
  −100), `verified` returns all five values at 0, so Shadows and Blacks change too. AC14 says "not other values
  changed", and R15 names only Exposure, Highlights and Whites. I could not build a picture that reaches this
  case (it needs an adjustment that brightens whatever Exposure does), so this is a question, not a finding.
  Is `.neutral` the wanted answer there, or "change nothing" as in R14?

Observation for a possible follow-up issue (not this branch's): because of the same `rawDecodeSettings` rule,
any raw renders its bright tones up to 17 to 36 % brighter at Exposure −0.05 than at 0 (`ReviewPass3Raw`, the
synthetic DNGs). A small negative Exposure brightens the highlights. That is a step in the renderer that
predates this feature, and C10's fix does not need it changed.

Risk area: yes. ce4e4cc touches off-main-actor work and its cancellation (`AdjustmentEditor`, `BatchActions`),
next to the undo path (the one write and one undo step are unchanged), and the decode path (`sharedDecode`,
read-only). It adds no parser, subprocess, file writing, network, migration, edit-stack format or rendering
change. `/security-review` is not needed.

### Fourth pass (2026-12-04)

Reviewed: f089b00 (66c2ffb..f089b00, the engineer's round 5: C10, rulings 16 and 17; Complexity now Hard). Model
for this pass: claude-opus-5-5. Build and tests: `swift build` clean; `swift test --filter
"AutoTone|Auto Tone|AutoAdjust|Auto adjustments|AdjustmentsTests|HDRChoice|LibRawDecoderTests|LibRawFallback|RAWDecodeGraph|GPUDemosaicDecode|PreviewGenerator|Localization|Branding|HelpBook|InAppHelp|GoldenTests"`:
249 tests in 27 suites passed, none skipped (`libRawDecodesOnce` runs on this Mac). `Auto Tone on a raw's decodes`
run 30 times: 30 of 30 passed. Repros and mutations ran in a throwaway worktree under the scratchpad (since
removed); the repro is kept at `/private/tmp/claude-501/s/821542688326/scratchpad/ReviewPass4Raw.swift`. Nothing
under `Sources/` or `Tests/` was edited here.

**Verdict, fourth pass.** C10 is fixed. Every render Auto Tone makes now goes over the decode `generator.image`
gives that stack. Counted through the real path, Auto's values stay within R1's tolerance on every dark raw I
tried (5 patch levels × 9 stacks, orientation 6, crops with turns and straightening) and on the 7 bright system
raws. `decodesAlike` is right for each decoder. The model's second measurement keeps R9 and the pixel
correspondence. Ruling 17's nil reaches both callers' existing no-change path. One Nit, no Blocker or Should
fix: ready for QA.

| # | Status | Commit | Note |
| --- | --- | --- | --- |
| C10 | Fixed | f089b00 | **Repro through `generator.image`** (`ReviewPass4Raw`, my third-pass mosaic: grey ramp × 0.04 with two patches). Every count is newly clipped pixels from `generator.image` per stack at 256 px draft, and again with a non-draft decode. Results are under 245 of 49 152 at every patch level: 0.45 (122), 0.6 (151), 0.75 (134; third pass 667), 0.85 (87; third pass 623) and 0.95 (104). The bases are none, Contrast +30, a hand-set Exposure −1/Highlights −50/Shadows 20, a crop, a crop with a quarter turn and 7°, Tungsten white balance, Saturation +80, an orientation-6 DNG, and that DNG cropped. The highest is 205 (0.75, orientation 6 with a crop). Draft and non-draft counts are equal in every case. The bright system raws: `pattern` gets Exposure −0.05 (the extended decode) and counts 23 and 21, under 245. Last pass the check counted 0 there and the real path 23; now the check renders that decode too. The other six give 0. **Mutations** (each reverted): every stack over the first decode, which is ce4e4cc's behavior, makes `darkRawWithBrightPatches` fail at 672 and 623, plus `theModelMeasuresItsOwnDecode` and `sharedDecodesAreTheLoupesDecodes` (bit-identical readbacks, decode count). No second measurement makes `theModelMeasuresItsOwnDecode` fail (count over 245, and `tone != model`). A second measurement without the baseline's clipped flags (`clipped: nil`) makes `theModelMeasuresItsOwnDecode` fail 3 times. LibRaw's `decodesAlike` as `first == second` makes `libRawDecodesOnce` fail (2 decodes). As `true` it fails the Tungsten check. The new tests can fail, and each catches the defect it names. |
| Q4 | Ruled | PRD | Ruling 16: "before Auto" is the five Light values at 0, everything else as it is. The code already did this. The SCOPE known limit is in R1 for Ship. |
| Q5 | Ruled, built | f089b00 | Ruling 17: `verified` returns nil, and `.neutral` is never tried (`nothingPasses` asserts the last render is the strongest back-off and the count is 8). `nothingPassesThroughTheSeam` takes it through `AutoAdjuster.tone`. Callers: see below. |

Checked and fine, fourth pass:

- **`Decoder.decodesAlike` against `PreviewGenerator.decode` and `LibRawDecoder`.** *System:* `first == second`
  on the whole `RAWDecodeSettings`. `decodeRAW` applies every field (`RAWDecodeSettings.apply(to:)`: white
  balance, boost, extended range, decoder version or machine learning, both noise reductions; `fullFrame` picks
  the filter). Equal settings with equal geometry therefore give the same decode call. The fallbacks
  (`withoutDecodeChoices`, the classical decode after a failed machine learning one) are functions of the
  settings, so `==` can only over-split (one extra decode), never share wrongly. *LibRaw:* `decodeWithLibRaw`
  passes only `url` and `longEdge` to `LibRawDecoder.decode`, and the one use of the settings is
  `CameraColorStep.apply(to:settings:)`, which reads `temperature` and `tint` only. The machine learning request
  falls back to `settings.classical`, which differs only in `machineLearning`. So temperature and tint equality
  is exact. *ImageIO:* `decodeWithImageIO` takes no settings, so `true` is right. The key is geometry plus
  settings, and the only other input to the decode is `decodeLongEdge`, which is a function of the geometry
  (`renderer.geometry(for:)`) and the constant `longEdge`. The key is complete. Each entry is judged by the
  decoder that made it. That would mislead only if the system decoder read a file for some settings and not
  for others that differ in a field LibRaw ignores. That is not possible when `SystemRAWDecoder.reads` is one
  test of the file, and when it is wrong in that direction, a new decode is made anyway (`==` false).
- **RAWDecodeGraph rule.** Each decode is made by `PreviewGenerator.decode`, so a system raw's comes from
  `RAWDecodeGraph.output(of:)` over a fresh `CIRAWFilter`, with a graph of its own. The two decodes are
  rendered interleaved on one context, and `sharedDecodesAreTheLoupesDecodes` shows each readback bit-identical
  to `generator.image` across four stacks, so neither decode borrowed the other's prepared graph.
  `RAWDecodeGraphTests` pass.
- **The second measurement (R4, R9, R2 correspondence).** *Sound:* the model predicts the picture from the pixels
  it measures, and the person sees the extended decode, so the key and headroom are measured there. That gives
  1.45 EV, not 1.35 (R4: the key the model was asked for, not a darker one forced by the bisection). *R9:* both
  measurements and the check depend only on `neutralized`, `baseline` and the decode settings those imply. None
  of these depends on the Light values the photo has. Repro: the hand-set Light base gives exactly the "none"
  values at every level, and a second press (`tone` over the applied values) gives the same values in all 45
  dark cases. *Correspondence:* both renders are `neutralized` at the same geometry and `longEdge`, from the same
  file. The extents are equal in every repro case, including orientation 6 and crop with turn and angle. Pixels
  over 0.3 agree to within a handful at the threshold (0 to 22 of 49 152, the brighter decode crossing 0.3), so
  the flags line up pixel for pixel. `tone` also throws if the two readbacks differ in size, and `samples(clipped:)`
  ignores a mask of the wrong length. *Pool:* a pixel unflagged with a peak over 1 joins the pool and is held
  under `clipLine` (`clips`, `line`). `headroom` going negative takes the `key > headroom` branch. R14's "nearly
  all clipped" now counts flags, which is the same set when no mask is given. The mask comes from `neutralized`,
  not `baseline` (no Contrast or curve), which is the model's measuring basis as before. The check's
  `clippedBefore` remains `baseline`'s, as ruling 16 asks.
- **The case the engineer did not see.** The second measurement's values would render from the standard decode
  (Highlights ≥ 0 and Exposure ≥ 0). I saw it only under mutation C, never in the real code (45 dark and 14
  bright cases). R1 holds anyway, because the check renders each candidate over its own decode.
- **Ruling 17 in both callers.** Adjust tab: `autoTone`'s work returns nil, so `result` is nil, `measure` returns
  before `change`, `isMeasuring` is cleared, and there is no undo step. Grid: `try? adjuster.tone` nil leaves the
  photo out of `measured`. If none were measured there is no `changeAdjustments` and no step. Otherwise it is one
  step without it. Neither caller changed. They have one nil path and do not branch on why, so R14's checks (the
  loupe in the bundle, round 3) cover it. See C11 for their comments. The guide's paragraph matches ruling 17 and
  stays in the library-only region.
- **Swift 6.** `SharedDecode` is a non-`Sendable` `final class` holding `Decoded` (CIImage). It is made inside
  `tone(source:)`, used by that one synchronous call and dropped, all inside the callers' detached task. Nothing
  stores or sends it, and region isolation would reject an escape. `RenderedSource` stores a closure made escaping
  by `withoutActuallyEscaping` and is passed as `some ToneSource` by value, used only inside the block. The
  runtime check would trap if it escaped, and the seam tests pass. No `@unchecked Sendable` or
  `nonisolated(unsafe)` was added. No work moved to the main actor.
- **Cancellation.** `checkCancellation` runs at the start, before the second measurement's render (which makes the
  extended decode), and before every verification render (which makes any decode it needs lazily, after the
  check). The `before` render of a photo with Contrast or a curve still follows the measuring render with no
  check between them. That is unchanged since ce4e4cc, one 256 px render over a decode already made, so it is not
  a finding. The callers' cancellation is unchanged (third pass).
- **Cost.** Measured by the engineer: on a system raw whose values recover, the press costs one more draft decode
  and one more measuring render (6000 × 4000 synthetic DNG: 102 to 105 ms becomes 175 to 184 ms). Everything else
  costs the same. That is acceptable off the main actor, with Stop.
- **Determinism.** The new file tests write a computed mosaic (the same bytes every run) and render once per
  stack on one GPU, in a serialized suite, with no clock, shared state or waits. The bit-identical assertions
  compare two decodes with the same settings on one context, of a Bayer DNG, not a linear one
  (`LinearRawDecode`'s run-to-run caveat does not apply). I accept that structural argument. The evidence is my
  30 of 30 runs of the suite, which rule out a flake rate above about 10 % at 95 %, and the engineer's 20 of 20.
  The thinnest margin is 137 against 245.
- **Out of scope here:** #346 (any negative Light value turns on the extended decode). It explains why `pattern`
  gets Exposure −0.05 and still newly clips 23 pixels. Auto now renders over whatever that rule decides.

New findings, fourth pass:

| # | Severity | Where | Finding | Failure | Rule |
| --- | --- | --- | --- | --- | --- |
| C11 | Nit | `Sources/PhotoApp/Model/AdjustmentEditor.swift:2205`, `Sources/PhotoApp/Model/BatchActions.swift:121` | The callers' comments on the nil path still say only "nothing to measure (almost all black or clipped)". Since ruling 17 nil also means "no values pass the check". | A reader of either caller misses ruling 17's case. Behavior is correct. | Accuracy of comments (`AutoAdjuster.tone`'s doc is already right) |

Risk area: yes. f089b00 changes the decode path Auto Tone reads (`SharedDecode`, `Decoder.decodesAlike`; read-only,
no change to how any stack renders, no pipeline version or golden touched) and runs inside the existing
off-main-actor measurement. It adds no parser, subprocess, file writing, network, migration or edit-stack format.
`/security-review` is not needed.

### Fifth pass (2026-12-04)

Reviewed d8a37b0 only (6c6344c..d8a37b0). `swift build` clean. C11: **Fixed** in d8a37b0. Both nil-path comments
(`AdjustmentEditor.autoTone`, the grid's batch in `BatchActions`) now name R14 and ruling 17. The commit changes only
those two comments and `status.md`; no code, test or behavior change. No new findings; no open findings remain.

### Sixth pass (2026-12-04)

Reviewed 9ca84b4 only (afbf358..9ca84b4), the fix for QA's Q1 and Q2. `swift build` clean; `swift test --filter
"AutoTone|Auto Tone|Auto adjustments"`: 53 tests in 4 suites passed; the CI toolchain build
(`DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path
.build-xcode26.3`) completed, exit 0. The mutations below ran in a throwaway worktree under the scratchpad, since
removed; nothing under `Sources/` or `Tests/` was edited here.

- **Q1, rounding.** Every path that writes Exposure now ends in `n / 20`: the model's `rounded(key)` and
  `roundedDown(headroom)`, the bisection's `roundedDown(largest(...))`, the ±4 clamp (exact), and the check's
  pull-back (`backedOff`, through `Self.rounded`, -0 folded to 0). `apply(to:)` stores it unchanged. Over all 161
  steps from -4 to +4, `n / 20` equals `Double(String(format: "%.2f", n / 20))` (0 of 161 differ), so it is the
  value a person types; `roundedDown` of an exact step gives the step itself (the 1e-9 nudge still covers the one-ulp
  error in `ev * 20`). It is also what develop's Auto wrote (`AutoAdjust`: `(ev * 20).rounded() / 20`). R9 is
  untouched: the measurement resets the Light values before measuring, so the stored double never feeds back.
- **Tests can fail.** With the old `n × 0.05` rounding restored, `exposureStepsAreDecimals` fails with 301 issues
  and `plainSliderValues` with 6 (value and render hash), as `status.md` says. With `keyFraction` 1.0, `keepsTheKey`
  fails with 3 issues (lines 168, 169, 172); with 0.5 it passes. Determinism: structural; the scenes are seeded
  and the measurement is pure arithmetic, with no shared state, timing or pool order.
- **No render change.** The commit touches `AutoTone.swift`'s two rounding functions (made internal for the test),
  the tests and `status.md`; no renderer file, golden or pipeline version (`plainSliderValues` still pins 13).

| # | Severity | Where | Finding | Failure | Rule |
| --- | --- | --- | --- | --- | --- |
| C12 | Nit | `Sources/PhotoCore/Edits/AutoTone.swift:482`; `status.md` Round 6, Q1 | The comment says Auto writes Exposure "as the slider writes it", and `status.md` says "as the old Auto and the slider write it". Only typing gives `n / 20`. Dragging the slider snaps with `(value / step).rounded() * step` (`AdjustControls.swift:309`), which is `n × 0.05`, and the field's ↑/↓ add 0.05 to the shown decimal. | Exposure dragged to +2.30 is stored as 2.3000000000000003; Auto's +2.30 is 2.3. The displayed values are the same, the render hashes differ. Over -4 … +4, a drag differs from Auto on 60 of the 161 steps and ↑/↓ on 54. Develop's Auto already differed from a drag in the same way, so this commit adds no gap; its claim is just wrong. AC5 holds for typed values, which is what the tests check. | Correctness (accurate comments); AC5 |

C12 asks for the comment and `status.md` to say "the value typed" (or "the decimal the field shows"). The slider's own
snapping is outside this branch: it is proposed as a follow-up issue (a bug): "Exposure slider drag and arrow keys
store n × 0.05, not the decimal shown". Body: `SliderRow.sliderValue` snaps with `(value / step).rounded() * step`
and the field's ↑/↓ add `keyIncrement`, so a dragged +2.30 is 2.3000000000000003. That gives another render hash
(another preview cache entry) than the same value typed or written by Auto Tone. Round by the steps per unit
instead, as `AutoTone.rounded` does.

Q1 and Q2 are fixed in 9ca84b4. Open: C12 (Nit, comment only). No Blockers or Should fixes.

### Seventh pass (2026-12-04)

Reviewed 2547a05 only (2a5d075..2547a05). `swift build` clean. C12: **Fixed** in 2547a05. The comment on
`AutoTone.rounded` now says Exposure is written "as the value typed", and `status.md`'s Round 6 Q1 row says "as the old
Auto wrote it and as the value typed is stored", noting that a slider drag stores `n × 0.05` (filed as #347). A Round 6
note records the fix, and the slider's snapping is listed under follow-ups as #347. Neither file still says the slider
writes `n / 20`. The commit changes one comment line in `AutoTone.swift` and `status.md` only; no code, test or behavior
change. No new findings; no open findings remain.

### Eighth pass (2026-12-04)

Reviewed 9647294 only (c4c7a51..9647294; 5d84cc7 is `qa.md`, and 47a930d, landed during the review, is `status.md`
only). Ruling 18 (R5 addition, AC15), the owner's sign-off finding O1. `swift build` clean; `swift test --filter
"AutoTone|Auto Tone|ToneTable|LocalTone"`: 63 tests in 5 suites passed; `swift test --filter
"HelpBook|Guide|GoldenTests|AdjustmentRenderer"`: 45 tests in 4 suites passed; the CI toolchain build
(`DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path
.build-xcode26.3`): Build complete, exit 0 (already built from these sources). The mutations below ran in a throwaway
worktree under the scratchpad, since removed; nothing under `Sources/` or `Tests/` was edited here.

- **Derived from the renderer, not tuned.** `shadowsLift(low:)` wants `keyFraction × log2(shadowLine / low)` stops (the
  existing 0.5 and 0.045, no new constant) and divides by `LocalToneCurve(shadows: 1, recovery: 0).stops(luminance:
  low)`. With recovery 0, `stops` is `shadows × 3 × tanh(…)`, exactly linear in the slider, and the renderer builds the
  same curve from the slider (`AdjustmentRenderer.swift:131`, `shadows / 100`) and reads it after Exposure, as
  `low × exp2(exposure)` does here. The renderer reads the smoothed luminance where this reads the pixel's own; on a
  shade area they agree, and `status.md`'s real-file table (1.03 stops rendered against 1.05 wanted, 0.69 against 0.72)
  shows the gap is small. With negative Highlights the renderer's recovery term also darkens `low` slightly (about 0.009
  stops at -68, under one slider step's effect there), which the rule ignores; immaterial.
- **Spillover fully removed.** `key` no longer enters Shadows anywhere: `shadows(for:)` is `shadowsLift` of the tone
  after Exposure, and `shadowsLift` reads nothing else. The exposure search, the Highlights and Whites search and the
  saturated-top back-off still call `shadows(for:)`, so they see the new, smaller values; the back-off
  (`largest(in: 0...tone.shadows)`) only lowers it further.
- **Whole numbers, 0 at the line, the cutoff.** `.rounded()` of a value capped at 100, so whole; 0 for `low` at or above
  the line (`wanted ≤ 0`) and for `low ≤ 0`; 0 when the lift wanted is 0.05 stops or less (see Q7).
- **Tests can fail (mutation, AutoToneTests).** M1, the old rule restored: (a) ×4, (b), (d) and the wide-range test fail,
  13 issues, as `status.md` says; (c) passes, as expected. M2, no halving and no spillover: the same four fail. M3,
  halving kept but spillover put back (`max(half, key - exposure)`): only (b) fails, so (b) alone pins "no spillover",
  and does. M5, the tone read before Exposure (`shadowsLift(low: low)`): (b), (d) and the wide-range test fail. M4, the
  cutoff removed: everything passes (Q7). The tests derive their expectations from `LocalToneCurve.stops` and never call
  `shadowsLift`, so they are not the code checking itself. Determinism: structural, and I agree with `status.md`: pure
  arithmetic over constant lists and fixed-seed scenes, no render, clock, shared state or pool order.
- **The real-render check and R9.** Shadows is computed at the model's Exposure; `backedOff` moves only Exposure,
  Highlights and Whites, which is what R15 and AC14 require ("the pull-back changes only Exposure, Highlights and
  Whites"). When the check pulls Exposure back, the 10th-percentile tone after the final Exposure is further from the
  line than the one Shadows was computed for, so Shadows is a little under R5's half-way value (engine bay: 38 written,
  40 at the final +1.35). The error is always towards less lift, so it cannot create clipping or flatness, and it does
  not affect R9: both presses measure the same baseline, propose the same values and pull back the same way
  (`idempotentAfterPullingBack` passes; `status.md` shows the same hash on second presses in the bundle). Recomputing
  Shadows after the pull-back would contradict R15 and would let held-back Exposure raise Shadows, the effect ruling 18
  removes. Not a finding; Q6 asks the product manager to make R5 say which Exposure it means.
- **Guide.** The sentence is accurate ("lifts what is too dark only part of the way, so deep shade still looks like
  shade") and promises no number. No string, render, pipeline, golden or stored-format change.

| # | Severity | Where | Finding | Failure | Rule |
| --- | --- | --- | --- | --- | --- |
| C13 | Nit | `docs/USER_GUIDE.md:590` | The edited paragraph leaves one line at 133 characters ("dark photo, and it tries to hold … on a small copy of the photo with all your other"), where the rest of the guide wraps at about 80. | None in the built book (Markdown joins the lines); the source is just harder to diff. Re-wrap the paragraph. | Surrounding style |

**Questions (product manager).**

- **Q6.** R5 says Shadows lifts "the 10th-percentile tone, after the Exposure Auto chose". When the real-render check
  pulls Exposure back (R15), the code uses the model's Exposure, before the check, and leaves Shadows as it was, because
  R15 and AC14 let the check change only Exposure, Highlights and Whites. Shadows then comes out a little under half way
  (engine bay: 38, against 40 at the final Exposure). Should R5 say "the Exposure the model proposes, before the check"?
  The code needs no change if so.
- **Q7.** `shadowsLift` gives 0 when the lift wanted is 0.05 stops or less, that is when the 10th percentile is within
  0.1 stops under the line. R5 states no such floor; there R5 would give Shadows 2 to 4 (0.05 stops under: 2.2; 0.1
  under: 4.2). It mirrors R13's floor for Blacks (0.05 EV, A5: "the smallest change Auto treats as worth making"), and
  the old Shadows rule had one too. No test pins it (M4 passes). Should R5 name the floor, or should it go?

Verdict for this commit: ready for QA. No Blocker or Should fix; C13 is a Nit, and Q6 and Q7 are wording for the PRD
that need no code change if ruled as built.

### Ninth pass (2026-12-04)

Reviewed d7d6c3f only (56bdb00..d7d6c3f; 56bdb00 is this file). C13 and the tests for rulings 19 and 20 (AC15 (e),
(f); Q6 and Q7 above). `swift build` clean; `swift test --filter "AutoTone|Auto Tone|HelpBook|Guide"`: 89 tests in 6
suites passed (Auto Tone, Auto Tone on files, on a raw's decodes, verification, Help Book converter). Mutations ran
in a throwaway worktree under the scratchpad, since removed; nothing under `Sources/` or `Tests/` was edited here.

- **Scope.** Only `Tests/PhotoCoreTests/AutoToneTests.swift`, `AutoToneVerificationTests.swift`, `docs/USER_GUIDE.md`
  and `status.md` changed; nothing under `Sources/`, `Scripts/` or `Package.swift`.
- **C13: Fixed.** The paragraph is re-wrapped; `git diff --word-diff=porcelain` shows no word changed, only a line
  break, so the built book is the same text (Markdown joins the lines). The Help Book suites pass.
- **AC15 (e), `shadowsFloor`.** Matches (e): Exposure 0 is asserted, the 10th percentile is checked to sit
  `distance` stops under the line, D = 0 (on the line), 0.05, 0.09 and 0.1 give Shadows 0 and 0.11 and 0.15 give some;
  for D > 0 under the floor it also shows the half-way rule alone would lift (so a 0 is the floor, not the rounding).
  Mutation M6, the floor removed (`guard wanted > 0`): fails with 3 issues, at 0.05, 0.09 and 0.1, as `status.md`
  says.
- **AC15 (f), `shadowsAtTheModelsExposure`.** Matches (f): the check lowers Exposure (asserted), the model's
  Shadows is above 0, the checked Shadows equals it, the model's value is `shadowsLift` at the model's Exposure and
  the value at the checked Exposure differs (so the equality is not a rounding coincidence). Mutation M7, Shadows
  recomputed after `verified` in `AutoAdjuster.tone` (from the measuring render's included 10th percentile at the
  returned Exposure, whenever it differs from the proposed one): fails at `checked.tone.shadows == model.tone.shadows`
  (and also `saturationAndVibrance` at Saturation 100 over blue, where the larger Shadows pushes clipping past the
  tolerance, the reason R15 keeps Shadows out of the pull-back).
- **Determinism.** Structural, and I agree with `status.md`: (e) is arithmetic over constant arrays; (f) is single
  renders of a fixed synthetic image on one GPU in a serialized suite, no clock, shared state or pool order, and its
  inequality has a margin of 2 slider steps (36 against 38). One caveat on (e), C14.

| # | Severity | Where | Finding | Failure | Rule |
| --- | --- | --- | --- | --- | --- |
| C14 | Nit | `Tests/PhotoCoreTests/AutoToneTests.swift:393` | The D = 0.1 case sits on the floor to one ulp: `0.5 × log2(shadowLine / (shadowLine / exp2(0.1)))` is 0.049999999999999975 here, 2.8e-17 under `exposureStep`. It passes because `exp2`/`log2` round down on this Mac's libm, and it cannot tell `>` from `>=` (a mutation to `wanted >= exposureStep` also passes). | Deterministic on one libm, but a system whose `exp2` or `log2` differs by an ulp (CI's macOS 26, a later macOS) gives 0.05000000000000001, Shadows 2, and the case fails though the code is right. Use a case clearly inside the floor (say 0.0999, wanted 0.04995) instead of 0.1, or keep 0.1 and say in the comment that whether exactly 0.05 counts can't be pinned in binary floating point. | Test determinism (`docs/WORKFLOW.md`) |

Verdict for this commit: ready for QA. C13 is fixed and both rulings are pinned by tests that fail under their
mutations. C14 is a Nit (a boundary case that holds by one ulp); no Blocker or Should fix.

### Tenth pass (2026-12-04)

Reviewed bdb5472 only (efc6ed6..bdb5472; efc6ed6 is this file). `swift build` clean; `swift test --filter
"AutoToneTests|AutoToneVerificationTests|AutoToneRawDecodeTests|AutoToneFileTests"`: 60 tests in 4 suites passed.

- **Scope.** Only `Tests/PhotoCoreTests/AutoToneTests.swift` (`shadowsFloor`'s arguments and a three-line comment)
  and `status.md` changed; nothing under `Sources/`, `Scripts/` or `Package.swift`.
- **C14: Fixed (bdb5472).** The inside-the-floor case is 0.0999 stop instead of 0.1; the comment says why exactly
  0.1 is not tested. The lift wanted there is 0.04995 (0.049950000000000015 in binary64), 5e-5 under `exposureStep`,
  about 7 × 10¹² ulps of 0.05 rather than one, so no libm difference can move it across the floor. 0.11 (wanted
  0.055) stays the case beyond it. The test no longer pins `>` against `>=` at exactly 0.05, which is what C14
  asked for: binary floating point cannot.
- **Mutation.** The floor removed (`guard wanted > 0`) in a throwaway worktree at bdb5472 under the scratchpad,
  since removed: the `Auto Tone` suite fails with 3 issues (the three cases under the line and inside the floor,
  0.05, 0.09 and 0.0999), as in the ninth pass's M6.
- **Determinism.** Structural: constant arrays and arithmetic, no shared state, timing or pool order; the one
  boundary case that depended on an ulp is gone.

Verdict for this commit: ready for QA. No open findings (C1 to C14 closed); nothing new.
