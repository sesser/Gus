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
See Second pass below.

## Second pass

Owner: code-reviewer. Date: 2026-12-20.
Reviewed: `dbd8f471..6f78afe4` (`3aced07c`, `cf54a06d`, `b7835bdc`,
`9c0cb722`, `6f78afe4`), and the whole diff `origin/develop..6f78afe4` read
once more. Build and tests at `6f78afe4`: full `swift test` passed
(PhotoCoreTests 2169 tests in 273 suites, 1 known issue (#346), 123.1 s;
PhotoAppTests 90 tests in 16 suites, 9.2 s; 0 warnings in the log; no video
suite hung, so #376 did not show). The Xcode 26.3 test build
(`--scratch-path .build-xcode26.3`) completed with 0 warnings. That build
was incremental and compiled nothing, because the engineer had already built
that scratch path at this source.

### Verdict

Ready for QA. C1, C2 and D1 are fixed, and each new test fails with its fix
reverted. One Nit (C3): the engineer may fix it or drop it.

### First-pass findings and D1

| # | Result | Commit | How confirmed |
|---|---|---|---|
| C1 | Fixed | `3aced07c` | **Read order.** The degradations are now read before `renderer.apply` / `render` in `rendering`, `hdrRendition`, `gainMapHDRImage`, `LiveRenderSession.render` and `SharpeningMapRefiner.renderWhole`. Every export, publish, `photocli render`, `cgRendition` and disk-tier render goes through `rendering`. `ExportRenderer.pictures` is the only export render path (`ExportRenderer.swift:84`). **The engineer's claim holds against the store's code.** `LookTableStore.cubes` is only ever added to (`importFile`, `cube(for:)`). Nothing evicts or clears it. A hit read first is therefore the same cube the graph gets. **One store per call.** The check and the graph go through the same `renderer`, so they use the same store instance. That is true even in `photocli`, where `CommandContext.lookTables` makes a new store on each access (`CommandRegistry.swift:281`): it is read once, into the `AdjustmentRenderer`. **Transient failure on the first read.** The miss isn't remembered. If the second read then succeeds, a complete picture is flagged: it is shown, not kept, and the next request keeps it. **First read served from memory after the file was deleted.** The graph uses the same memory hit. The picture is the table's content, so keeping it is right; the file is reported missing on the next launch. **Other readers of the table.** `beforeSharpening` is the only render-path reader (`AdjustmentRenderer.swift:311`; `:94` is the check). Masks' local adjustments use none. The live session never caches the table in a stage: `staged` clears `lookTable` from the upstream key's values, so it is applied downstream on every frame. Region frames (`LiveRegionRenderer`), preset hover previews and the browser's previews are never cached. Video looks are out of scope by ruling, and SCOPE's known limit stays. **Test.** `degradationsAreReadFirst` failed with the five files reverted to `dbd8f471` (6 issues). **`renderWhole` (untested), read by eye: right.** The decode comes first, then the check, then `fringeMap`/`render`, on the same `generator.renderer`. Its fringe-map frames carry a table degradation they don't draw, but `show` ignores non-photo frames and `seedPreviewIfRendered` needs `showsPhoto`, so this is harmless. |
| C2 | Fixed | `3aced07c` | `show(_:)` updates `missingLookTableName` only from `.photo` frames (`AdjustmentEditor.swift:1043`). `theSharpeningMapKeepsTheCaption` failed with `AdjustmentEditor.swift` reverted to `dbd8f471` (1 issue). |
| D1 | Fixed | `cf54a06d` | **Replacement content.** The bytes written are always the bytes hashed to make the file name (`identifier = sha256(data)`, `destination = fileURL(for: identifier)`). A transient read error (busy file, permissions, a volume hiccup) can therefore only rewrite the file with the content its name says. It can never put a good table's content anywhere else, or other content under its name. **Atomic.** The write is `Data.write(options: .atomic)`, a temporary file and a rename. A reader sees the old file or the new one, never a partial one. A failed write leaves the old file. **Two installs at once.** They write identical bytes, and the last rename wins. **No deletions.** The change deletes nothing, so the rule "removing a table never deletes a file" still holds. **Path.** It is the store's directory plus 64 hex characters plus `.cube`, so nothing is written outside `LUTs`. **Callers.** `importFile` and `LookTableImport.run` (off the main actor). `PresetFile.installTables`, from `PresetImport.run` (off the main actor). `cube(for:)` for built-ins. `LookTableLibraryModel.isAvailable` (main actor) calls `install` only when the file doesn't exist, so it never parses there. `installBuiltIns` keeps "exists, don't read". **Parse cost.** A re-import now also parses the copy already in the library, which is one more parse of a file at most 65³ entries. That copy is the library's own, written from data already parsed. `cube(for:)` already read such files whole before this branch, so there is no new exposure. **Test.** `importingAgainRepairsADamagedCopy` failed with `ColorCubes.swift` reverted (4 issues). |
| Untested in `PreviewService`: HDR and gain-map HDR `keeps` | Read by eye: right | — | `hdrImage(for:)` and the gain-map path insert into memory only `if keeps` (`PreviewService.swift:425-431`, `:493-499`). `keeps` is `degradations.isEmpty` from `hdrRendition` and `gainMapHDRImage`, which the C1 test shows carry the degradation. `rememberGainMapHeadroom` stores the map's file headroom and ceiling, which the render doesn't change. |
| Publish failure (untested in the first pass) | Tested now | `9c0cb722` | `publishFailsForAMissingTable` failed with the `blockingExport` throw in `ExportRenderer` disabled (3 issues). |

After each revert I restored the files with `git checkout`, and `git status`
showed no source or test change.

### Strings (DQ1, DQ2)

- The six export and publish keys, the two caption keys and `lens correction`
  in `Localizable.xcstrings` match `review.md`'s final strings character for
  character, and so do the Swift literals. The triangle is `.orange`.
- No code refers to a removed key. I grepped `Sources`, `Tests` and the guide
  for "so it is not applied", "can't be rendered on this Mac" and
  `AdjustText.title(step`: nothing.
- `LocalizationTests`, `BrandingTests` and `DegradedRenderTextTests` passed
  in the full run.

### New findings

| # | Severity | Where | Finding | Failure | Rule |
|---|---|---|---|---|---|
| C3 | Nit | `Sources/PhotoCore/Edits/ColorCubes.swift:349` | `install` decides whether to replace a copy by parsing it. Its name is the SHA-256 of what it should hold, so comparing the copy's hash with its name would be exact, and cheaper than a parse of up to 65³ entries. | A copy changed so that it still parses (a digit flipped; edited in place by another tool) renders a wrong look under the photo's key, is cached as correct, and importing the same file again leaves it as it is. `importingAgainRepairsADamagedCopy` pins this ("a copy that reads, though not byte for byte the file, is kept"). It is outside this bug: such a photo is not reported missing. Each re-import also parses every copy already present, one after another in `installTables`, after #203 made the checks concurrent. I did not time it. Confirmed by reading. | — |

### Re-read of the whole diff: checked and fine

- **Writers into the caches.** Every one sees the degradation:
  - `cache.store` sits behind `degradations.isEmpty` in `generate`;
  - `memory.insert` / `insertFullResolution` are behind `keeps`;
  - the editor's two hand-overs are behind `frame.degradations.isEmpty`;
  - the two `insert…IntoMemory` functions have no other callers (grepped).
- **Damaged cache file.** It is deleted once and regenerated once, and a
  second failure throws, so there is no loop. A transient read error costs
  one re-render, and the cache is disposable.
- **Export.** It throws before any encode, so no `.partial` file is left.
  This is unchanged since the first pass, and its test still passes.
- **No pipeline bump needed.** `AdjustmentRenderer`'s change only adds the
  check. `LensKernels` and `SpotKernels` read a `@TaskLocal` that is false by
  default. `LibRawDecoder` only sets a flag. No golden, `PreviewCacheKey`,
  migration, `Package.swift` or `Sources/CLibRaw` change is on the branch,
  and the goldens pass.
- **Test seams.** They are internal and task-local. `PreviewService`'s lanes
  are detached, so the seams can't reach a shipping render.

### Runs

| Command | Result |
|---|---|
| `perl -e 'alarm 1500; exec @ARGV' swift test` | passed: 2169 + 90 tests, 1 known issue (#346), 2 min 21 s wall |
| `DEVELOPER_DIR=/Applications/Xcode_26.3.app/… swift build --build-tests --scratch-path .build-xcode26.3` | Build complete, 0 warnings (incremental, nothing compiled) |
| C1, C2 and D1 reverted (five files at `dbd8f471`), `--filter "DegradedRenderTests\|MissingLookTableEditorTests"` | 3 tests failed: C1 test (6 issues), D1 test (4), C2 test (1) |
| `ExportRenderer`'s throw disabled, the publish test | failed (3 issues) |
| Rebuilt at `6f78afe4`, the three new suites, 10 times (`--skip-build`) | 10 of 10 passed |

**Determinism.**
- **Structural.** I agree with `status.md`. Each test has its own folder,
  store, cache and service. The table's arrival in the C1 test is driven by
  the renderer's own call order (a lock set in `apply`), not by timing.
- **Measured.** With the engineer's 10, there are 20 consecutive passes,
  which bounds a flake rate above about 14% (95%) and nothing finer.

### `/security-review`

Not needed for this pass. `install` now overwrites a file, but only inside
the library's `LUTs` folder, at a name derived from the SHA-256 of the bytes
written. It deletes nothing, takes no path from a file, and the `.cube`
parser is unchanged.

### Not filed

- **`hdrImage(for:)` remembers a standard-range result even when that render
  was degraded.** Its `nil` goes into `standardRange` whether or not the
  render left something out. It matters only if the missing table or step
  would have added headroom, and a table's output range makes that
  implausible.
- **A designer's recheck in this worktree.**
  `docs/features/degraded-render-cached/review.md` had an uncommitted
  "Recheck" section while I worked. I did not touch it.
