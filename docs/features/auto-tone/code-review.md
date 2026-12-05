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
