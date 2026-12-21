Issue: #397 · Complexity: Hard

# Degraded renders cached as correct: status

Owner: swift-macos-engineer. Bug fix (no PRD or design), audit item 5.
Branch `bug/degraded-render-cached`, cut from `develop` at `91c51e9b`.
Owner rulings of 2026-12-20 are on the issue and listed under the fix.

**Status: Done.** The first review pass is fixed (code review C1, C2;
design review DQ1, DQ2, D1 to D3), QA's Q1, the code review's third pass
(C4 to C6) and owner ruling 7 (thumbnails on screen redraw when a missing
table is imported); see the end of Review findings. Code review C3 (second
pass) was dropped by the owner. Next: code-reviewer on the commits from
`b74acb4c` on, then qa-tester to recheck Q1 with the grid and film strip.

States: Not started · In progress · Done · Blocked · Deferred.

## Bug

**Steps to reproduce** (any of the four):

1. Apply an imported look-up table to a photo, quit, delete the table's copy
   from the library's `LUTs` folder (or open the library on a Mac where the
   copy never arrived) and delete the preview cache. Open the photo: it shows
   without the table, and that rendition is cached under the photo's key.
   Import the table again: the cached rendition, without the table, is still
   shown, and stays until the cache is deleted. Exporting the photo writes it
   without the table and reports success.
2. A lens or spot step whose Core Image kernels don't compile (forced with
   `LensCorrectionDebug` or the new test seams): the photo renders without
   the step, is cached and exported as if correct.
3. A raw LibRaw decodes, whose GPU demosaic fails once: LibRaw's own demosaic
   makes the picture, which is cached under the same key as the GPU's, so
   the GPU result never replaces it.
4. A preview cache file that can't be decoded (truncated, damaged): the
   photo's preview fails with `decodeFailed` every time and the file is
   never removed.

