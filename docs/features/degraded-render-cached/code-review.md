# Degraded renders cached as correct: code review

Owner: code-reviewer. Date: 2026-12-20. Step 4 of `docs/WORKFLOW.md`.
Reviewed: `bug/degraded-render-cached`, `91c51e9b..4829c235` (six commits).
Build and tests: `swift build --build-tests` clean, 0 warnings; full `swift test`
passed (PhotoCoreTests 2166 tests in 273 suites, 1 known issue (#346), 123.4 s;
PhotoAppTests 86 tests in 15 suites, 9.3 s). No video suite hung.

## Verdict

Ready for QA once C1 is fixed. The fix does what the Bug section and the
owner's rulings ask, and its tests do fail without it. One ordering slip can
still put a degraded render into the cache: the check runs after the graph is
built, not before (C1). C2 is a Nit.

## Findings

| # | Severity | Where | Finding | Failure | Rule |
|---|---|---|---|---|---|
| C1 | Should fix | `Sources/PhotoCore/Preview/PreviewGenerator.swift:68-74`, `:233-243`, `:260-270`; `Sources/PhotoCore/Edits/LiveRenderSession.swift:322-393`; `Sources/PhotoCore/Edits/SharpeningMapRefiner.swift:181-208` | Degradations are worked out **after** `renderer.apply` (or `render`) has built the graph, and after the HDR, live-frame and refiner renders have run. The look-up table step reads the store when the graph is built (`beforeSharpening`, `AdjustmentRenderer.swift:311`), and the check reads it again later (`missingLookTable`, `:94`). `LookTableStore.cube(for:)` does not remember a miss, so the two reads can disagree. | A grid or loupe render of a photo whose table is missing is building its graph when the person imports the table again (`importFile` writes the file, then fills `cubes`). `apply` gets nil and leaves the table out; `degradations` then finds the cube and reports `[]`. `PreviewService.generate` stores that JPEG under the key, and the photo shows without its table until its stack changes or the cache is cleared, which is the bug this branch fixes. The same race lets an export write a file without the table and report success (`ExportRenderer.pictures`), and lets the editor hand such a frame to the memory cache. The window between the two reads is short in `rendering` and lasts a whole render in `hdrRendition`, `gainMapHDRImage`, `LiveRenderSession.render` and `SharpeningMapRefiner.renderWhole`. **Fix:** in all five places, read the degradations before the graph is built. In the other order, a race can only flag a render that turned out complete: it is shown and not cached, and the next request caches it. Confirmed by reading the code (the call order, and `cube(for:)` keeping only hits); no test was written for it. | Issue #397's Expected: "a degraded render is never written to the preview cache" |
| C2 | Nit | `Sources/PhotoCore/Edits/SharpeningMapRefiner.swift:162` (`mapFrame`), read at `Sources/PhotoApp/Model/AdjustmentEditor.swift:1040-1043` | The refiner's full-resolution sharpening-map frames, from `render` and `renderFromKeptInput`, are built with no `degradations`. `show(_:)` updates `missingLookTableName` from every frame whose table identifier matches, map frames included. | Photo with a missing table: the person holds the Sharpening map at 100% (the refiner's frame). `show` sees `degradations == []` and clears the caption. It comes back with the next photo frame. **Fix:** pass `entering`'s degradations into `mapFrame`, or update the name only from `.photo` frames. | — |

## Questions

None for the designer or product manager beyond the engineer's own two
Requirements issues (publishing fails the same photos; `photocli render` of a
file without `--library-root` now refuses a stack that uses a look-up table).
Both readings look sound to me, and the code does what `status.md` says.

## Checked and fine

- **Does the check match the render, step by step** (C1 aside, which is about
  timing only):
  - Look-up table: the same `identifier`, `intensity > 0` and `cube == nil`
    test on `effective`. A nil store is reported missing and also skipped by
    the render, so they agree (`photocli render` of a file with no library).
  - Lens corrections: the same `LensCorrectionPlan(adjustments, lens:
    context.lens).isIdentity` and `LensKernels.isAvailable` as
    `lensCorrected`, debug switch included. Camera-matte and gain-map
    geometry (`lensGeometry`) need only the warp, which is a subset.
  - Color Alignment and Color Fringes: `compiles` ignores the debug switch,
    and so does `align`/`fringeStep` (both call `LensKernels.kernel`).
  - Spots: no spot at opacity > 0 renders nothing either way. A spot of size
    0 is flagged though the render would skip it: a harmless false positive,
    and only when the kernels fail.
  - Effective values, so groups turned off and intensity 0 count as nothing.
  - `isDefault` guards both sides.
  - Masks' local adjustments use no LUT or lens or spot kernels.
  - Live stage caching: the LUT is downstream, never in a cached stage. The
    spot and lens kernels are in the upstream stage, but their availability
    doesn't change within a process.
  - A `CIKernel.apply` returning nil (the `guard let pass/fixed` paths) is a
    fault in our own arguments, the same on every run, not a runtime
    condition. Not reported, and nothing could detect it before the render.
- **Every path into the caches:**
  - Disk tiers, and the thumbnail written from the preview-tier decode: the
    whole `encoded` map is skipped.
  - Session-only (ML) entries: also skipped.
  - Memory, at each tier: `loadCached` is reached only after a store.
  - 1:1 (`keeps`), HDR and gain-map HDR (`keeps`).
  - The editor hand-over: `seedPreviewIfRendered` gates both
    `insertIntoMemory` and `insertGainMapHDRIntoMemory`.
  - Prefetch (grid, loupe, comparison) goes through
    `image(for:)`/`hdrImage`.
  - `FolderImportModel.prepare` goes through `generate`.
  - There are no other writers: I grepped `cache.store`, `memory.insert`,
    `insertFullResolution` and `insertIntoMemory`.
