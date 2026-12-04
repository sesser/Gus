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

(For the second pass.)