**Expected** (issue #397): a degraded render is never stored as the result
for its key (disk or memory, nor handed over by the editor as the new edit's
preview); a cache file that can't be decoded is deleted and made again; the
person is told when a photo's look-up table is missing.

**Actual**: as in the steps.

**Root cause.** Cache keys are content hash + edit-stack render hash + tier +
pipeline version. They name the stack, not what the render could do with it:
whether the library holds the table, whether this Mac compiles the kernels,
whether this decode's GPU work succeeded. The render paths fell back
silently, so nothing downstream could tell a degraded rendition from a
correct one:

- `AdjustmentRenderer.beforeSharpening` applies the table only
  `if let cube = lookTables?.cube(for: identifier)`, and skips it otherwise;
- `LensRenderer` / `LensCorrectionRenderer` (`try? LensKernels.kernel(…)`,
  `LensKernels.isAvailable`) and `SpotRenderer.apply`
  (`try? SpotKernels.kernel(…)`) return their input when the kernels fail;
- `LibRawDecoder.decode` catches `GPUDemosaic.Failure` and returns LibRaw's
  own demosaic, distinguishable only by a log line and the `demosaic` reason;
- `PreviewService.prepare` stored whatever it rendered; `image(for:)` threw
  `decodeFailed` when the stored file didn't decode, and left the file.

**Tests that fail without the fix** (run with the fix's behavior reverted
and its new types and seams kept, so the tests compile; see Runs):
`DegradedRenderTests` "A photo whose look-up table is missing is shown but
cached nowhere, then cached once the table is back", "A degraded rendition
is shown, not cached, and the next request renders again" (both arguments),
"A cached file that can't be decoded is deleted and made again", "An export
of a photo whose table is missing fails…", "An export with a step whose
kernels fail…", and `MissingLookTableEditorTests`.

## The fix

**How "degraded" travels.** A new value type, `RenderDegradation`
(`Sources/PhotoCore/Edits/RenderDegradation.swift`):
`missingLookTable(identifier:name:)`, `kernelUnavailable(Step)` (Step:
`lensCorrections`, `colorAlignment`, `colorFringes`, `spots`) and
`demosaicFallback(reason:)`. `allowsExport` is true only for the demosaic
fallback (ruling 2).

- The renderer reports its own: `EditStackRenderer.degradations(for:context:)`
  (default `[]`); `AdjustmentRenderer` reads the effective values, the
  library's store and the kernels' availability, with the same tests the
  render steps make, read **before** the graph is built (code review C1:
  `PreviewGenerator.degradations(_:_:)` says why that order is safe). It
  is a check beside the lazy Core Image graph, not a
  side channel out of it: the graph is built in many static functions, and
  threading a recorder through them would have touched every step for no
  gain. Nothing in the render path changed, so no pixel of a correct render
  can have moved (no pipeline bump, no golden touched; the goldens pass).
- The decode reports the demosaic fallback: `LibRawDecoder.Output.gpuDemosaicFailed`
  is set only on the `GPUDemosaic.Failure` path, never for `.unsupported` or
  the debug switch, and `PreviewGenerator.Decoded.degradations` carries it.
- `PreviewGenerator.Rendering.degradations` joins the two; the 1:1, HDR and
  gain-map HDR paths return them too (`cgRendition`, `hdrRendition`, a fourth
  element of `gainMapHDRImage`'s result), and so do live frames
  (`LiveRenderSession.Frame.degradations`, and the refiner's whole-photo
  frames).

**What each caller does with it.**

- `PreviewService`: a rendition with any degradation is returned and kept
  nowhere: not on disk, not as a session-only entry, not in memory (the
  tiers, 1:1, HDR and gain-map HDR alike). The next request renders again,
  so a table imported again, or a GPU that works next time, shows. A cached
  file that doesn't decode is removed (file and session entry) and made
  again, once; a second failure throws `decodeFailed` as before.
- The editor never hands a degraded frame over as the new edit's preview
  (`seedPreviewIfRendered`); the loupe goes back to its renditions as
  before, which render it again, uncached.
- Export (ruling 1): `ExportRenderer` throws
  `notRenderedAsEdited(degradation)` before anything is encoded, so nothing
  is written; `ExportJob` lists it with reason `missingLookTable(name:)` or
  `kernelUnavailable(step:)` and goes on with the batch. The demosaic
  fallback is exported and logged ("exported with LibRaw's demosaic: …",
  category `export`), as ruling 2 says.
- Publishing renders through `ExportRenderer`, so a publish fails the same
  way, with its own sentences (see Requirements issues).
- `photocli render` refuses with the new code `notRenderedAsEdited` and
  writes nothing; its message names the table (and says a file rendered
  without `--library-root` reads no library). `photocli export` lists the
  photo under `failures` with `reason` `missingLookTable(name: "…")` or
  `kernelUnavailable(step: spots)` (the existing `String(describing:)`
  contract) and exports the rest.
- The inspector (ruling 3): `AdjustmentEditor.missingLookTableName` (on the
  visit, so it is observed and goes with the photo) is set from each photo
  frame (not a map: code review C2) of the photo's own table in `show(_:)`, so a hovered table's frame or an
  Intensity drag doesn't flicker it. The Look-Up Table group shows a caption
  under the Table menu naming the table. It replaces the triangle with a
  tooltip beside the menu, which tested for the file in the view body (file
  I/O on the main actor) and didn't notice an unreadable copy.

**What counts.** Only what the effective values would render: a table at
intensity 0 or a Look-Up Table group turned off is no degradation, nor is a
spot at opacity 0, nor a step turned off. A raw demosaiced by LibRaw because
its pattern isn't one the kernels take, or by the debug switch, is a stable
picture and is cached as before.

**Video.** Left out. A video's look renders through `VideoLookRenderer`,
not `PreviewGenerator.rendering`; covering it means a second check in the
poster path and a new video export failure with its own text, and the Look
section is a different view. That is growth past this change for a
convenience feature, so SCOPE's known limit for video looks stays as it is.

**Test seams** (no shipping behavior changes): `LensKernels.injectedFailure`
and `SpotKernels.injectedFailure`, task-local and false by default, as
`GPUDemosaic.injectedFault` is; `PreviewService.memoryCachedFullResolutionImage`
(internal, for tests); the debug script's `missingtable` query.

## Changes by file

- `Sources/PhotoCore/Edits/RenderDegradation.swift` (new): the type.
- `Edits/EditStackRenderer.swift`, `Edits/AdjustmentRenderer.swift`: the
  protocol requirement and `AdjustmentRenderer.degradations`.
- `Edits/Kernels/LensKernels.swift`, `Edits/Spots/SpotRenderer.swift`: the
  seams, `LensKernels.compiles`, `SpotKernels.isAvailable`.
- `Preview/LibRawDecoder.swift`: `Output.gpuDemosaicFailed`.
- `Preview/PreviewGenerator.swift`: degradations on `Decoded` and `Rendering`;
  `cgRendition`, `hdrRendition`; `encodedRendering` and `gainMapHDRImage`
  return them.
- `Preview/PreviewDiskCache.swift`: `decode(_:tier:…)` for a rendition held
  only in memory (shared with `loadImage`).
- `Preview/PreviewService.swift`: the no-store paths and the damaged-file
  path.
- `Edits/LiveRenderSession.swift`, `Edits/SharpeningMapRefiner.swift`: frames
  carry degradations.
- `Export/ExportRenderer.swift`, `Export/ExportJob.swift`,
  `Remote/PublishRun.swift`, `Remote/PublishJob.swift`: the export and
  publish failures.
- `Commands/CommandRegistry.swift`, `Commands/RenderCommands.swift`:
  `notRenderedAsEdited`.
- `Sources/PhotoApp/Model/AdjustmentEditor.swift`, `PhotoVisit.swift`,
  `Views/EffectsControls.swift`, `Model/LookTableLibraryModel.swift`
  (`LookTableText.missing`), `Views/AdjustControls.swift`
  (`AdjustText.title(_: RenderDegradation.Step)`), `Model/ExportModel.swift`,
  `Model/PublishText.swift`, `Model/DebugCheckCommands.swift`,
  `Model/DebugScript.swift`.
- `Sources/PhotoUI/Resources/Localizable.xcstrings`: seven strings.
- `docs/USER_GUIDE.md`: Look-up tables, Export, Scripting.
- Tests: `Tests/PhotoCoreTests/DegradedRenderTests.swift`,
  `Tests/PhotoAppTests/MissingLookTableEditorTests.swift`.

## Tests

`DegradedRenderTests` (PhotoCoreTests, 9 tests, 10 cases):

| Test | Checks | Failed without the fix |
|---|---|---|
| A table the library has no copy of is a degradation only when it would apply | intensity 0, group off, no store, table installed | n/a (new API) |
| A step whose kernels fail renders without it and is reported | spots, color alignment, color fringes (seams), lens corrections (`LensCorrectionDebug`), the step left out of the render, a step turned off | n/a (new API) |
| A photo whose look-up table is missing is shown but cached nowhere, then cached once the table is back | disk tiers, memory, 1:1 memory, `prepare`; with the table back the same key renders red and is kept | yes (5 issues: cached on disk and in memory; after the table came back the stale rendition without it was still served) |
| A degraded rendition is shown, not cached, and the next request renders again (kernel; demosaic fallback) | no store, a second render, then kept once clean | yes, both arguments |
| A cached file that can't be decoded is deleted and made again | | yes (`decodeFailed`) |
| A live frame of a photo whose table is missing says so | | n/a (new API) |
| A raw whose GPU demosaic failed is reported as degraded, LibRaw's chosen demosaic is not, and its export is written and logged | on a small Bayer DNG the system decoder gives no image for (skipped where it reads one, or without Metal) | passes either way: export going ahead is the old behavior; its not-caching is the row above |
| An export of a photo whose table is missing fails with its name, writes nothing, and the others are written | `photocli export` (the job end to end), `photocli render` by version and by file | yes (10 issues) |
| An export with a step whose kernels fail writes nothing and names the step | no file, no `.partial` left, the reason's text | yes |

`MissingLookTableEditorTests` (PhotoAppTests): the editor names the missing
table, does not hand the frame over (memory) and nothing is on disk; at
intensity 0 the state clears; with the table imported again it clears and
the frame becomes the preview. Without the fix it failed (8 issues; its
first wait runs into the 10-minute limit, since the state never appears).

**Determinism.** Structural: every test has its own temporary folder,
library, cache and service; the kernel and GPU faults are task-local, so
parallel suites never see them; the scripted renderer counts its own
renders, which `image(for:)` makes one at a time; the app test waits on
observed state, never on time; the log read polls with a bound, as
`fallbackLogged` does. Measured: both suites passed 10 of 10 consecutive
runs (bounds a flake rate above about 26% at 95%, nothing finer; the
structure is the argument).

## Runs

All on this Mac (macOS 27.3), Xcode at `/Applications/Xcode.app` unless
named, each bounded by `perl -e 'alarm …'`.

| When | Command | Result |
|---|---|---|
| Baseline (`91c51e9b`) | `swift build --build-tests` | clean, 0 warnings |
| Baseline | `swift test` | PhotoCoreTests 2157 tests in 272 suites passed, 1 known issue, 128.7 s; PhotoAppTests 85 in 14 suites passed, 8.9 s |
| With the fix (`58aeabeb`) | `swift test` | PhotoCoreTests 2166 in 273 suites passed, the same 1 known issue, 128.0 s; PhotoAppTests 86 in 15 suites passed, 8.8 s. Goldens unchanged and passing |
| Fix reverted, tests kept | `swift test --filter "DegradedRenderTests\|MissingLookTableEditorTests"` | 5 of 9 core tests failed (27 issues; the other four check new API or behavior that was already right); the app test failed (8 issues) |
| `873d94a0` | the two new suites, 10 times | 10 of 10 passed |
| Final | `swift test --filter "LocalizationTests\|BrandingTests\|DebugScriptCheckTests\|HelpBook"` | passed |
| CI toolchain | `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3` | **Build complete** (66.7 s); its only warnings are in `SmartAlbumTests.swift` and `VirtualCopiesTests.swift`, which this branch doesn't touch |
| Bundle | `Scripts/build-app.sh` | built (2 min 15 s) |

No video export suite hung (#376 did not show).

**Scripted checks** (a copy of the bundle with identifier
`….degradedtest`, a three-photo `photobench` library in the scratchpad,
every launch with `--library-root`, none activated):

1. Import a table (`lutimport`), apply it to IMG_00002 in the loupe:
   `expect preview yes`, `expect missingtable -`. Passed.
2. Delete the library's table copies and the preview cache, relaunch, open
   IMG_00002: `expect missingtable RedWash`, `expect preview no`; IMG_00001
   (no table): `missingtable -`, `preview yes`; back to IMG_00002:
   `preview no`. Passed.
3. Put the copies back, relaunch: `missingtable -`, `preview yes`. Passed.

## Strings and the caption (designer's wording, review DQ1, DQ2)

The caption sits under the Look-Up Table group's Table row, full width, in
`.caption` with secondary text and a leading orange
`exclamationmark.triangle` hidden from VoiceOver (the triangle of White
Balance's and machine learning's "Not applied" captions). It replaces the
triangle with a tooltip that sat beside the menu. All strings are in
`Localizable.xcstrings`, exactly as `review.md` gives them; the first pass's
seven keys, and the old tooltip's key, which nothing uses now, are removed.

- Inspector: "“%@” is missing from the library, so this photo is shown
  without it. Import it again, or choose another table." / "This table is
  missing from the library, so this photo is shown without it. Import it
  again, or choose another table."
- Activity, export: "%@: its look-up table “%@” is missing from the
  library. Import it again, or choose another table." / "%@: its look-up
  table is missing from the library. Import it again, or choose another
  table." / "%@: %@ could not be set up on this Mac. Turn it off to export
  the photo without it."
- Publish results: "not published: its look-up table “%@” is missing from
  the library. Import it again, or choose another table." / "not
  published: its look-up table is missing from the library. Import it
  again, or choose another table." / "not published: %@ could not be set up
  on this Mac. Turn it off to publish the photo without it."
- The step (`AdjustText.stepName`): "lens correction" (a new key) for
  Distortion and Lens Vignetting; Color Alignment, Color Fringes and Spots
  by their group titles.

## What to check in the bundled app

I can't see the UI. The designer's M1 to M7 in `review.md` are the list.
With a photo whose table copy is gone (steps 1 and 2 above): the caption
under the Table menu, orange triangle, wrapping at the inspector's narrowest
width; gone at Intensity 0, with the group turned off, with None or another
table, and after the table is imported again (also after damaging the copy
and importing again: D1); still there while the sharpening map is held at
100% (C2); the Activity line of an export that includes the photo. With
the table imported again while the grid or the loupe with its film strip is
on screen, the photo's thumbnail turns to the look with no scroll, and no
thumbnail blinks blank while it does.

## Design questions

None open. DQ1 and DQ2 are answered in `review.md` and applied as written.

## Requirements issues

None open. The owner confirmed all three on 2026-12-20, on the issue:
publishing fails the same photos as export; `photocli render` of a file
without `--library-root` refuses a stack that uses a look-up table;
re-rendering a degraded photo each time it is shown is a known limit.

## Known limits (accepted by the owner 2026-12-20, for SCOPE)

- A degraded rendition is made again every time it is asked for: the grid
  and film strip re-render such a photo whenever its cell comes back into
  view, and the loupe's neighbor prefetch renders it once more on arrival.
  Fine for the rare case; a library where hundreds of photos use a missing
  table pays for it on every scroll until the table is imported again.
- Live frames of the photo are shown as before (with the step left out);
  only the 100% region frames don't carry degradations, and they are never
  cached.
- The side-by-side comparison's panes are not drawn again when a missing
  table is imported (accepted by the owner 2026-12-21): they keep the
  picture without it until the comparison is left or the photo changes.
  Nothing wrong is cached.

## Left out, and why

- Video looks (above).
- Detection masks' edge refinement (`GuidedMaskFilter`) falls back to the
  unrefined mask when its kernels fail, silently: the same class of fault,
  not one of the four named, and its renditions are cached. Not filed: no
  report of it ever happening (the kernels compile on every supported Mac).
- `EmbeddedLensCorrection` (a Fujifilm RAF's camera corrections in LibRaw's
  decode) already records a failed kernel as "not corrected", which the lens
  state shows.
- Preset hover thumbnails (`PresetPreviewModel`) and Auto Tone's measuring
  renders are not the preview cache and are untouched.
- Design review D4 and D5: dropped by the owner.

## Not filed

- `GuidedMaskFilter`'s silent fallback (above): no sighting, kernels compile
  everywhere supported.
- From the code review: a request at another size for the same damaged
  cache file can delete the file another request has just made again. That
  waiter gets one `decodeFailed`, and the next request heals it. It needs a
  damaged file and two concurrent sizes of one key.
- From the code review: `GPUDemosaic.Failure.compile`/`.noDevice` fail on
  every decode, so on such a Mac no LibRaw raw would ever be cached. That is
  ruling 2 as given, and the kernels compile on every supported Mac.

## Proposed SCOPE text (for the product manager at Ship)

Degraded renders (`docs/features/degraded-render-cached/`, issue #397,
branch `bug/degraded-render-cached`): a render that leaves a step out (a
photo's look-up table missing from the library, a lens or spot step whose
kernels can't be set up on this Mac) or makes the picture another way
(LibRaw's demosaic after the GPU's failed) is shown but never cached, on
disk or in memory, so the photo renders again next time and the right
picture appears once the cause is gone. An export or publish writes nothing
for such a photo and lists it with the reason and what to do, naming the
table, and the rest goes on; the demosaic fallback is exported, and the log
says so. `photocli render` refuses (`notRenderedAsEdited`) and `photocli
export` lists the photo under `failures`. The Adjust tab's Look-Up Table
group says when the photo's table is missing, naming it; importing the same
table again (or choosing another) brings the look back, a damaged copy in
the library included. A preview cache file that can't be decoded is deleted
and made again. A table at intensity 0 or turned off counts as nothing. No
pipeline bump, no golden moved. Importing the missing table (through
the table browser, or in presets) shows the look at once in the open photo
and in the grid's and film strip's thumbnails on screen. Known (accepted 2026-12-20): such a photo
is rendered again every time it is shown (grid, film strip, loupe prefetch)
until the cause is gone; video looks are unchanged (their known limit
stands).

## README

No change to requirements, build commands or layout.

## Review findings

First pass: `code-review.md` and `review.md`, committed as `dbd8f471`.

| Finding | Result | Commit | Test (seen failing without the fix) |
|---|---|---|---|
| C1 (Should fix): degradations read after the graph is built | Fixed: read first in all five places. The render and the check don't literally share one read, because the graph is built in many static functions and passing the cube through them would touch every step. In this order they read the same cube: the store keeps a table it found, so a found table can't vanish before the render, and a table that arrives in between only flags a complete render (shown, not kept). | `3aced07c` | "Degradations are read before the render…": a renderer whose table arrives while the graph is built, through `rendering`, `cgRendition`, `LiveRenderSession`, `PreviewService` (not cached), `hdrRendition` (PQ HEIC) and `gainMapHDRImage`. Failed without the fix (6 issues). `SharpeningMapRefiner.renderWhole` is not covered: it takes only the adjustment renderer, and the real store can't be made to change between two reads without a seam in `LookTableStore`. Its change is the same two lines as the others. |
| C2 (Nit): the refiner's map cleared the caption | Fixed: the caption is updated only from photo frames | `3aced07c` | `theSharpeningMapKeepsTheCaption` (app): failed without the fix (1 issue) |
| DQ1 (Should fix): caption wording; orange symbol | Fixed as written | `b7835bdc` | `DegradedRenderTextTests.theCaptionNamesTheTableAndSaysWhatToDo` (new wording; not run against the old) |
| DQ2 (Should fix): export and publish lines, "lens correction" | Fixed as written | `b7835bdc` | `DegradedRenderTextTests.exportLines`, `publishLines` |
| D1 (Should fix): importing again didn't repair a damaged copy | Fixed: `install` replaces a copy that doesn't parse, never one that does. The built-ins written at launch are still only checked for existence; `cube(for:)` rewrites a built-in's unreadable copy. | `cf54a06d` | "Importing a table again repairs a damaged copy…": failed without the fix (4 issues). Also scripted launch 4 below |
| D2, D3: guide paragraphs | Fixed with the designer's text | `b7835bdc` | Help Book tests pass |
| D4, D5 | Dropped by the owner | — | — |
| Code review, untested: the publish failure path | Tested now | `9c0cb722` | "A publish of a photo whose table is missing…" (fake Photos library): failed with the export throw reverted (3 issues) |
| Code review nit: `injectedFailure`'s doc said "nil" | Fixed ("false") | `3aced07c` | — |

Still untested, and why:

- The HDR and gain-map HDR `keeps` paths in `PreviewService`. They share
  `generate`'s rule, the new C1 test shows both renditions carry the
  degradation, and the memory insert is one `if keeps`.
- `SharpeningMapRefiner.renderWhole`'s order (above).

Second-pass runs, at `9c0cb722`:

| Command | Result |
|---|---|
| This pass's fixes reverted (C1 order, C2 gate, D1 `install`, the export throw); the four new tests | all four failed (14 issues) |
| `swift test` | PhotoCoreTests 2169 tests in 273 suites passed, the same 1 known issue, 124.5 s; PhotoAppTests 90 tests in 16 suites passed, 9.0 s |
| The three new suites, 10 times | 10 of 10 passed |
| Help Book, guide, localization and branding tests | 39 tests passed |
| `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3` | Build complete (24.5 s, incremental), no warnings |
| `Scripts/build-app.sh` | built |
| Scripted launch 4 (same scratch copy and library): damage the table's copy in `LUTs`, clear previews, open IMG_00002 | `missingtable RedWash`, `preview no` |
| Launch 4, continued: `lutimport` the same folder again, back to IMG_00002 | `missingtable -`, `preview yes`; the copy is byte for byte the file again. Passed |

### QA Q1: a table imported while its photo is open

QA (`qa.md`, Q1): with the photo open and its table missing, importing the
table again restored the copy, but the open photo kept the picture without
it and the caption stayed, until another photo was opened or an edit made.
Nothing told the editor that the library had gained a table, and the check
runs only with a frame.

Fixed in two steps, both needed:

1. `91458c9e`: imports of look-up tables and of presets report the tables
   they put in the store, listed before or not
   (`LookTableImport.Result.installed`, `PresetImport.Result.installedTables`).
   `LookTableLibraryModel.runImport` (the sheet's Import and `lutimport` both
   go through it) and `PresetLibraryModel.runImport` pass them to
   `AdjustmentEditor.lookTablesArrived(_:)`. That renders the open photo
   again when its table is among them, unless the frame of its values on
   screen already has the table. An import of other tables renders nothing.
   The new frame clears the caption and becomes the preview
   (`seedPreviewIfRendered`). No edit and no undo step.
   - Built-in tables need no call: `LookTableStore.cube(for:)` writes a
     built-in's file again when it is missing or unreadable, so a built-in is
     never reported missing.
   - No other path adds a table to the store: `ExportSettingsEditor`'s
     `importFile` is the watermark store's.
2. `a46aebb8`: in the bundle, step 1 was not enough.
   - The cause: a photo smaller than the window shows whole at 100%. There
     the render loop draws the region, and counts the whole frame of the
     same values as current, so it never made a new whole frame. The app
     test had passed because a test has no loupe viewport.
   - The fix: the visit now marks the whole frame stale when the table
     arrives (`PhotoVisit.wholeFrameIsStale`). The loop then renders a whole
     frame, and a whole frame landing clears the mark. The region frame is
     dropped as well, so it renders again with the table.

**Tests.** `MissingLookTableEditorTests.importingTheTableWhileItsPhotoIsOpenShowsItAtOnce(atFullSize:)`
does what QA did: photo open, table missing, the table imported through
`LookTableLibraryModel.runImport`, no edit. It waits for the opening
histogram frame first, so no other render can stand in for the one the
import should cause. It runs below 100% and at 100%; at 100% the
full-resolution master is prepared first, so the loop takes the region path.
What it expects:

- importing another table renders nothing and the caption stays;
- after the photo's own table: the caption clears, the frame has no
  degradation and is of the saved values, and the preview is in memory;
- no undo step.

`EffectsTests` and `PresetTests` check the import results' installed sets.

Seen failing without the fix (test time limit set to 1 minute for these
runs, then put back to 10):

- No fix at all (the call in `runImport` removed), below 100%: failed,
  4 issues, the caption wait ran to the limit. A first version of the test
  had passed here by accident: the photo's opening histogram render, due
  250 ms after opening, landed during the import. Hence the wait for it.
- Step 1 only, at 100%: failed, 4 issues. This is the bundle's case.

**What I found for the grid and the film strip.** Nothing about a
degraded photo is cached, so a cell asked for its picture again gets it
with the table. But cells on screen are not asked again: `PhotoCell.configure`
requests a new picture only when the rendition's key changes or the cell has
no image, and the key doesn't change when a table arrives. So the grid's and
the film strip's visible cells of photos using the table keep the picture
without it until they are scrolled out and back, or the list reloads. The
scripted launch's snapshot shows this: after the import the loupe is red and
the film strip's cell of the same photo is not. Not changed here.
Redrawing them would mean a new library-observer call from the import, and a
forced re-request of every visible cell in `GridController` and `FilmStrip`
(cached cells come back from memory; only degraded ones render). It is
small, but it is outside Q1 as given, so it is listed under Not filed for
the owner.

**Runs at `a9d18cfa`:**

| Command | Result |
|---|---|
| `swift test` | PhotoCoreTests 2169 tests in 273 suites passed, the same 1 known issue, 124.4 s; PhotoAppTests 91 tests in 16 suites passed, 9.2 s |
| `DegradedRenderTests\|MissingLookTableEditorTests\|DegradedRenderTextTests`, 10 times | 10 of 10 passed |
| `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3` | Build complete (17.5 s, incremental), no warnings |
| `Scripts/build-app.sh` | built |

**Scripted launches** (a copy of the bundle with its own identifier, the
scratch library, `--library-root`, never activated, the copy moved out of
`LUTs` and `Previews` emptied before each):

- L9, through `lutimport`: `expect missingtable RedWash`, `expect preview
  no`, `lutimport`, `await render`, `expect missingtable -`, `expect
  preview yes`. Passed. The before and after snapshots show the loupe
  without the table, then red.
- L10, the sheet's path (`lutwindow open; lutwindow importmenu …;
  lutwindow importrun; lutwindow close`): the same checks. Passed.
- L11, another photo open (no table): the import leaves it as it was.
  Passed.
- With step 1 only, the bundle failed L9 (`missingtable` still RedWash).
  Two instrumented builds (since removed) showed the region path.

### Code review, third pass (C4 to C6) and owner ruling 7

`code-review.md` "Third pass" (committed as `b998fba4`), and the owner's
ruling 7: when a missing table is imported, the grid's and film strip's
cells on screen for photos that use it are drawn again.

| Finding | Result | Commit | Test (seen failing without the fix) |
|---|---|---|---|
| C6 (Should fix): Show Original on during the import, then off: the caption stayed | Fixed. Turning Show Original off went back to the cached picture when nothing was unsaved, rendering no frame. With the photo's table missing there is no cached picture, so it now renders a frame, which clears the caption and becomes the preview. The loupe's picture was already right (it reloads the rendition, which renders fresh because nothing degraded is kept; scripted launch below shows it red), only the caption was wrong. | `b74acb4c` | `showOriginalDuringTheImport`: failed without the fix (4 issues, the caption wait ran to the 1-minute limit) |
| C5 (Nit): the image under the crop frame | Fixed: `lookTablesArrived` renders it again when a crop session is open | `b74acb4c` | `theCropImageFollows`: failed without the fix (2 issues) |
| C4 (Nit): misplaced doc comment | Moved back above `seedPreviewIfRendered` | `b74acb4c` | — |
| Coverage: `regionFrame = nil` (overlay at 100%) | Tested, and the test found a race: see below | `c0061681`, `12af1a61` | `theRegionRendersAgainWithTheOverlayOn` |
| Coverage: `PresetLibraryModel.runImport`'s call | Tested: the import test runs through a preset file too | `c0061681` | `importingTheTableWhileItsPhotoIsOpenShowsItAtOnce(viaPresets: true)`: failed with that call removed (6 issues, that case only) |
| Ruling 7: thumbnails on screen | Built | `1fceeaa8` | see below |

**The race the overlay test found** (`12af1a61`). The test failed about one
run in four in its suite and every run on its own. A frame already
rendering when the table arrived (here the whole frame for the new mask)
landed after `lookTablesArrived`, made without the table. It cleared the
whole frame's stale mark, the region (dropped by `regionFrame = nil`)
rendered again with the table, the loop then counted the degraded whole
frame as current, and the caption stayed. A region render under way could
do the same to the region. Now the visit counts arrivals
(`PhotoVisit.tableArrivals`) and marks both frames stale
(`wholeFrameIsStale`, new `regionFrameIsStale`); only a render that
started after the last arrival clears its mark. The region's frame is no
longer dropped, so it stays on screen until its new one lands. Seen failing
3 of 3 runs without the region mark, and 3 of 3 with the marks but without
the arrival count.

**Ruling 7: thumbnails on screen** (`1fceeaa8`).
- Both imports now call `LibraryModel.lookTablesArrived(_:)` (empty sets
  do nothing). It calls the editor's, then a new `LibraryItemsObserver`
  method, `libraryLookTablesArrived()`.
- `GridController` and `FilmStripController` configure each visible cell
  with `asksAgainIfUncached`. A cell whose picture is in the memory cache
  is set from it as before. Any other cell asks the preview service again,
  keeping its picture until the new one is ready (a cell blanks only for a
  new item, as before).
- **Which cells:** every visible cell is asked, not only those whose photo
  uses an arrived table. `CatalogItem` carries the edit hash, not the stack,
  so knowing a photo's table needs its stack read from the catalog per cell.
  In practice the cost falls on the right cells anyway. Degraded renditions
  are never in the memory cache, so they render again. A correct thumbnail
  normally comes back from memory. One that was evicted is read from the
  disk cache, a decode off the main thread and no render.
- Same paths as before: no decoding on the main thread; images reach
  layers through the service's decoded, converted images; pairs are
  untouched.

**Tests.** The import test (three cases: below 100%, at 100%, through a
preset file) registers a `LibraryItemsObserver` and expects it told once
per import (another table, then the photo's). With the notification removed
it failed in all three cases (6 issues). The cells' redraw has no seam in
the model tests (no window), so it is checked by scripted launches.

**Scripted launches** (the bundle at `12af1a61`, copied with identifier
`….degradedtest`, the three-photo scratch library, `--library-root`, never
activated; before each, the table's copy moved out of `LUTs` and
`Previews` emptied):

- Grid: `await grid; wait 3; snapshot; lutimport …; wait 3; snapshot`.
  Before: IMG_00002's cell without the table. After: red, no scroll; the
  other two cells unchanged.
- Film strip, another photo open: `focus IMG_00001; loupe; filmstrip on;
  await loupe; wait 3; snapshot; lutimport …; wait 3; snapshot`. The strip's
  IMG_00002 cell turned red, no scroll; the loupe still shows IMG_00001.
- C6: IMG_00002 in the loupe, `expect missingtable RedWash`, `original on`,
  `lutimport`, `expect missingtable RedWash` (the original is shown);
  `original off; await render; expect missingtable -; expect preview yes`.
  Passed; the snapshot after shows the loupe red. A snapshot taken right
  after the import, with no pause, still showed the strip's cell without
  the table: it had not finished rendering. With `wait 3` it was red. The
  `wait`s are for the snapshots only; no check depends on them.
- The preset path was not launched: there is no debug command that writes
  a preset file, and the model test covers the call.

Still untested, and why:

- "No flicker" (a cell keeps its picture until the new one): read from the
  code, not measured. The snapshots catch only the before and after state.
- The cells' redraw has no automated check: there is no scripted query for
  a cell's picture, and a new one is more than this change needs.

**Runs at `12af1a61`:**

| Command | Result |
|---|---|
| `swift test` | PhotoCoreTests 2169 tests in 273 suites passed, the same 1 known issue, 123.9 s; PhotoAppTests 94 tests in 16 suites passed, 9.2 s; no warnings outside the vendored tree |
| `DegradedRenderTests\|MissingLookTableEditorTests\|DegradedRenderTextTests`, 15 times (1-minute test limit) | 15 of 15 passed. Before the race fix, at `c0061681`: 8 of 10. The two failures hung in the editor suite until the alarm. Then, with a 1-minute limit, 3 of 12 failed, all in the overlay test |
| `DEVELOPER_DIR=/Applications/Xcode_26.3.app/Contents/Developer swift build --build-tests --scratch-path .build-xcode26.3` | Build complete (17.9 s, incremental), no warnings |
| `Scripts/build-app.sh` | built (2 min 7 s) |

`docs/USER_GUIDE.md` is unchanged: its Look-up tables paragraph ("import
the table again … or choose another") is still right.

No video suite hung (#376 did not show). Determinism: the new tests wait
on observed state (`frameRevision`, `missingLookTableName`, `showsLive`,
`cropImage`), never on time, and each has its own scratch library.