- **Damaged cache file:**
  - The cache's `store` is atomic, so a reader never sees a partial file.
  - It is regenerated once. A second failure throws `decodeFailed`, with no
    loop.
  - The `loadLane` and `generateLane` keys coalesce concurrent requests for
    the same key and bucket.
  - A missing file (cache cleared underneath) now regenerates instead of
    failing.
  - `remove` also drops the session-only entry.
- **Not caching:**
  - The cost is a render per request, with no retry loop and no work on the
    main actor.
  - After a commit on a degraded photo the loupe keeps the live frame on
    screen until the uncached rendition arrives
    (`LoupeView.showLiveFrame` → `show(index:)`, "the old rendition stays").
    There is no flash and no spinner.
- **Export:**
  - `pictures` throws before any encode, so nothing is written and no
    `.partial` is left (tested).
  - Names are decided by `ExportJob` before rendering and are unaffected.
  - Other photos go on (tested end to end through `photocli export`).
  - The demosaic fallback is exported and logged (tested).
- **Publishing:** both `PublishJob` and `PhotoLibraryPublishJob` render through
  `PublishRendering.render`, which maps the two cases to
  `PublishItemFailure`. That type is not persisted, so the counts come from
  `.failed` as before. Every renderer that publishes or exports gets the
  library's generator (`library.previews.generator`); the default
  `ExportRenderer()` calls in `ExportSettingsEditor`/`PublishModel` only list
  items.
- **`photocli`:** `render` throws `notRenderedAsEdited` before any write;
  `export`'s `failures[].reason` keeps the `String(describing:)` contract.
- **Test seams:**
  - `LensKernels.injectedFailure` and `SpotKernels.injectedFailure` are
    internal `@TaskLocal` values, false by default. They are reachable only
    from `@testable` tests.
  - `PreviewService`'s lanes run in `Task.detached` (`WorkLane.swift:122`),
    so a task-local can't reach them, as with `GPUDemosaic.injectedFault`.
  - An injected failure never touches `compiled`, so it can't poison the
    compile for the process.
- **Demosaic fallback:** `gpuDemosaicFailed` is set only in the
  `GPUDemosaic.Failure` catch, never for `.unsupported` or the switch
  (tested).
- **Project rules:**
  - No pipeline version bump is needed, and the goldens pass unchanged: the
    render graph is untouched, and the check is beside it.
  - No migration and no `Sources/CLibRaw`, `Package.swift`, `SCOPE.md` or
    `README.md` change.
  - The seven new strings are in `Localizable.xcstrings` with comments and no
    product name; `LocalizationTests` and `BrandingTests` passed in the full
    run.
  - The old triangle's main-actor `contains` file check is gone.
  - No SwiftUI `ScrollView`.
  - The debug-script query reads state only, with no undo group needed.
  - `USER_GUIDE.md`'s three paragraphs match the behavior.
- **Tests fail without the fix:** shown by a failing run, not argued. I
  reverted four pieces in place:
  1. the no-store branch in `generate`;
  2. the `decodeFailed` catch in `image(for:)`;
  3. the `blockingExport` throw in `ExportRenderer`;
  4. the gate in `seedPreviewIfRendered`.

  With those reverted, `swift test --filter
  "DegradedRenderTests|MissingLookTableEditorTests"` gave:
  - 6 of 9 core tests failed (20 issues), among them "missing table cached
    nowhere" (4), "degraded rendition … renders again" (both arguments, 8),
    "cached file … made again" (`decodeFailed`), both export tests (4 + 3);
  - the app test failed at its memory-cache check (1 issue).

  Afterwards I restored the files (`git checkout --`) and confirmed the tree
  is clean.
- **Determinism:** I agree with `status.md`'s structural argument:
  - every test has its own folder, library, cache and service;
  - the seams are task-local and don't reach detached lanes;
  - the scripted renderer counts its own calls;
  - the app test waits on observed state.

  Measured: the two suites passed 10 of 10 consecutive runs after a rebuild.
  That bounds a flake rate above about 26% (95%), nothing finer. The fallback
  test's 63 s in the full run is load: many suites ran 60 s or more there.

## Not filed

- **What is not tested:**
  - the publish failure branches (`PublishRendering`, `PublishText`);
  - the export and publish Activity strings;
  - the HDR and gain-map HDR `keeps` paths;
  - C1's race.

  The publish mapping is two catch clauses, the same shape as the tested
  export path.
- `GPUDemosaic.Failure.compile`/`.noDevice` would fail on every decode, so on
  such a Mac no LibRaw raw would ever be cached. That is ruling 2 as given,
  and the kernels compile on every supported Mac.
- A request at another bucket for the same damaged file can delete the file
  another request just regenerated. The second waiter then gets one
  `decodeFailed`, and the next request heals it. This needs a damaged file
  and two concurrent buckets of one key.
- `LensKernels.injectedFailure`'s doc comment says "nil in normal use" of a
  `Bool` (false).
- `GuidedMaskFilter`'s silent fallback: the engineer's own Not filed, and I
  agree.

## Follow-up

(Second pass: each finding Fixed, Not fixed or Withdrawn, with the commit.)
